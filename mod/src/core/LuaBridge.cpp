#include "LuaBridge.hpp"

#include "Json.hpp"
#include "Log.hpp"
#include "Runtime.hpp"
#include "Version.hpp"

#include <lua.hpp>

#include <cmath>
#include <string>
#include <vector>

namespace rqap
{
    // Lua is built as C, so a Lua error longjmps over C++ frames. The functions below only raise errors
    // (luaL_check*, luaL_error) before they create objects with destructors, and skip bad values
    // inside loops instead of raising.
    namespace
    {
        Runtime* g_runtime = nullptr;

        Runtime& runtime(lua_State* L)
        {
            if (!g_runtime)
            {
                luaL_error(L, "RoboquestAP native runtime is not running");
            }
            return *g_runtime;
        }

        void push_json(lua_State* L, const Json::Value& value)
        {
            switch (value.type())
            {
            case Json::nullValue:
                lua_pushnil(L);
                break;
            case Json::booleanValue:
                lua_pushboolean(L, value.asBool());
                break;
            case Json::intValue:
                lua_pushinteger(L, static_cast<lua_Integer>(value.asInt64()));
                break;
            case Json::uintValue:
                lua_pushinteger(L, static_cast<lua_Integer>(value.asUInt64()));
                break;
            case Json::realValue:
                lua_pushnumber(L, value.asDouble());
                break;
            case Json::stringValue:
                lua_pushstring(L, value.asCString());
                break;
            case Json::arrayValue:
                lua_createtable(L, static_cast<int>(value.size()), 0);
                for (Json::ArrayIndex i = 0; i < value.size(); ++i)
                {
                    push_json(L, value[i]);
                    lua_rawseti(L, -2, static_cast<lua_Integer>(i) + 1);
                }
                break;
            case Json::objectValue:
                lua_createtable(L, 0, static_cast<int>(value.size()));
                for (const auto& key : value.getMemberNames())
                {
                    push_json(L, value[key]);
                    lua_setfield(L, -2, key.c_str());
                }
                break;
            }
        }

        Json::Value to_json_value(lua_State* L, int index, int depth = 0)
        {
            index = lua_absindex(L, index);
            switch (lua_type(L, index))
            {
            case LUA_TBOOLEAN:
                return Json::Value(lua_toboolean(L, index) != 0);
            case LUA_TNUMBER:
                if (lua_isinteger(L, index))
                {
                    return Json::Value(static_cast<Json::Int64>(lua_tointeger(L, index)));
                }
                return Json::Value(lua_tonumber(L, index));
            case LUA_TSTRING:
                return Json::Value(lua_tostring(L, index));
            case LUA_TTABLE: {
                if (depth > 16)
                {
                    return Json::Value();
                }
                const auto length = lua_rawlen(L, index);
                if (length > 0)
                {
                    Json::Value array(Json::arrayValue);
                    for (lua_Integer i = 1; i <= static_cast<lua_Integer>(length); ++i)
                    {
                        lua_rawgeti(L, index, i);
                        array.append(to_json_value(L, -1, depth + 1));
                        lua_pop(L, 1);
                    }
                    return array;
                }
                Json::Value object(Json::objectValue);
                lua_pushnil(L);
                while (lua_next(L, index) != 0)
                {
                    if (lua_type(L, -2) == LUA_TSTRING)
                    {
                        object[lua_tostring(L, -2)] = to_json_value(L, -1, depth + 1);
                    }
                    else if (lua_type(L, -2) == LUA_TNUMBER)
                    {
                        // Copy the key: lua_tostring would turn it into a string in place and break lua_next.
                        lua_pushvalue(L, -2);
                        object[lua_tostring(L, -1)] = to_json_value(L, -2, depth + 1);
                        lua_pop(L, 1);
                    }
                    lua_pop(L, 1);
                }
                return object;
            }
            default:
                return Json::Value();
            }
        }

        std::vector<int64_t> integer_list(lua_State* L, int index)
        {
            std::vector<int64_t> values;
            if (lua_type(L, index) == LUA_TTABLE)
            {
                const auto length = lua_rawlen(L, index);
                for (lua_Integer i = 1; i <= static_cast<lua_Integer>(length); ++i)
                {
                    lua_rawgeti(L, index, i);
                    if (lua_isinteger(L, -1))
                    {
                        values.push_back(static_cast<int64_t>(lua_tointeger(L, -1)));
                    }
                    lua_pop(L, 1);
                }
            }
            else if (lua_isinteger(L, index))
            {
                values.push_back(static_cast<int64_t>(lua_tointeger(L, index)));
            }
            return values;
        }

        std::vector<std::string> string_list(lua_State* L, int index)
        {
            std::vector<std::string> values;
            if (lua_type(L, index) != LUA_TTABLE)
            {
                return values;
            }
            const auto length = lua_rawlen(L, index);
            for (lua_Integer i = 1; i <= static_cast<lua_Integer>(length); ++i)
            {
                lua_rawgeti(L, index, i);
                if (lua_type(L, -1) == LUA_TSTRING)
                {
                    values.emplace_back(lua_tostring(L, -1));
                }
                lua_pop(L, 1);
            }
            return values;
        }

        // RQAP.version -> string
        int l_version(lua_State* L)
        {
            lua_pushstring(L, kVersion);
            return 1;
        }

        // RQAP.config() -> {server, slot, profile, auto_connect, separate_save, has_password}
        int l_config(lua_State* L)
        {
            const auto& config = runtime(L).config();
            lua_createtable(L, 0, 6);
            lua_pushstring(L, config.server.c_str());
            lua_setfield(L, -2, "server");
            lua_pushstring(L, config.slot.c_str());
            lua_setfield(L, -2, "slot");
            lua_pushstring(L, config.profile.c_str());
            lua_setfield(L, -2, "profile");
            lua_pushboolean(L, config.auto_connect);
            lua_setfield(L, -2, "auto_connect");
            lua_pushboolean(L, config.separate_save);
            lua_setfield(L, -2, "separate_save");
            lua_pushboolean(L, !config.password.empty());
            lua_setfield(L, -2, "has_password");
            return 1;
        }

        // RQAP.set_connection(server, slot[, password]) saves config.json.
        int l_set_connection(lua_State* L)
        {
            auto& rt = runtime(L);
            rt.config().server = luaL_checkstring(L, 1);
            rt.config().slot = luaL_checkstring(L, 2);
            rt.config().password = luaL_optstring(L, 3, "");
            rt.save_config();
            return 0;
        }

        // RQAP.connect(slot_data_keys)
        int l_connect(lua_State* L)
        {
            runtime(L).connect(string_list(L, 1));
            return 0;
        }

        int l_disconnect(lua_State* L)
        {
            runtime(L).disconnect();
            return 0;
        }

        // RQAP.status() -> "disconnected" | "connecting" | "connected" | "refused" | "wrong_seed"
        int l_status(lua_State* L)
        {
            lua_pushstring(L, runtime(L).status().c_str());
            return 1;
        }

        // RQAP.poll() -> nil, or a table with any of:
        //   connected = true, slot_data = {...}   (once per login)
        //   items = {id, id, ...}                  (full received list, when it changed)
        //   deaths = {{source=, cause=}, ...}
        //   messages = {"text", ...}
        //   scouted = {{location=, item=, player=, flags=, own=, item_name=, player_name=}, ...}
        int l_poll(lua_State* L)
        {
            auto update = runtime(L).poll();
            if (!update.just_connected && !update.items && update.deaths.empty() && update.messages.empty() &&
                update.scouted.empty())
            {
                lua_pushnil(L);
                return 1;
            }
            lua_createtable(L, 0, 5);
            if (update.just_connected)
            {
                lua_pushboolean(L, 1);
                lua_setfield(L, -2, "connected");
                Json::Value slot_data;
                if (parse_json(update.slot_data_json, slot_data))
                {
                    push_json(L, slot_data);
                    lua_setfield(L, -2, "slot_data");
                }
            }
            if (update.items)
            {
                lua_createtable(L, static_cast<int>(update.items->size()), 0);
                lua_Integer i = 1;
                for (auto item : *update.items)
                {
                    lua_pushinteger(L, static_cast<lua_Integer>(item));
                    lua_rawseti(L, -2, i++);
                }
                lua_setfield(L, -2, "items");
            }
            if (!update.deaths.empty())
            {
                lua_createtable(L, static_cast<int>(update.deaths.size()), 0);
                lua_Integer i = 1;
                for (const auto& [source, cause] : update.deaths)
                {
                    lua_createtable(L, 0, 2);
                    lua_pushstring(L, source.c_str());
                    lua_setfield(L, -2, "source");
                    lua_pushstring(L, cause.c_str());
                    lua_setfield(L, -2, "cause");
                    lua_rawseti(L, -2, i++);
                }
                lua_setfield(L, -2, "deaths");
            }
            if (!update.messages.empty())
            {
                lua_createtable(L, static_cast<int>(update.messages.size()), 0);
                lua_Integer i = 1;
                for (const auto& message : update.messages)
                {
                    lua_pushstring(L, message.c_str());
                    lua_rawseti(L, -2, i++);
                }
                lua_setfield(L, -2, "messages");
            }
            if (!update.scouted.empty())
            {
                lua_createtable(L, static_cast<int>(update.scouted.size()), 0);
                lua_Integer i = 1;
                for (const auto& scouted : update.scouted)
                {
                    lua_createtable(L, 0, 7);
                    lua_pushinteger(L, static_cast<lua_Integer>(scouted.location));
                    lua_setfield(L, -2, "location");
                    lua_pushinteger(L, static_cast<lua_Integer>(scouted.item));
                    lua_setfield(L, -2, "item");
                    lua_pushinteger(L, scouted.player);
                    lua_setfield(L, -2, "player");
                    lua_pushinteger(L, scouted.flags);
                    lua_setfield(L, -2, "flags");
                    lua_pushboolean(L, scouted.own ? 1 : 0);
                    lua_setfield(L, -2, "own");
                    lua_pushstring(L, scouted.item_name.c_str());
                    lua_setfield(L, -2, "item_name");
                    lua_pushstring(L, scouted.player_name.c_str());
                    lua_setfield(L, -2, "player_name");
                    lua_rawseti(L, -2, i++);
                }
                lua_setfield(L, -2, "scouted");
            }
            return 1;
        }

        // RQAP.check(id) or RQAP.check({id, ...})
        int l_check(lua_State* L)
        {
            runtime(L).check(integer_list(L, 1));
            return 0;
        }

        // RQAP.scout({id, ...}): asks what the locations hold; answered in a later poll's "scouted".
        int l_scout(lua_State* L)
        {
            runtime(L).scout(integer_list(L, 1));
            return 0;
        }

        int l_is_checked(lua_State* L)
        {
            lua_pushboolean(L, runtime(L).is_checked(static_cast<int64_t>(luaL_checkinteger(L, 1))));
            return 1;
        }

        // RQAP.checked() -> {id, ...} every location this profile has checked
        int l_checked(lua_State* L)
        {
            const auto& checked = runtime(L).profile().checked();
            lua_createtable(L, static_cast<int>(checked.size()), 0);
            lua_Integer i = 1;
            for (auto location : checked)
            {
                lua_pushinteger(L, static_cast<lua_Integer>(location));
                lua_rawseti(L, -2, i++);
            }
            return 1;
        }

        int l_goal(lua_State* L)
        {
            runtime(L).goal();
            return 0;
        }

        int l_goal_done(lua_State* L)
        {
            lua_pushboolean(L, runtime(L).profile().goal_done());
            return 1;
        }

        int l_death(lua_State* L)
        {
            runtime(L).death(luaL_optstring(L, 1, ""));
            return 0;
        }

        int l_say(lua_State* L)
        {
            runtime(L).say(luaL_checkstring(L, 1));
            return 0;
        }

        // RQAP.get(key) -> value saved with RQAP.set, or nil
        int l_get(lua_State* L)
        {
            push_json(L, runtime(L).profile().get(luaL_checkstring(L, 1)));
            return 1;
        }

        // RQAP.set(key, value) saves a value (nil, boolean, number, string or table) in the profile.
        int l_set(lua_State* L)
        {
            const std::string key = luaL_checkstring(L, 1);
            runtime(L).profile().set(key, to_json_value(L, 2));
            return 0;
        }

        int l_log(lua_State* L)
        {
            log(luaL_checkstring(L, 1));
            return 0;
        }
    } // namespace

    void register_lua_bridge(lua_State* L, Runtime& rt)
    {
        g_runtime = &rt;
        static const luaL_Reg functions[] = {
                {"config", l_config},
                {"set_connection", l_set_connection},
                {"connect", l_connect},
                {"disconnect", l_disconnect},
                {"status", l_status},
                {"poll", l_poll},
                {"check", l_check},
                {"scout", l_scout},
                {"is_checked", l_is_checked},
                {"checked", l_checked},
                {"goal", l_goal},
                {"goal_done", l_goal_done},
                {"death", l_death},
                {"say", l_say},
                {"get", l_get},
                {"set", l_set},
                {"log", l_log},
                {nullptr, nullptr},
        };
        lua_createtable(L, 0, static_cast<int>(sizeof(functions) / sizeof(functions[0])));
        for (const luaL_Reg* entry = functions; entry->name; ++entry)
        {
            lua_pushcfunction(L, entry->func);
            lua_setfield(L, -2, entry->name);
        }
        l_version(L);
        lua_setfield(L, -2, "version");
        lua_setglobal(L, "RQAP");
    }
} // namespace rqap

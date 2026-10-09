// Runs a Lua script with the real RQAP native bridge installed, the way UE4SS runs the mod's scripts
// but without the game. Used by tests/lua to test the mod's logic against the real bridge.
//
//   rqap_lua_host <mod dir> <script.lua> [args...]
//
// The script gets the arguments in the global `arg` (arg[0] is the script).

#include "core/Config.hpp"
#include "core/Log.hpp"
#include "core/LuaBridge.hpp"
#include "core/Runtime.hpp"

#include <lua.hpp>

#include <filesystem>
#include <iostream>

int main(int argc, char** argv)
{
    if (argc < 3)
    {
        std::cerr << "usage: rqap_lua_host <mod dir> <script.lua> [args...]\n";
        return 2;
    }
    rqap::set_log_sink([](const std::string& line) { std::cerr << "[rqap] " << line << "\n"; });

    // Never touch this machine's real Roboquest save from a test.
    const std::filesystem::path config_file = std::filesystem::path(argv[1]) / "config.json";
    if (!std::filesystem::exists(config_file))
    {
        std::filesystem::create_directories(config_file.parent_path());
        rqap::Config config;
        config.separate_save = false;
        config.auto_connect = false;
        config.save(config_file);
    }

    int exit_code = 0;
    {
        rqap::Runtime runtime(argv[1]);
        runtime.start();

        lua_State* L = luaL_newstate();
        luaL_openlibs(L);
        rqap::register_lua_bridge(L, runtime);

        lua_createtable(L, argc - 2, 1);
        for (int i = 2; i < argc; ++i)
        {
            lua_pushstring(L, argv[i]);
            lua_rawseti(L, -2, i - 2);
        }
        lua_setglobal(L, "arg");

        if (luaL_dofile(L, argv[2]) != LUA_OK)
        {
            std::cerr << lua_tostring(L, -1) << "\n";
            exit_code = 1;
        }
        lua_close(L);
        runtime.stop();
    }
    return exit_code;
}

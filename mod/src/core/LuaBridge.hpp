#pragma once

struct lua_State;

namespace rqap
{
    class Runtime;

    // Installs the global table RQAP (the native API the Lua scripts use) into a Lua state.
    // The runtime must outlive the Lua state.
    void register_lua_bridge(lua_State* L, Runtime& runtime);
} // namespace rqap

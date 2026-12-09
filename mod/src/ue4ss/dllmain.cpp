// RoboquestAP: UE4SS C++ mod. Owns the Archipelago connection (APCpp), the AP profile and the
// separate save, and hands a small native API (the RQAP table) to the Lua mod of the same name,
// which does the game-side hooking.

#include "../core/Log.hpp"
#include "../core/LuaBridge.hpp"
#include "../core/Runtime.hpp"
#include "../core/Version.hpp"

#include <DynamicOutput/DynamicOutput.hpp>
#include <LuaMadeSimple/LuaMadeSimple.hpp>
#include <Mod/CppUserModBase.hpp>

#include <Windows.h>

#include <filesystem>
#include <fstream>
#include <memory>
#include <mutex>
#include <string>

namespace
{
    std::wstring widen(const std::string& text)
    {
        if (text.empty())
        {
            return {};
        }
        const int length = MultiByteToWideChar(CP_UTF8, 0, text.data(), static_cast<int>(text.size()), nullptr, 0);
        std::wstring wide(static_cast<size_t>(length), L'\0');
        MultiByteToWideChar(CP_UTF8, 0, text.data(), static_cast<int>(text.size()), wide.data(), length);
        return wide;
    }

    // Mods/RoboquestAP, found from where this DLL (Mods/RoboquestAP/dlls/main.dll) was loaded.
    std::filesystem::path find_mod_dir()
    {
        HMODULE module = nullptr;
        GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                           reinterpret_cast<LPCWSTR>(&find_mod_dir),
                           &module);
        wchar_t buffer[MAX_PATH * 4]{};
        GetModuleFileNameW(module, buffer, static_cast<DWORD>(std::size(buffer)));
        return std::filesystem::path(buffer).parent_path().parent_path();
    }

    std::mutex g_log_file_mutex;
    std::ofstream g_log_file;
} // namespace

class RoboquestAPMod : public RC::CppUserModBase
{
  public:
    RoboquestAPMod() : CppUserModBase()
    {
        ModName = STR("RoboquestAP");
        ModVersion = widen(rqap::kVersion);
        ModDescription = STR("Connects Roboquest to an Archipelago multiworld");
        ModAuthors = STR("Roboquest Archipelago contributors");

        const auto mod_dir = find_mod_dir();
        g_log_file.open(mod_dir / "RoboquestAP.log", std::ios::out | std::ios::trunc);
        rqap::set_log_sink([](const std::string& line) {
            {
                std::lock_guard lock(g_log_file_mutex);
                if (g_log_file)
                {
                    g_log_file << line << std::endl;
                }
            }
            RC::Output::send<RC::LogLevel::Default>(STR("[RoboquestAP] {}\n"), widen(line));
        });
        rqap::log(std::string("RoboquestAP ") + rqap::kVersion + " loading from " + mod_dir.string());

        // UE4SS starts C++ mods while the engine is still starting up, before the game reads its save,
        // so this is the moment to swap in the AP profile's save files.
        m_runtime = std::make_unique<rqap::Runtime>(mod_dir);
        m_runtime->start();
    }

    ~RoboquestAPMod() override
    {
        if (m_runtime)
        {
            m_runtime->stop();
        }
        rqap::set_log_sink(nullptr);
    }

    // Called while the process exits. Other threads are already gone, so only the save is restored;
    // the connection is not shut down cleanly (the server notices the closed socket).
    void on_process_exit()
    {
        if (m_runtime)
        {
            m_runtime->restore_save();
        }
    }

    // Runs when the Lua mod with the same name (Mods/RoboquestAP/Scripts/main.lua) starts, before its
    // main.lua executes, so the scripts can use RQAP right away.
    auto on_lua_start(RC::LuaMadeSimple::Lua& lua,
                      RC::LuaMadeSimple::Lua& main_lua,
                      RC::LuaMadeSimple::Lua& async_lua,
                      RC::LuaMadeSimple::Lua* hook_lua) -> void override
    {
        (void)main_lua;
        (void)async_lua;
        (void)hook_lua;
        // The main, async and hook states are threads of this state and share its globals.
        rqap::register_lua_bridge(lua.get_lua_state(), *m_runtime);
        rqap::log("Native API ready for the Lua scripts");
    }

  private:
    std::unique_ptr<rqap::Runtime> m_runtime;
};

// The normal save must come back even if UE4SS never destroys the mod (the game just exits).
static RoboquestAPMod* g_mod = nullptr;

#define ROBOQUEST_AP_API __declspec(dllexport)
extern "C"
{
    ROBOQUEST_AP_API RC::CppUserModBase* start_mod()
    {
        g_mod = new RoboquestAPMod();
        std::atexit([] {
            if (g_mod)
            {
                g_mod->on_process_exit();
            }
        });
        return g_mod;
    }

    ROBOQUEST_AP_API void uninstall_mod(RC::CppUserModBase* mod)
    {
        if (mod == g_mod)
        {
            g_mod = nullptr;
        }
        delete mod;
    }
}

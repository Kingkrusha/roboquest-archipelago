#include "SaveGuard.hpp"

#include "Log.hpp"
#include "Process.hpp"

#include <string>
#include <thread>
#include <vector>

namespace fs = std::filesystem;

namespace rqap
{
    std::unique_ptr<SaveSwap> make_save_swap(const fs::path& mod_dir, const fs::path& profile_dir, const Config& config)
    {
        fs::path save_games = config.save_games_dir.empty() ? default_save_games_dir() : fs::path(config.save_games_dir);
        if (save_games.empty())
        {
            return nullptr;
        }
        return std::make_unique<SaveSwap>(SaveSwap::Paths{save_games, profile_dir / "SaveGames", mod_dir / "profiles" / "_save_swap"},
                                          config.shared_save_patterns);
    }

    fs::path save_guard_path(const fs::path& mod_dir)
    {
#ifdef _WIN32
        return mod_dir / "dlls" / "RoboquestAP-SaveGuard.exe";
#else
        return mod_dir / "dlls" / "RoboquestAP-SaveGuard";
#endif
    }

    bool start_save_guard(const fs::path& mod_dir, const fs::path& profile_dir)
    {
        const auto exe = save_guard_path(mod_dir);
        std::error_code ec;
        if (!fs::exists(exe, ec))
        {
            return false;
        }
        const auto pid = fs::path(std::to_string(current_process_id())).native();
        return spawn_process(exe, {fs::path("--pid").native(), pid,
                                   fs::path("--mod-dir").native(), mod_dir.native(),
                                   fs::path("--profile-dir").native(), profile_dir.native()});
    }

    int run_save_guard(unsigned long pid, const fs::path& mod_dir, const fs::path& profile_dir, int attempts, std::chrono::milliseconds retry_delay)
    {
        if (pid != 0)
        {
            log("Save guard: waiting for the game (process " + std::to_string(pid) + ") to close");
            wait_for_process_exit(pid);
        }
        const auto config = Config::load(mod_dir / "config.json");
        auto swap = make_save_swap(mod_dir, profile_dir, config);
        if (!swap)
        {
            log("Save guard: no SaveGames folder known; nothing to restore");
            return 1;
        }
        for (int attempt = 1; attempt <= attempts; ++attempt)
        {
            if (!swap->is_active())
            {
                log(attempt == 1 ? "Save guard: the game closed and the normal save is already in place"
                                 : "Save guard: normal save restored");
                return 0;
            }
            if (swap->deactivate())
            {
                log("Save guard: normal save restored");
                return 0;
            }
            log("Save guard: restore attempt " + std::to_string(attempt) + " failed; retrying");
            std::this_thread::sleep_for(retry_delay);
        }
        log("Save guard: could not restore the normal save. The next start of the game with the mod tries again; "
            "the normal save is in profiles/_save_swap/normal_save_backup");
        return 2;
    }
} // namespace rqap

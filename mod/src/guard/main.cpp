// RoboquestAP-SaveGuard: started by the mod once it has swapped in the Archipelago profile's save.
// Waits for the game to close, then puts the player's normal save back. See core/SaveGuard.hpp.
//
//   RoboquestAP-SaveGuard --pid <game process id> --mod-dir <Mods/RoboquestAP> --profile-dir <profiles/<name>>

#include "core/Log.hpp"
#include "core/SaveGuard.hpp"

#include <chrono>
#include <ctime>
#include <filesystem>
#include <fstream>
#include <string>

namespace fs = std::filesystem;

namespace
{
    template <typename Char>
    int run(int argc, Char** argv)
    {
        unsigned long pid = 0;
        fs::path mod_dir;
        fs::path profile_dir;
        for (int i = 1; i + 1 < argc; i += 2)
        {
            const fs::path flag(argv[i]);
            const fs::path value(argv[i + 1]);
            if (flag == "--pid")
            {
                pid = std::stoul(value.string());
            }
            else if (flag == "--mod-dir")
            {
                mod_dir = value;
            }
            else if (flag == "--profile-dir")
            {
                profile_dir = value;
            }
        }
        if (mod_dir.empty() || profile_dir.empty())
        {
            return 64;
        }

        // The game holds RoboquestAP.log open while it runs, so the guard keeps its own log.
        std::ofstream log_file(mod_dir / "SaveGuard.log", std::ios::app);
        rqap::set_log_sink([&](const std::string& line) {
            const auto now = std::chrono::system_clock::to_time_t(std::chrono::system_clock::now());
            char stamp[32]{};
            std::strftime(stamp, sizeof(stamp), "%Y-%m-%d %H:%M:%S", std::localtime(&now));
            log_file << stamp << "  " << line << std::endl;
        });
        return rqap::run_save_guard(pid, mod_dir, profile_dir);
    }
} // namespace

#ifdef _WIN32
int wmain(int argc, wchar_t** argv)
#else
int main(int argc, char** argv)
#endif
{
    try
    {
        return run(argc, argv);
    }
    catch (const std::exception&)
    {
        return 70;
    }
}

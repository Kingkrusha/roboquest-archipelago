#include "test.hpp"
#include "temp_dir.hpp"

#include "core/Process.hpp"
#include "core/SaveGuard.hpp"

#include <cstdlib>
#include <string>
#include <thread>

#ifndef _WIN32
#include <sys/wait.h>
#include <unistd.h>
#endif

namespace fs = std::filesystem;

namespace
{
    // A mod folder whose config points the save swap at a SaveGames folder inside the temp dir.
    struct GuardSetup
    {
        TempDir dir;
        fs::path mod_dir = dir.path / "Mods dir" / "RoboquestAP";
        fs::path profile_dir = mod_dir / "profiles" / "test";
        fs::path save_games = dir.path / "SaveGames";

        GuardSetup()
        {
            write_file(mod_dir / "config.json",
                       R"({"profile": "test", "save_games_dir": ")" + save_games.generic_string() + R"(", "shared_save_patterns": ["*Settings*"]})");
            write_file(save_games / "RQProfile.sav", "normal profile");
            write_file(save_games / "RQSettings.sav", "settings");
        }

        std::unique_ptr<rqap::SaveSwap> swap() const
        {
            return rqap::make_save_swap(mod_dir, profile_dir, rqap::Config::load(mod_dir / "config.json"));
        }
    };
} // namespace

TEST(save_guard_restores_after_the_game_closed)
{
    GuardSetup setup;
    auto swap = setup.swap();
    CHECK(swap && swap->activate());
    // The game played on the AP profile and exited without the mod restoring anything.
    write_file(setup.save_games / "RQProfile.sav", "ap progress");

    CHECK(rqap::run_save_guard(0, setup.mod_dir, setup.profile_dir, 1, std::chrono::milliseconds(0)) == 0);
    CHECK(!swap->is_active());
    CHECK(read_file(setup.save_games / "RQProfile.sav") == "normal profile");
    CHECK(read_file(setup.profile_dir / "SaveGames" / "RQProfile.sav") == "ap progress");
    CHECK(read_file(setup.save_games / "RQSettings.sav") == "settings");

    // Nothing left to do the second time (e.g. the mod restored it itself).
    CHECK(rqap::run_save_guard(0, setup.mod_dir, setup.profile_dir, 1, std::chrono::milliseconds(0)) == 0);
    CHECK(read_file(setup.save_games / "RQProfile.sav") == "normal profile");
}

TEST(interrupted_restore_never_stores_a_half_restored_save)
{
    GuardSetup setup;
    auto swap = setup.swap();
    CHECK(swap && swap->activate());
    write_file(setup.save_games / "RQProfile.sav", "ap progress");
    write_file(setup.save_games / "RQProfileCopy.sav", "ap progress copy");

    // A restore stored the profile, then stopped halfway through putting the normal files back.
    fs::create_directories(setup.profile_dir / "SaveGames");
    write_file(setup.profile_dir / "SaveGames" / "RQProfile.sav", "ap progress");
    write_file(setup.profile_dir / "SaveGames" / "RQProfileCopy.sav", "ap progress copy");
    write_file(swap->stored_marker_file(), "stored");
    fs::remove(setup.save_games / "RQProfileCopy.sav");

    CHECK(swap->deactivate());
    CHECK(read_file(setup.save_games / "RQProfile.sav") == "normal profile");
    CHECK(!fs::exists(setup.save_games / "RQProfileCopy.sav"));
    CHECK(read_file(setup.profile_dir / "SaveGames" / "RQProfileCopy.sav") == "ap progress copy");
    CHECK(!fs::exists(swap->stored_marker_file()));
}

TEST(crash_after_an_interrupted_restore_keeps_the_stored_profile)
{
    GuardSetup setup;
    auto swap = setup.swap();
    CHECK(swap && swap->activate());
    write_file(setup.profile_dir / "SaveGames" / "RQProfile.sav", "ap progress");
    write_file(swap->stored_marker_file(), "stored");
    // SaveGames holds part of the normal save when the game starts again.
    write_file(setup.save_games / "RQProfile.sav", "normal profile");

    CHECK(swap->activate());
    CHECK(read_file(setup.save_games / "RQProfile.sav") == "ap progress");
    CHECK(swap->deactivate());
    CHECK(read_file(setup.save_games / "RQProfile.sav") == "normal profile");
}

TEST(save_guard_program_restores_once_the_game_is_gone)
{
    GuardSetup setup;
    auto swap = setup.swap();
    CHECK(swap && swap->activate());
    write_file(setup.save_games / "RQProfile.sav", "ap progress");

    // Stands in for the game: a process that has already ended (on Windows, no process at all).
    unsigned long game = 0;
#ifndef _WIN32
    const pid_t child = fork();
    if (child == 0)
    {
        _exit(0);
    }
    waitpid(child, nullptr, 0);
    game = static_cast<unsigned long>(child);
#endif

    // Started the way the mod starts it, from a folder with a space in its name.
    const auto exe = rqap::save_guard_path(setup.mod_dir);
    fs::create_directories(exe.parent_path());
    fs::copy_file(RQAP_SAVE_GUARD_EXE, exe);
    CHECK(rqap::spawn_process(exe, {fs::path("--pid").native(), fs::path(std::to_string(game)).native(),
                                    fs::path("--mod-dir").native(), setup.mod_dir.native(),
                                    fs::path("--profile-dir").native(), setup.profile_dir.native()}));
    const auto restored = [&] { return read_file(setup.mod_dir / "SaveGuard.log").find("normal save restored") != std::string::npos; };
    for (int i = 0; i < 100 && !restored(); ++i)
    {
        std::this_thread::sleep_for(std::chrono::milliseconds(100));
    }
    CHECK(restored());
    std::this_thread::sleep_for(std::chrono::milliseconds(500)); // let it exit before its folder is removed
    CHECK(!swap->is_active());
    CHECK(read_file(setup.save_games / "RQProfile.sav") == "normal profile");
}

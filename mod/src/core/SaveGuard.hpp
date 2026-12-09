#pragma once

#include "Config.hpp"
#include "SaveSwap.hpp"

#include <chrono>
#include <filesystem>
#include <memory>

namespace rqap
{
    // The save guard puts the normal save back after the game has closed.
    //
    // The game does not reliably let the mod run anything while it exits (a normal quit from the menu
    // skipped both the mod's destructor and atexit), so restoring from inside the game can't be
    // trusted. Instead, once the swap is active the mod starts a small helper process
    // (dlls/RoboquestAP-SaveGuard.exe) that waits for the game process to end and then restores. Waiting
    // for the process to end also means the game can no longer write to the save while it is restored.

    // Builds the save swap for a profile as configured. nullptr if no SaveGames folder is known.
    std::unique_ptr<SaveSwap> make_save_swap(const std::filesystem::path& mod_dir, const std::filesystem::path& profile_dir, const Config& config);

    // Where the helper lives: <mod_dir>/dlls/RoboquestAP-SaveGuard[.exe].
    std::filesystem::path save_guard_path(const std::filesystem::path& mod_dir);

    // Starts the helper for the current process. False if it is missing or would not start.
    bool start_save_guard(const std::filesystem::path& mod_dir, const std::filesystem::path& profile_dir);

    // The helper's work: waits for process pid to end (0: don't wait), then restores the normal save,
    // retrying while files are still locked. Returns the helper's exit code (0 when the normal save is
    // in place).
    int run_save_guard(unsigned long pid,
                       const std::filesystem::path& mod_dir,
                       const std::filesystem::path& profile_dir,
                       int attempts = 30,
                       std::chrono::milliseconds retry_delay = std::chrono::seconds(1));
} // namespace rqap

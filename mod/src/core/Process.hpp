#pragma once

#include <filesystem>
#include <vector>

namespace rqap
{
    // The few process operations the save guard needs, for Windows and (for the tests) POSIX.

    unsigned long current_process_id();

    // Blocks until the process exits. Returns at once if it is already gone.
    void wait_for_process_exit(unsigned long pid);

    // Starts exe with args without waiting for it and without a console window. The new process
    // stays in the game's job, so whatever waits for the game (Steam) also waits for it.
    bool spawn_process(const std::filesystem::path& exe, const std::vector<std::filesystem::path::string_type>& args);
} // namespace rqap

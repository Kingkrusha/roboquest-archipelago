#pragma once

#include <filesystem>
#include <string>
#include <vector>

namespace rqap
{
    // Keeps randomizer progress out of the player's normal save.
    //
    // Roboquest keeps its profile in Saved/SaveGames. While the mod runs, the profile files there are
    // the AP profile's own copies; the player's normal files wait in a backup folder:
    //
    //   activate()   (game start)  normal files  -> <backup>, AP profile files -> SaveGames
    //   deactivate() (after exit)  SaveGames     -> AP profile store, <backup>  -> SaveGames
    //
    // A marker file records that a swap is active. If deactivate() never runs (see SaveGuard.hpp), the
    // next activate() sees the marker, knows SaveGames holds AP data, stores it and leaves the backup
    // untouched. A second marker records that deactivate() already stored the AP data, so a restore
    // that stops halfway can be repeated. The very first activation also copies every file to a
    // one-time "before archipelago" folder that is never modified afterwards.
    //
    // Files matching a shared pattern (settings, controls, graphics) are never moved.
    class SaveSwap
    {
      public:
        struct Paths
        {
            std::filesystem::path save_games;     // the game's SaveGames folder
            std::filesystem::path profile_store;  // this AP profile's save files
            std::filesystem::path state_dir;      // backup, marker and pristine copy live here
        };

        SaveSwap(Paths paths, std::vector<std::string> shared_patterns);

        bool activate();
        bool deactivate();
        bool is_active() const;

        const Paths& paths() const { return m_paths; }
        std::filesystem::path backup_dir() const;
        std::filesystem::path pristine_dir() const;
        std::filesystem::path marker_file() const;
        std::filesystem::path stored_marker_file() const;

        // Simple glob: '*' matches any run of characters, '?' one character. Case-insensitive.
        static bool matches(const std::string& pattern, const std::string& name);

      private:
        bool is_shared(const std::filesystem::path& relative) const;
        std::vector<std::filesystem::path> swappable_files(const std::filesystem::path& root) const;
        bool copy_swappable(const std::filesystem::path& from, const std::filesystem::path& to) const;
        bool remove_swappable(const std::filesystem::path& root) const;

        Paths m_paths;
        std::vector<std::string> m_shared_patterns;
    };

    // %LOCALAPPDATA%\RoboQuest\Saved\SaveGames on Windows; empty elsewhere.
    std::filesystem::path default_save_games_dir();
} // namespace rqap

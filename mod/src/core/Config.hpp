#pragma once

#include <filesystem>
#include <string>
#include <vector>

namespace rqap
{
    // config.json next to the mod. Players edit it by hand or with the ap_connect console command.
    struct Config
    {
        std::string server = "archipelago.gg:38281";
        std::string slot;
        std::string password;
        // Names the AP profile: its save state and its copy of the game's save files.
        // One profile belongs to one multiworld seed; use a new name for a new seed.
        std::string profile = "archipelago";
        bool auto_connect = true;
        // Swap the game's own save files for this profile's while the mod runs (see SaveSwap).
        bool separate_save = true;
        // Empty = %LOCALAPPDATA%\RoboQuest\Saved\SaveGames.
        std::string save_games_dir;
        // Save files that stay shared with the normal game (settings, key bindings, graphics).
        std::vector<std::string> shared_save_patterns = {"*Controls*", "*Graphics*", "*Settings*", "steam_autocloud.vdf"};

        static Config load(const std::filesystem::path& file);
        void save(const std::filesystem::path& file) const;
    };
} // namespace rqap

#pragma once

#include "ApClient.hpp"
#include "Config.hpp"
#include "Profile.hpp"
#include "SaveSwap.hpp"

#include <filesystem>
#include <memory>
#include <optional>
#include <string>
#include <vector>

namespace rqap
{
    // The mod's native side as the Lua scripts see it: configuration, the AP profile, the separate
    // save and the server connection. Everything here runs on the game thread except ApClient's
    // socket callbacks.
    class Runtime
    {
      public:
        // mod_dir is the mod's folder (Mods/RoboquestAP). Holds config.json and the profiles/ folder.
        explicit Runtime(std::filesystem::path mod_dir);
        ~Runtime();

        // Loads config and profile and, if enabled, swaps in the profile's save files. Call once, as
        // early as possible (before the game reads its save).
        void start();
        // Disconnects and restores the normal save. Safe to call more than once.
        void stop();
        // Restores the normal save only. For process exit, when the socket thread is already gone.
        void restore_save();

        Config& config() { return m_config; }
        void save_config();
        Profile& profile() { return *m_profile; }

        // Connection.
        void connect(const std::vector<std::string>& slot_data_keys);
        void disconnect();
        // "disconnected", "connecting", "connected", "refused" or "wrong_seed".
        std::string status() const;

        struct Update
        {
            bool just_connected = false;
            std::string slot_data_json;
            std::optional<std::vector<int64_t>> items;
            std::vector<std::pair<std::string, std::string>> deaths;
            std::vector<std::string> messages;
            std::vector<ScoutedItem> scouted;
        };
        Update poll();

        // Records a location as checked (saved immediately) and sends it if connected.
        void check(const std::vector<int64_t>& locations);
        bool is_checked(int64_t location) const;
        void goal();
        void death(const std::string& cause);
        void say(const std::string& text);
        void scout(const std::vector<int64_t>& locations);

        const std::filesystem::path& mod_dir() const { return m_mod_dir; }

        // A seed the current profile doesn't belong to: config.json gets a profile of its own for that seed
        // (an existing one bound to it, or a new one), used from the next start of the game, since the save
        // swap happens at start. Returns the profile's name.
        std::string prepare_profile_for_seed(const std::string& seed);

      private:
        std::filesystem::path profile_dir() const;
        void load_profile();

        std::filesystem::path m_mod_dir;
        Config m_config;
        std::unique_ptr<Profile> m_profile;
        std::unique_ptr<SaveSwap> m_save_swap;
        std::vector<std::string> m_slot_data_keys;
        bool m_wrong_seed = false;
        bool m_started = false;
    };

    // The profile name for a seed: "<slot>-<seed>", with characters a folder name can't hold replaced.
    std::string profile_name_for_seed(const std::string& slot, const std::string& seed);

    // "wss://host:port" -> "host:port". APCpp picks wss or ws itself.
    std::string normalize_server_address(std::string address);
} // namespace rqap

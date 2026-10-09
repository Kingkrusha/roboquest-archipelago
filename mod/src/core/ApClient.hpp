#pragma once

#include <cstdint>
#include <mutex>
#include <optional>
#include <string>
#include <utility>
#include <vector>

namespace rqap
{
    enum class ConnectionState
    {
        Disconnected,
        Connecting,
        Connected, // authenticated with the slot
        Refused,
    };

    const char* to_string(ConnectionState state);

    struct ConnectionSettings
    {
        std::string server;
        std::string slot;
        std::string password;
        std::string game = "Roboquest";
        // slot_data keys to collect. APCpp only hands over keys it was told about.
        std::vector<std::string> slot_data_keys;
    };

    // What happened since the last poll.
    struct PollResult
    {
        // True once per successful login; slot_data_json and seed are set with it.
        bool just_connected = false;
        std::string seed;
        std::string slot_data_json;

        // The complete list of items received so far, in server order (index = position).
        // Only filled when it changed.
        std::optional<std::vector<int64_t>> items;

        // Locations the server reports as checked (from this or another client).
        std::vector<int64_t> checked_on_server;

        // DeathLinks from other players: (source, cause).
        std::vector<std::pair<std::string, std::string>> deaths;

        // Chat and item messages to show the player.
        std::vector<std::string> messages;
    };

    // Owns the connection to the Archipelago server through APCpp.
    //
    // APCpp is a global library (one connection per process) that delivers its callbacks on its socket
    // thread. This class collects what those callbacks report under a mutex, and the game thread picks
    // it up with poll(). The game thread never calls into APCpp while holding that mutex, so the two
    // locks never wait on each other.
    class ApClient
    {
      public:
        static ApClient& instance();

        void connect(const ConnectionSettings& settings);
        void disconnect();
        ConnectionState state() const;

        PollResult poll();

        void send_checks(const std::vector<int64_t>& locations);
        void send_goal();
        void send_death(const std::string& cause);
        void say(const std::string& text);

      private:
        ApClient() = default;

        // Filled from APCpp's socket thread.
        mutable std::mutex m_mutex;
        std::vector<int64_t> m_items;
        bool m_items_changed = false;
        std::vector<int64_t> m_checked_on_server;
        std::vector<std::pair<std::string, std::string>> m_deaths;
        std::vector<std::pair<std::string, std::string>> m_slot_data; // key, raw JSON

        // Game thread only.
        bool m_started = false;
        bool m_was_authenticated = false;
        std::vector<std::string> m_slot_data_keys;
    };
} // namespace rqap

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

    // Which server messages show on screen: an item this slot received, one it sent to another player, and
    // hints (the server only sends a player the hints that involve them).
    enum class MessageKind
    {
        ItemReceived,
        ItemSent,
        Hint,
        Other,
    };
    bool shows_on_screen(MessageKind kind, const std::string& sender, const std::string& own_name);

    struct ConnectionSettings
    {
        std::string server;
        std::string slot;
        std::string password;
        std::string game = "Roboquest";
        // slot_data keys to collect. APCpp only hands over keys it was told about.
        std::vector<std::string> slot_data_keys;
    };

    // What a location holds, from a scout.
    struct ScoutedItem
    {
        int64_t location = 0;
        int64_t item = 0;
        int player = 0;  // who gets it
        int flags = 0;   // 1 progression, 2 useful, 4 trap
        bool own = false; // this slot gets it
        std::string item_name;
        std::string player_name;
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

        // Messages to show the player: items this slot received, items it sent to others, and hints (Dominic,
        // 0.3.0: only those on screen). Everything else the server prints is only logged.
        std::vector<std::string> messages;

        // Answers to scout().
        std::vector<ScoutedItem> scouted;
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
        // Asks what the locations hold, without hinting them; the answer comes with a later poll().
        void scout(const std::vector<int64_t>& locations);

      private:
        ApClient() = default;

        // Filled from APCpp's socket thread.
        mutable std::mutex m_mutex;
        std::vector<int64_t> m_items;
        bool m_items_changed = false;
        std::vector<int64_t> m_checked_on_server;
        std::vector<std::pair<std::string, std::string>> m_deaths;
        std::vector<std::pair<std::string, std::string>> m_slot_data; // key, raw JSON
        std::vector<ScoutedItem> m_scouted;

        // Game thread only.
        bool m_started = false;
        bool m_was_authenticated = false;
        std::vector<std::string> m_slot_data_keys;
        std::string m_own_name; // the slot name, which is also the player's name in item messages
    };
} // namespace rqap

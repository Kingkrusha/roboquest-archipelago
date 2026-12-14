#include "ApClient.hpp"

#include "Json.hpp"
#include "Log.hpp"

#include <Archipelago.h>

#include <memory>

namespace rqap
{
    const char* to_string(ConnectionState state)
    {
        switch (state)
        {
        case ConnectionState::Disconnected:
            return "disconnected";
        case ConnectionState::Connecting:
            return "connecting";
        case ConnectionState::Connected:
            return "connected";
        case ConnectionState::Refused:
            return "refused";
        }
        return "unknown";
    }

    ApClient& ApClient::instance()
    {
        static ApClient client;
        return client;
    }

    void ApClient::connect(const ConnectionSettings& settings)
    {
        disconnect();

        {
            std::lock_guard lock(m_mutex);
            m_items.clear();
            m_items_changed = false;
            m_checked_on_server.clear();
            m_deaths.clear();
            m_slot_data.clear();
            m_scouted.clear();
        }
        m_slot_data_keys = settings.slot_data_keys;
        m_own_name = settings.slot;
        m_was_authenticated = false;

        log("Connecting to " + settings.server + " as " + settings.slot);
        AP_Init(settings.server.c_str(), settings.game.c_str(), settings.slot.c_str(), settings.password.c_str());

        // Archipelago protocol version this client was written against.
        AP_NetworkVersion version{0, 6, 0};
        AP_SetClientVersion(&version);
        AP_SetDeathLinkSupported(true);
        AP_EnableQueueItemRecvMsgs(true);
        AP_SetLoggingCallback([](std::string line) { log(line); });

        // All callbacks below run on APCpp's socket thread.
        AP_SetItemClearCallback([this] {
            std::lock_guard lock(m_mutex);
            m_items.clear();
            m_items_changed = true;
        });
        AP_SetItemRecvCallback([this](int64_t item, bool) {
            std::lock_guard lock(m_mutex);
            m_items.push_back(item);
            m_items_changed = true;
        });
        AP_SetLocationCheckedCallback([this](int64_t location) {
            std::lock_guard lock(m_mutex);
            m_checked_on_server.push_back(location);
        });
        AP_SetDeathLinkRecvCallback([this](std::string source, std::string cause) {
            std::lock_guard lock(m_mutex);
            m_deaths.emplace_back(std::move(source), std::move(cause));
        });
        AP_SetLocationInfoCallback([this](std::vector<AP_NetworkItem> items) {
            const int own_slot = AP_GetPlayerID();
            std::lock_guard lock(m_mutex);
            for (auto& item : items)
            {
                ScoutedItem scouted;
                scouted.location = item.location;
                scouted.item = item.item;
                scouted.player = item.player;
                scouted.flags = item.flags;
                scouted.own = item.player == own_slot;
                scouted.item_name = std::move(item.itemName);
                scouted.player_name = std::move(item.playerName);
                m_scouted.push_back(std::move(scouted));
            }
        });
        for (const auto& key : m_slot_data_keys)
        {
            AP_RegisterSlotDataRawCallback(key, [this, key](std::string json) {
                std::lock_guard lock(m_mutex);
                m_slot_data.emplace_back(key, std::move(json));
            });
        }

        AP_Start();
        m_started = true;
    }

    void ApClient::disconnect()
    {
        if (m_started)
        {
            AP_Shutdown();
            m_started = false;
            m_was_authenticated = false;
            log("Disconnected");
        }
    }

    ConnectionState ApClient::state() const
    {
        if (!m_started)
        {
            return ConnectionState::Disconnected;
        }
        switch (AP_GetConnectionStatus())
        {
        case AP_ConnectionStatus::Authenticated:
            return ConnectionState::Connected;
        case AP_ConnectionStatus::ConnectionRefused:
            return ConnectionState::Refused;
        case AP_ConnectionStatus::Connected:
        case AP_ConnectionStatus::Disconnected:
            break;
        }
        return ConnectionState::Connecting;
    }

    bool shows_on_screen(MessageKind kind, const std::string& sender, const std::string& own_name)
    {
        switch (kind)
        {
        case MessageKind::ItemReceived:
        case MessageKind::Hint:
            return true;
        case MessageKind::ItemSent:
            // The server tells every player about every item sent; only this slot's finds show.
            return !own_name.empty() && sender == own_name;
        case MessageKind::Other:
            break;
        }
        return false;
    }

    PollResult ApClient::poll()
    {
        PollResult result;
        if (!m_started)
        {
            return result;
        }

        const bool authenticated = AP_GetConnectionStatus() == AP_ConnectionStatus::Authenticated;

        // Chat, hints and item lines. Safe from this thread with the APCpp patch. Only this slot's items and hints
        // show on screen; the rest goes to the log.
        while (AP_IsMessagePending())
        {
            if (AP_Message* message = AP_GetLatestMessage())
            {
                MessageKind kind = MessageKind::Other;
                std::string sender;
                if (message->type == AP_MessageType::ItemRecv)
                {
                    kind = MessageKind::ItemReceived;
                }
                else if (message->type == AP_MessageType::Hint)
                {
                    kind = MessageKind::Hint;
                }
                else if (message->type == AP_MessageType::ItemSend)
                {
                    kind = MessageKind::ItemSent;
                    sender = static_cast<AP_ItemSendMessage*>(message)->sendPlayer;
                }
                if (shows_on_screen(kind, sender, m_own_name))
                {
                    result.messages.push_back(message->text);
                }
                else
                {
                    log("Server: " + message->text);
                }
            }
            AP_ClearLatestMessage();
        }

        std::string seed;
        if (authenticated && !m_was_authenticated)
        {
            AP_RoomInfo room{};
            AP_GetRoomInfo(&room);
            seed = room.seed_name;
        }

        {
            std::lock_guard lock(m_mutex);
            if (m_items_changed)
            {
                result.items = m_items;
                m_items_changed = false;
            }
            result.checked_on_server.swap(m_checked_on_server);
            result.deaths.swap(m_deaths);
            result.scouted.swap(m_scouted);

            if (authenticated && !m_was_authenticated)
            {
                result.just_connected = true;
                result.seed = seed;
                Json::Value slot_data(Json::objectValue);
                for (const auto& [key, json] : m_slot_data)
                {
                    Json::Value value;
                    if (parse_json(json, value))
                    {
                        slot_data[key] = value;
                    }
                }
                m_slot_data.clear();
                result.slot_data_json = to_json(slot_data);
            }
        }
        m_was_authenticated = authenticated;
        return result;
    }

    void ApClient::send_checks(const std::vector<int64_t>& locations)
    {
        if (state() != ConnectionState::Connected || locations.empty())
        {
            return;
        }
        AP_SendItem(std::set<int64_t>(locations.begin(), locations.end()));
    }

    void ApClient::send_goal()
    {
        if (state() == ConnectionState::Connected)
        {
            AP_StoryComplete();
        }
    }

    void ApClient::send_death(const std::string& cause)
    {
        if (state() == ConnectionState::Connected)
        {
            AP_DeathLinkSend(cause);
        }
    }

    void ApClient::scout(const std::vector<int64_t>& locations)
    {
        if (state() != ConnectionState::Connected || locations.empty())
        {
            return;
        }
        AP_SendLocationScouts(std::set<int64_t>(locations.begin(), locations.end()), 0);
    }

    void ApClient::say(const std::string& text)
    {
        if (state() == ConnectionState::Connected)
        {
            AP_Say(text);
        }
    }
} // namespace rqap

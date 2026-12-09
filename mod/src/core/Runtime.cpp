#include "Runtime.hpp"

#include "Log.hpp"
#include "SaveGuard.hpp"

namespace fs = std::filesystem;

namespace rqap
{
    Runtime::Runtime(fs::path mod_dir) : m_mod_dir(std::move(mod_dir))
    {
    }

    Runtime::~Runtime()
    {
        stop();
    }

    fs::path Runtime::profile_dir() const
    {
        return m_mod_dir / "profiles" / m_config.profile;
    }

    void Runtime::load_profile()
    {
        m_profile = std::make_unique<Profile>(profile_dir() / "ap_state.json");
        m_profile->load();
    }

    void Runtime::start()
    {
        if (m_started)
        {
            return;
        }
        m_started = true;
        m_config = Config::load(m_mod_dir / "config.json");
        load_profile();
        log("Profile '" + m_config.profile + "'" + (m_profile->seed().empty() ? " (not bound to a seed yet)" : " for seed " + m_profile->seed()));

        if (m_config.separate_save)
        {
            m_save_swap = make_save_swap(m_mod_dir, profile_dir(), m_config);
            if (!m_save_swap)
            {
                log("Separate save: no SaveGames folder known on this system; set save_games_dir in config.json");
            }
            else if (!m_save_swap->activate())
            {
                log("Separate save: could not swap in the profile's save files; the normal save stays in use");
                m_save_swap.reset();
            }
            else if (start_save_guard(m_mod_dir, profile_dir()))
            {
                log("Separate save: the save guard puts the normal save back after the game closes");
            }
            else
            {
                log("Separate save: could not start " + save_guard_path(m_mod_dir).string() +
                    "; the normal save comes back on the next start of the game with the mod");
            }
        }
    }

    void Runtime::stop()
    {
        if (!m_started)
        {
            return;
        }
        m_started = false;
        ApClient::instance().disconnect();
        restore_save();
    }

    void Runtime::restore_save()
    {
        if (m_save_swap)
        {
            m_save_swap->deactivate();
            m_save_swap.reset();
        }
    }

    void Runtime::save_config()
    {
        m_config.save(m_mod_dir / "config.json");
    }

    void Runtime::connect(const std::vector<std::string>& slot_data_keys)
    {
        m_slot_data_keys = slot_data_keys;
        m_wrong_seed = false;
        if (m_config.slot.empty())
        {
            log("No slot name set. Use: ap_connect <server:port> <slot> [password]");
            return;
        }
        ConnectionSettings settings;
        settings.server = normalize_server_address(m_config.server);
        settings.slot = m_config.slot;
        settings.password = m_config.password;
        settings.slot_data_keys = slot_data_keys;
        ApClient::instance().connect(settings);
    }

    void Runtime::disconnect()
    {
        ApClient::instance().disconnect();
    }

    std::string Runtime::status() const
    {
        if (m_wrong_seed)
        {
            return "wrong_seed";
        }
        return to_string(ApClient::instance().state());
    }

    Runtime::Update Runtime::poll()
    {
        Update update;
        if (m_wrong_seed)
        {
            return update;
        }
        auto result = ApClient::instance().poll();

        if (result.just_connected)
        {
            if (!m_profile->bind(result.seed, m_config.slot))
            {
                // A new seed. The save in use is the old seed's, so nothing is sent this session; the next start
                // swaps in a fresh save for the new seed (Dominic, 2026-12-09: no editing config.json by hand).
                const std::string old_profile = m_config.profile;
                const std::string old_seed = m_profile->seed();
                const std::string next = prepare_profile_for_seed(result.seed);
                log("Profile '" + old_profile + "' belongs to seed " + old_seed + ", but the server runs seed " + result.seed +
                    ". The next start of the game uses profile '" + next + "' with a fresh save for this seed.");
                m_wrong_seed = true;
                ApClient::instance().disconnect();
                update.messages.push_back("Archipelago: this is a new seed. Close the game and start it again to play it on a fresh save.");
                return update;
            }
            log("Connected to seed " + result.seed);
            update.just_connected = true;
            update.slot_data_json = result.slot_data_json;

            // Anything checked while offline, and the goal if it was reached offline.
            const auto& checked = m_profile->checked();
            ApClient::instance().send_checks(std::vector<int64_t>(checked.begin(), checked.end()));
            if (m_profile->goal_done())
            {
                ApClient::instance().send_goal();
            }
        }

        for (auto location : result.checked_on_server)
        {
            // Checked by a co-op partner or a previous install: remember it so it is never sent again
            // and the Lua side can see it.
            if (!m_profile->is_checked(location))
            {
                m_profile->add_checked(location);
            }
        }

        update.items = std::move(result.items);
        update.deaths = std::move(result.deaths);
        update.messages = std::move(result.messages);
        update.scouted = std::move(result.scouted);
        return update;
    }

    void Runtime::check(const std::vector<int64_t>& locations)
    {
        std::vector<int64_t> fresh;
        for (auto location : locations)
        {
            if (m_profile->add_checked(location))
            {
                fresh.push_back(location);
            }
        }
        if (!fresh.empty() && !m_wrong_seed)
        {
            ApClient::instance().send_checks(fresh);
        }
    }

    bool Runtime::is_checked(int64_t location) const
    {
        return m_profile->is_checked(location);
    }

    void Runtime::goal()
    {
        m_profile->set_goal_done();
        if (!m_wrong_seed)
        {
            ApClient::instance().send_goal();
        }
    }

    void Runtime::death(const std::string& cause)
    {
        if (!m_wrong_seed)
        {
            ApClient::instance().send_death(cause);
        }
    }

    void Runtime::say(const std::string& text)
    {
        if (!m_wrong_seed)
        {
            ApClient::instance().say(text);
        }
    }

    void Runtime::scout(const std::vector<int64_t>& locations)
    {
        if (!m_wrong_seed)
        {
            ApClient::instance().scout(locations);
        }
    }

    std::string profile_name_for_seed(const std::string& slot, const std::string& seed)
    {
        std::string name = (slot.empty() ? std::string("archipelago") : slot) + "-" + seed;
        for (char& c : name)
        {
            const bool plain = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '-' || c == '_';
            if (!plain)
            {
                c = '_';
            }
        }
        return name;
    }

    std::string Runtime::prepare_profile_for_seed(const std::string& seed)
    {
        const std::string base = profile_name_for_seed(m_config.slot, seed);
        std::string name = base;
        for (int n = 2;; ++n)
        {
            Profile candidate(m_mod_dir / "profiles" / name / "ap_state.json");
            candidate.load();
            if (candidate.seed().empty() || candidate.seed() == seed)
            {
                break; // new, or already this seed's
            }
            name = base + "-" + std::to_string(n);
        }
        m_config.profile = name;
        save_config();
        return name;
    }

    std::string normalize_server_address(std::string address)
    {
        while (!address.empty() && address.front() == ' ')
        {
            address.erase(address.begin());
        }
        for (const char* scheme : {"wss://", "ws://"})
        {
            if (address.rfind(scheme, 0) == 0)
            {
                address.erase(0, std::char_traits<char>::length(scheme));
            }
        }
        while (!address.empty() && (address.back() == '/' || address.back() == ' '))
        {
            address.pop_back();
        }
        return address;
    }
} // namespace rqap

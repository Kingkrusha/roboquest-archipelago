#pragma once

#include <cstdint>
#include <filesystem>
#include <set>
#include <string>

#include <json/json.h>

namespace rqap
{
    // Everything the mod must remember for one AP profile, saved as JSON after every change:
    // which seed it belongs to, every location it has checked (so offline checks are sent on the
    // next connect), whether the goal was reached, and a small key/value store for the Lua side.
    class Profile
    {
      public:
        explicit Profile(std::filesystem::path file);

        void load();
        void save() const;

        const std::filesystem::path& file() const { return m_file; }

        const std::string& seed() const { return m_seed; }
        const std::string& slot() const { return m_slot; }
        // Ties an unbound profile to a seed. Returns false (and changes nothing) if it is already
        // bound to a different seed.
        bool bind(const std::string& seed, const std::string& slot);

        // Returns true if the location was new.
        bool add_checked(int64_t location);
        bool is_checked(int64_t location) const { return m_checked.contains(location); }
        const std::set<int64_t>& checked() const { return m_checked; }

        bool goal_done() const { return m_goal_done; }
        void set_goal_done();

        const Json::Value& store() const { return m_store; }
        Json::Value get(const std::string& key) const;
        void set(const std::string& key, const Json::Value& value);

      private:
        std::filesystem::path m_file;
        std::string m_seed;
        std::string m_slot;
        std::set<int64_t> m_checked;
        bool m_goal_done = false;
        Json::Value m_store = Json::objectValue;
    };
} // namespace rqap

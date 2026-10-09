#include "Profile.hpp"

#include "Json.hpp"
#include "Log.hpp"

namespace rqap
{
    Profile::Profile(std::filesystem::path file) : m_file(std::move(file))
    {
    }

    void Profile::load()
    {
        Json::Value root;
        if (!read_json_file(m_file, root))
        {
            return;
        }
        m_seed = root.get("seed", "").asString();
        m_slot = root.get("slot", "").asString();
        m_goal_done = root.get("goal_done", false).asBool();
        m_checked.clear();
        for (const auto& location : root["checked"])
        {
            m_checked.insert(location.asInt64());
        }
        m_store = root["store"].isObject() ? root["store"] : Json::Value(Json::objectValue);
    }

    void Profile::save() const
    {
        Json::Value root;
        root["seed"] = m_seed;
        root["slot"] = m_slot;
        root["goal_done"] = m_goal_done;
        root["checked"] = Json::arrayValue;
        for (auto location : m_checked)
        {
            root["checked"].append(Json::Int64(location));
        }
        root["store"] = m_store;
        write_json_file(m_file, root);
    }

    bool Profile::bind(const std::string& seed, const std::string& slot)
    {
        if (!m_seed.empty() && m_seed != seed)
        {
            return false;
        }
        if (m_seed != seed || m_slot != slot)
        {
            m_seed = seed;
            m_slot = slot;
            save();
        }
        return true;
    }

    bool Profile::add_checked(int64_t location)
    {
        if (!m_checked.insert(location).second)
        {
            return false;
        }
        save();
        return true;
    }

    void Profile::set_goal_done()
    {
        if (!m_goal_done)
        {
            m_goal_done = true;
            save();
        }
    }

    Json::Value Profile::get(const std::string& key) const
    {
        return m_store.isMember(key) ? m_store[key] : Json::Value();
    }

    void Profile::set(const std::string& key, const Json::Value& value)
    {
        if (value.isNull())
        {
            m_store.removeMember(key);
        }
        else
        {
            m_store[key] = value;
        }
        save();
    }
} // namespace rqap

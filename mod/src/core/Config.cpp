#include "Config.hpp"

#include "Json.hpp"
#include "Log.hpp"

namespace rqap
{
    Config Config::load(const std::filesystem::path& file)
    {
        Config config;
        Json::Value root;
        if (!read_json_file(file, root))
        {
            log("No usable config at " + file.string() + ", writing defaults");
            config.save(file);
            return config;
        }

        config.server = root.get("server", config.server).asString();
        config.slot = root.get("slot", config.slot).asString();
        config.password = root.get("password", config.password).asString();
        config.profile = root.get("profile", config.profile).asString();
        config.auto_connect = root.get("auto_connect", config.auto_connect).asBool();
        config.separate_save = root.get("separate_save", config.separate_save).asBool();
        config.save_games_dir = root.get("save_games_dir", config.save_games_dir).asString();
        if (root["shared_save_patterns"].isArray())
        {
            config.shared_save_patterns.clear();
            for (const auto& pattern : root["shared_save_patterns"])
            {
                config.shared_save_patterns.push_back(pattern.asString());
            }
        }
        if (config.profile.empty())
        {
            config.profile = "archipelago";
        }
        return config;
    }

    void Config::save(const std::filesystem::path& file) const
    {
        Json::Value root;
        root["server"] = server;
        root["slot"] = slot;
        root["password"] = password;
        root["profile"] = profile;
        root["auto_connect"] = auto_connect;
        root["separate_save"] = separate_save;
        root["save_games_dir"] = save_games_dir;
        root["shared_save_patterns"] = Json::arrayValue;
        for (const auto& pattern : shared_save_patterns)
        {
            root["shared_save_patterns"].append(pattern);
        }
        write_json_file(file, root);
    }
} // namespace rqap

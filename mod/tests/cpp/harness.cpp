// Drives rqap_core against a real Archipelago server, the way the game would.
// Used by tests/integration/run.py; prints one JSON object per line on stdout.
//
//   rqap_harness --dir <scratch dir> --server <host:port> --slot <name> [--password <pw>]
//                [--keys k1,k2,...] [--check id,id,...] [--scout id,id,...] [--expect-items N]
//                [--goal] [--death]
//                [--timeout seconds]

#include "core/Config.hpp"
#include "core/Json.hpp"
#include "core/Log.hpp"
#include "core/Runtime.hpp"

#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <iostream>
#include <sstream>
#include <string>
#include <thread>
#include <vector>

namespace
{
    std::vector<std::string> split(const std::string& text)
    {
        std::vector<std::string> parts;
        std::stringstream stream(text);
        std::string part;
        while (std::getline(stream, part, ','))
        {
            if (!part.empty())
            {
                parts.push_back(part);
            }
        }
        return parts;
    }

    void emit(const Json::Value& value)
    {
        std::cout << rqap::to_json(value, false) << std::endl;
    }

    void emit_event(const char* event)
    {
        Json::Value value;
        value["event"] = event;
        emit(value);
    }

    int fail(const std::string& reason)
    {
        Json::Value value;
        value["event"] = "error";
        value["reason"] = reason;
        emit(value);
        return 1;
    }
} // namespace

int main(int argc, char** argv)
{
    std::string dir, server, slot, password;
    std::vector<std::string> keys;
    std::vector<int64_t> checks;
    std::vector<int64_t> scouts;
    size_t expect_items = 0;
    bool goal = false, death = false;
    int timeout = 60;

    for (int i = 1; i < argc; ++i)
    {
        const std::string arg = argv[i];
        auto next = [&]() -> std::string {
            if (i + 1 >= argc)
            {
                std::cerr << "missing value for " << arg << "\n";
                std::exit(2);
            }
            return argv[++i];
        };
        if (arg == "--dir") dir = next();
        else if (arg == "--server") server = next();
        else if (arg == "--slot") slot = next();
        else if (arg == "--password") password = next();
        else if (arg == "--keys") keys = split(next());
        else if (arg == "--check")
        {
            for (const auto& id : split(next()))
            {
                checks.push_back(std::stoll(id));
            }
        }
        else if (arg == "--scout")
        {
            for (const auto& id : split(next()))
            {
                scouts.push_back(std::stoll(id));
            }
        }
        else if (arg == "--expect-items") expect_items = std::stoul(next());
        else if (arg == "--goal") goal = true;
        else if (arg == "--death") death = true;
        else if (arg == "--timeout") timeout = std::stoi(next());
        else
        {
            std::cerr << "unknown argument " << arg << "\n";
            return 2;
        }
    }
    if (dir.empty() || server.empty() || slot.empty())
    {
        std::cerr << "--dir, --server and --slot are required\n";
        return 2;
    }

    rqap::set_log_sink([](const std::string& line) { std::cerr << "[rqap] " << line << "\n"; });

    rqap::Config config;
    config.server = server;
    config.slot = slot;
    config.password = password;
    config.separate_save = false;
    std::filesystem::create_directories(dir);
    config.save(std::filesystem::path(dir) / "config.json");

    rqap::Runtime runtime(dir);
    runtime.start();
    runtime.connect(keys);

    const auto deadline = std::chrono::steady_clock::now() + std::chrono::seconds(timeout);
    auto timed_out = [&] { return std::chrono::steady_clock::now() > deadline; };

    bool connected = false;
    bool checks_sent = false;
    bool scouts_sent = false;
    size_t scouted = 0;
    std::vector<int64_t> items;
    while (true)
    {
        if (timed_out())
        {
            return fail("timeout (status " + runtime.status() + ", " + std::to_string(items.size()) + " items)");
        }
        const auto status = runtime.status();
        if (status == "refused" || status == "wrong_seed")
        {
            return fail("connection " + status);
        }

        auto update = runtime.poll();
        if (update.just_connected)
        {
            connected = true;
            Json::Value value;
            value["event"] = "connected";
            Json::Value slot_data;
            rqap::parse_json(update.slot_data_json, slot_data);
            value["slot_data"] = slot_data;
            emit(value);
        }
        if (update.items)
        {
            items = *update.items;
            Json::Value value;
            value["event"] = "items";
            value["items"] = Json::Value(Json::arrayValue);
            for (auto item : items)
            {
                value["items"].append(static_cast<Json::Int64>(item));
            }
            emit(value);
        }

        for (const auto& item : update.scouted)
        {
            Json::Value value;
            value["event"] = "scouted";
            value["location"] = static_cast<Json::Int64>(item.location);
            value["item"] = static_cast<Json::Int64>(item.item);
            value["player"] = item.player;
            value["flags"] = item.flags;
            value["own"] = item.own;
            value["item_name"] = item.item_name;
            value["player_name"] = item.player_name;
            emit(value);
            ++scouted;
        }
        if (connected && !scouts_sent)
        {
            runtime.scout(scouts);
            scouts_sent = true;
        }
        if (connected && !checks_sent)
        {
            runtime.check(checks);
            checks_sent = true;
            emit_event("checks_sent");
        }
        if (connected && checks_sent && items.size() >= expect_items && scouted >= scouts.size())
        {
            break;
        }
        std::this_thread::sleep_for(std::chrono::milliseconds(50));
    }

    if (death)
    {
        runtime.death("harness");
        emit_event("death_sent");
    }
    if (goal)
    {
        runtime.goal();
        emit_event("goal_sent");
    }
    // Give the socket thread a moment to flush what was just sent.
    for (int i = 0; i < 20; ++i)
    {
        runtime.poll();
        std::this_thread::sleep_for(std::chrono::milliseconds(50));
    }
    runtime.stop();
    emit_event("done");
    return 0;
}

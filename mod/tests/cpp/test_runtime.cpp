#include "test.hpp"
#include "temp_dir.hpp"

#include "core/Runtime.hpp"

TEST(server_address_normalization)
{
    CHECK(rqap::normalize_server_address("wss://archipelago.gg:38281/") == "archipelago.gg:38281");
    CHECK(rqap::normalize_server_address(" ws://localhost:38281") == "localhost:38281");
    CHECK(rqap::normalize_server_address("localhost") == "localhost");
}

TEST(runtime_records_checks_offline)
{
    TempDir dir;
    write_file(dir.path / "config.json", R"({"slot": "Robo", "profile": "test", "separate_save": false, "auto_connect": false})");
    {
        rqap::Runtime runtime(dir.path);
        runtime.start();
        CHECK(runtime.config().slot == "Robo");
        CHECK(runtime.status() == "disconnected");
        runtime.check({1381040128, 1381040129});
        CHECK(runtime.is_checked(1381040129));
        runtime.goal();
        runtime.stop();
    }
    rqap::Runtime again(dir.path);
    again.start();
    CHECK(again.is_checked(1381040128));
    CHECK(again.profile().goal_done());
    again.stop();
}

TEST(config_defaults_are_written)
{
    // Config::load, not Runtime: a default Runtime would swap this machine's real Roboquest save.
    TempDir dir;
    const auto config = rqap::Config::load(dir.path / "config.json");
    CHECK(std::filesystem::exists(dir.path / "config.json"));
    CHECK(config.profile == "archipelago");
    CHECK(config.separate_save);
    CHECK(rqap::Config::load(dir.path / "config.json").server == "archipelago.gg:38281");
}

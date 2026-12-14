#include "test.hpp"
#include "temp_dir.hpp"

#include "core/ApClient.hpp"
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

TEST(profile_name_for_a_seed)
{
    CHECK(rqap::profile_name_for_seed("kingkrusha", "02689561587025272279") == "kingkrusha-02689561587025272279");
    CHECK(rqap::profile_name_for_seed("Robo Quest!", "1") == "Robo_Quest_-1");
    CHECK(rqap::profile_name_for_seed("", "7") == "archipelago-7");
}

TEST(a_new_seed_gets_its_own_profile_for_the_next_start)
{
    // Dominic (2026-12-09): a new seed shouldn't need a profile name typed into config.json.
    TempDir dir;
    write_file(dir.path / "config.json", R"({"slot": "Robo", "profile": "old", "separate_save": false, "auto_connect": false})");
    rqap::Runtime runtime(dir.path);
    runtime.start();
    runtime.profile().bind("111", "Robo");
    runtime.profile().save();
    CHECK(runtime.prepare_profile_for_seed("222") == "Robo-222");
    CHECK(rqap::Config::load(dir.path / "config.json").profile == "Robo-222");
    CHECK(rqap::Config::load(dir.path / "config.json").slot == "Robo");

    // A profile of that name that belongs to yet another seed is never reused.
    rqap::Profile taken(dir.path / "profiles" / "Robo-333" / "ap_state.json");
    taken.bind("999", "Robo");
    taken.save();
    CHECK(runtime.prepare_profile_for_seed("333") == "Robo-333-2");
    // One already bound to the seed is.
    rqap::Profile mine(dir.path / "profiles" / "Robo-444" / "ap_state.json");
    mine.bind("444", "Robo");
    mine.save();
    CHECK(runtime.prepare_profile_for_seed("444") == "Robo-444");
    runtime.stop();
}

TEST(only_this_slots_items_show_on_screen)
{
    using rqap::MessageKind;
    CHECK(rqap::shows_on_screen(MessageKind::ItemReceived, "", "Me"));
    CHECK(rqap::shows_on_screen(MessageKind::ItemSent, "Me", "Me"));
    CHECK(!rqap::shows_on_screen(MessageKind::ItemSent, "Friend", "Me"));
    CHECK(!rqap::shows_on_screen(MessageKind::ItemSent, "", ""));
    CHECK(rqap::shows_on_screen(MessageKind::Hint, "", "Me"));
    CHECK(!rqap::shows_on_screen(MessageKind::Other, "Me", "Me"));
}

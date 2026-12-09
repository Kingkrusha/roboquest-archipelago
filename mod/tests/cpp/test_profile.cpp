#include "test.hpp"
#include "temp_dir.hpp"

#include "core/Profile.hpp"

TEST(profile_round_trips)
{
    TempDir dir;
    const auto file = dir.path / "p" / "ap_state.json";
    {
        rqap::Profile profile(file);
        profile.load();
        CHECK(profile.seed().empty());
        CHECK(profile.bind("seed-1", "Robo"));
        CHECK(profile.add_checked(1381040128));
        CHECK(!profile.add_checked(1381040128));
        profile.set("items_applied", Json::Value(3));
        profile.set_goal_done();
    }
    rqap::Profile reloaded(file);
    reloaded.load();
    CHECK(reloaded.seed() == "seed-1");
    CHECK(reloaded.slot() == "Robo");
    CHECK(reloaded.is_checked(1381040128));
    CHECK(reloaded.goal_done());
    CHECK(reloaded.get("items_applied").asInt() == 3);
    CHECK(reloaded.get("missing").isNull());
}

TEST(profile_refuses_other_seed)
{
    TempDir dir;
    rqap::Profile profile(dir.path / "ap_state.json");
    CHECK(profile.bind("seed-1", "Robo"));
    CHECK(profile.bind("seed-1", "Robo"));
    CHECK(!profile.bind("seed-2", "Robo"));
    CHECK(profile.seed() == "seed-1");
}

TEST(profile_store_removes_null)
{
    TempDir dir;
    rqap::Profile profile(dir.path / "ap_state.json");
    profile.set("key", Json::Value("value"));
    profile.set("key", Json::Value());
    CHECK(!profile.store().isMember("key"));
}

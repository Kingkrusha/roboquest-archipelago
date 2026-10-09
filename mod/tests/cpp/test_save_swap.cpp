#include "test.hpp"
#include "temp_dir.hpp"

#include "core/SaveSwap.hpp"

namespace
{
    rqap::SaveSwap make_swap(const TempDir& dir)
    {
        return rqap::SaveSwap({dir.path / "SaveGames", dir.path / "mod" / "profiles" / "ap" / "SaveGames", dir.path / "mod" / "profiles" / "_save_swap"},
                              {"*Controls*", "*Graphics*", "*Settings*"});
    }
} // namespace

TEST(glob_matching)
{
    CHECK(rqap::SaveSwap::matches("*Controls*", "BP_SaveGame_Controls.sav"));
    CHECK(rqap::SaveSwap::matches("*controls*", "ControlsSave.sav"));
    CHECK(rqap::SaveSwap::matches("Profile?.sav", "Profile1.sav"));
    CHECK(!rqap::SaveSwap::matches("*Controls*", "Profile.sav"));
    CHECK(rqap::SaveSwap::matches("*", ""));
}

TEST(swap_and_restore)
{
    TempDir dir;
    write_file(dir.path / "SaveGames" / "Profile.sav", "normal profile");
    write_file(dir.path / "SaveGames" / "123" / "Run.sav", "normal run");
    write_file(dir.path / "SaveGames" / "Settings.sav", "settings");

    auto swap = make_swap(dir);
    CHECK(swap.activate());
    CHECK(swap.is_active());
    // A fresh profile starts with no save files; shared settings stay.
    CHECK(!std::filesystem::exists(dir.path / "SaveGames" / "Profile.sav"));
    CHECK(!std::filesystem::exists(dir.path / "SaveGames" / "123" / "Run.sav"));
    CHECK(read_file(dir.path / "SaveGames" / "Settings.sav") == "settings");
    CHECK(read_file(swap.pristine_dir() / "Profile.sav") == "normal profile");

    // The game writes AP progress.
    write_file(dir.path / "SaveGames" / "Profile.sav", "ap profile");
    write_file(dir.path / "SaveGames" / "Settings.sav", "settings changed while playing AP");

    CHECK(swap.deactivate());
    CHECK(!swap.is_active());
    CHECK(read_file(dir.path / "SaveGames" / "Profile.sav") == "normal profile");
    CHECK(read_file(dir.path / "SaveGames" / "123" / "Run.sav") == "normal run");
    CHECK(read_file(dir.path / "SaveGames" / "Settings.sav") == "settings changed while playing AP");

    // Next session gets the AP progress back.
    CHECK(swap.activate());
    CHECK(read_file(dir.path / "SaveGames" / "Profile.sav") == "ap profile");
    CHECK(!std::filesystem::exists(dir.path / "SaveGames" / "123" / "Run.sav"));
    CHECK(swap.deactivate());
    CHECK(read_file(dir.path / "SaveGames" / "Profile.sav") == "normal profile");
}

TEST(swap_survives_a_crash)
{
    TempDir dir;
    write_file(dir.path / "SaveGames" / "Profile.sav", "normal profile");
    {
        auto swap = make_swap(dir);
        CHECK(swap.activate());
        write_file(dir.path / "SaveGames" / "Profile.sav", "ap progress before crash");
        // No deactivate(): the game crashed.
    }
    auto swap = make_swap(dir);
    CHECK(swap.is_active());
    CHECK(swap.activate());
    // AP progress kept, normal save still safe in the backup.
    CHECK(read_file(dir.path / "SaveGames" / "Profile.sav") == "ap progress before crash");
    CHECK(read_file(swap.backup_dir() / "Profile.sav") == "normal profile");
    CHECK(swap.deactivate());
    CHECK(read_file(dir.path / "SaveGames" / "Profile.sav") == "normal profile");
    CHECK(read_file(dir.path / "mod" / "profiles" / "ap" / "SaveGames" / "Profile.sav") == "ap progress before crash");
}

TEST(pristine_copy_is_made_once)
{
    TempDir dir;
    write_file(dir.path / "SaveGames" / "Profile.sav", "original");
    auto swap = make_swap(dir);
    CHECK(swap.activate());
    CHECK(swap.deactivate());
    write_file(dir.path / "SaveGames" / "Profile.sav", "played normally later");
    CHECK(swap.activate());
    CHECK(swap.deactivate());
    CHECK(read_file(swap.pristine_dir() / "Profile.sav") == "original");
    CHECK(read_file(dir.path / "SaveGames" / "Profile.sav") == "played normally later");
}

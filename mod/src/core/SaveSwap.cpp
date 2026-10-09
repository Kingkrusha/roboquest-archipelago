#include "SaveSwap.hpp"

#include "Log.hpp"

#include <algorithm>
#include <cctype>
#include <cstdlib>
#include <fstream>

namespace fs = std::filesystem;

namespace rqap
{
    SaveSwap::SaveSwap(Paths paths, std::vector<std::string> shared_patterns)
        : m_paths(std::move(paths)), m_shared_patterns(std::move(shared_patterns))
    {
    }

    fs::path SaveSwap::backup_dir() const { return m_paths.state_dir / "normal_save_backup"; }
    fs::path SaveSwap::pristine_dir() const { return m_paths.state_dir / "save_before_archipelago"; }
    fs::path SaveSwap::marker_file() const { return m_paths.state_dir / "swap_active.txt"; }
    fs::path SaveSwap::stored_marker_file() const { return m_paths.state_dir / "swap_profile_stored.txt"; }

    bool SaveSwap::is_active() const
    {
        return fs::exists(marker_file());
    }

    bool SaveSwap::matches(const std::string& pattern, const std::string& name)
    {
        // Iterative glob match with backtracking on the last '*'.
        size_t p = 0, n = 0, star = std::string::npos, mark = 0;
        auto eq = [](char a, char b) { return std::tolower(static_cast<unsigned char>(a)) == std::tolower(static_cast<unsigned char>(b)); };
        while (n < name.size())
        {
            if (p < pattern.size() && (pattern[p] == '?' || eq(pattern[p], name[n])))
            {
                ++p;
                ++n;
            }
            else if (p < pattern.size() && pattern[p] == '*')
            {
                star = p++;
                mark = n;
            }
            else if (star != std::string::npos)
            {
                p = star + 1;
                n = ++mark;
            }
            else
            {
                return false;
            }
        }
        while (p < pattern.size() && pattern[p] == '*')
        {
            ++p;
        }
        return p == pattern.size();
    }

    bool SaveSwap::is_shared(const fs::path& relative) const
    {
        const auto name = relative.filename().string();
        return std::any_of(m_shared_patterns.begin(), m_shared_patterns.end(), [&](const std::string& pattern) { return matches(pattern, name); });
    }

    std::vector<fs::path> SaveSwap::swappable_files(const fs::path& root) const
    {
        std::vector<fs::path> files;
        std::error_code ec;
        if (!fs::exists(root, ec))
        {
            return files;
        }
        for (fs::recursive_directory_iterator it(root, ec), end; !ec && it != end; it.increment(ec))
        {
            if (!it->is_regular_file(ec))
            {
                continue;
            }
            auto relative = fs::relative(it->path(), root, ec);
            if (!ec && !is_shared(relative))
            {
                files.push_back(relative);
            }
        }
        return files;
    }

    bool SaveSwap::copy_swappable(const fs::path& from, const fs::path& to) const
    {
        for (const auto& relative : swappable_files(from))
        {
            std::error_code ec;
            const auto source = from / relative;
            const auto target = to / relative;
            fs::create_directories(target.parent_path(), ec);
            fs::copy_file(source, target, fs::copy_options::overwrite_existing, ec);
            if (ec || fs::file_size(source, ec) != fs::file_size(target, ec))
            {
                log("Save swap: could not copy " + source.string() + " to " + target.string());
                return false;
            }
        }
        return true;
    }

    bool SaveSwap::remove_swappable(const fs::path& root) const
    {
        for (const auto& relative : swappable_files(root))
        {
            std::error_code ec;
            fs::remove(root / relative, ec);
            if (ec)
            {
                log("Save swap: could not remove " + (root / relative).string());
                return false;
            }
        }
        return true;
    }

    bool SaveSwap::activate()
    {
        std::error_code ec;
        fs::create_directories(m_paths.state_dir, ec);
        fs::create_directories(m_paths.profile_store, ec);
        fs::create_directories(m_paths.save_games, ec);

        if (!fs::exists(pristine_dir()))
        {
            // A one-time, never-touched copy of the player's saves from before the mod's first run.
            auto temp = pristine_dir();
            temp += ".partial";
            fs::remove_all(temp, ec);
            fs::copy(m_paths.save_games, temp, fs::copy_options::recursive, ec);
            if (ec)
            {
                log("Save swap: could not make the one-time backup (" + ec.message() + "); keeping the normal save in place");
                return false;
            }
            fs::rename(temp, pristine_dir(), ec);
        }

        if (is_active())
        {
            // The previous session ended without restoring (crash or forced exit). SaveGames holds this
            // profile's progress and the normal save is still in the backup folder.
            log("Save swap: previous session did not exit cleanly; keeping its Archipelago progress");
            // Unless an interrupted restore already stored it (SaveGames may then hold part of the normal save).
            if (!fs::exists(stored_marker_file()) && !copy_swappable(m_paths.save_games, m_paths.profile_store))
            {
                return false;
            }
            fs::remove(stored_marker_file(), ec);
        }
        else
        {
            // Move the normal save aside: copy, verify, then remove.
            fs::remove_all(backup_dir(), ec);
            fs::create_directories(backup_dir(), ec);
            if (!copy_swappable(m_paths.save_games, backup_dir()))
            {
                return false;
            }
            std::ofstream(marker_file()) << "The files in SaveGames belong to an Archipelago profile.\n"
                                            "The normal save is in normal_save_backup.\n";
        }

        if (!remove_swappable(m_paths.save_games) || !copy_swappable(m_paths.profile_store, m_paths.save_games))
        {
            return false;
        }
        log("Save swap: using the Archipelago profile's save files");
        return true;
    }

    bool SaveSwap::deactivate()
    {
        if (!is_active())
        {
            return true;
        }
        std::error_code ec;
        // Two steps, each safe to repeat: store the profile's files, then put the normal ones back. A
        // second marker records that the first step is done, so retrying after a failed second step
        // never stores a half-restored SaveGames as the profile's progress.
        if (!fs::exists(stored_marker_file()))
        {
            fs::create_directories(m_paths.profile_store, ec);
            if (!remove_swappable(m_paths.profile_store) || !copy_swappable(m_paths.save_games, m_paths.profile_store))
            {
                return false;
            }
            std::ofstream(stored_marker_file()) << "The Archipelago profile's save files are stored; SaveGames is being restored.\n";
        }
        if (!remove_swappable(m_paths.save_games) || !copy_swappable(backup_dir(), m_paths.save_games))
        {
            return false;
        }
        fs::remove(marker_file(), ec);
        fs::remove(stored_marker_file(), ec);
        log("Save swap: normal save restored");
        return true;
    }

    fs::path default_save_games_dir()
    {
#ifdef _WIN32
        if (const char* local = std::getenv("LOCALAPPDATA"))
        {
            return fs::path(local) / "RoboQuest" / "Saved" / "SaveGames";
        }
#endif
        return {};
    }
} // namespace rqap

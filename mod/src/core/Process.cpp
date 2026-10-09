#include "Process.hpp"

#ifdef _WIN32
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <Windows.h>
#else
#include <cerrno>
#include <chrono>
#include <csignal>
#include <spawn.h>
#include <thread>
#include <unistd.h>
extern char** environ;
#endif

namespace rqap
{
#ifdef _WIN32
    namespace
    {
        // Quotes one argument the way CommandLineToArgvW reads it back.
        void append_quoted(std::wstring& line, const std::wstring& arg)
        {
            line += L'"';
            size_t backslashes = 0;
            for (wchar_t c : arg)
            {
                if (c == L'\\')
                {
                    ++backslashes;
                    continue;
                }
                line.append(c == L'"' ? backslashes * 2 + 1 : backslashes, L'\\');
                backslashes = 0;
                line += c;
            }
            line.append(backslashes * 2, L'\\');
            line += L'"';
        }
    } // namespace

    unsigned long current_process_id()
    {
        return GetCurrentProcessId();
    }

    void wait_for_process_exit(unsigned long pid)
    {
        HANDLE process = OpenProcess(SYNCHRONIZE, FALSE, pid);
        if (!process)
        {
            return;
        }
        WaitForSingleObject(process, INFINITE);
        CloseHandle(process);
    }

    bool spawn_process(const std::filesystem::path& exe, const std::vector<std::wstring>& args)
    {
        std::wstring line;
        append_quoted(line, exe.wstring());
        for (const auto& arg : args)
        {
            line += L' ';
            append_quoted(line, arg);
        }
        STARTUPINFOW startup{};
        startup.cb = sizeof(startup);
        PROCESS_INFORMATION info{};
        if (!CreateProcessW(exe.c_str(), line.data(), nullptr, nullptr, FALSE, CREATE_NO_WINDOW, nullptr,
                            exe.parent_path().c_str(), &startup, &info))
        {
            return false;
        }
        CloseHandle(info.hThread);
        CloseHandle(info.hProcess);
        return true;
    }
#else
    unsigned long current_process_id()
    {
        return static_cast<unsigned long>(getpid());
    }

    void wait_for_process_exit(unsigned long pid)
    {
        while (kill(static_cast<pid_t>(pid), 0) == 0 || errno == EPERM)
        {
            std::this_thread::sleep_for(std::chrono::milliseconds(200));
        }
    }

    bool spawn_process(const std::filesystem::path& exe, const std::vector<std::string>& args)
    {
        std::vector<std::string> storage{exe.string()};
        storage.insert(storage.end(), args.begin(), args.end());
        std::vector<char*> argv;
        for (auto& arg : storage)
        {
            argv.push_back(arg.data());
        }
        argv.push_back(nullptr);
        pid_t pid = 0;
        return posix_spawn(&pid, storage[0].c_str(), nullptr, nullptr, argv.data(), environ) == 0;
    }
#endif
} // namespace rqap

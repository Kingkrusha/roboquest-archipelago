#pragma once

#include <atomic>
#include <filesystem>
#include <fstream>
#include <string>

// A fresh directory under the system temp folder, removed again at the end of the test.
struct TempDir
{
    std::filesystem::path path;

    TempDir()
    {
        static std::atomic<int> counter{0};
        path = std::filesystem::temp_directory_path() / ("rqap_test_" + std::to_string(std::time(nullptr)) + "_" + std::to_string(counter++));
        std::filesystem::remove_all(path);
        std::filesystem::create_directories(path);
    }
    ~TempDir()
    {
        std::error_code ec;
        std::filesystem::remove_all(path, ec);
    }
};

inline void write_file(const std::filesystem::path& file, const std::string& text)
{
    std::filesystem::create_directories(file.parent_path());
    std::ofstream(file, std::ios::binary) << text;
}

inline std::string read_file(const std::filesystem::path& file)
{
    std::ifstream in(file, std::ios::binary);
    return std::string(std::istreambuf_iterator<char>(in), std::istreambuf_iterator<char>());
}

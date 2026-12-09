#pragma once

#include <filesystem>
#include <string>

#include <json/json.h>

namespace rqap
{
    bool parse_json(const std::string& text, Json::Value& out);
    std::string to_json(const Json::Value& value, bool pretty = false);

    bool read_json_file(const std::filesystem::path& file, Json::Value& out);
    // Writes to a temporary file first and renames it over the target, so a crash mid-write never
    // leaves a half-written file behind.
    bool write_json_file(const std::filesystem::path& file, const Json::Value& value);
} // namespace rqap

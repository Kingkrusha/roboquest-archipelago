#include "Json.hpp"

#include "Log.hpp"

#include <fstream>
#include <memory>
#include <sstream>

namespace rqap
{
    bool parse_json(const std::string& text, Json::Value& out)
    {
        Json::CharReaderBuilder builder;
        std::unique_ptr<Json::CharReader> reader(builder.newCharReader());
        std::string errors;
        return reader->parse(text.data(), text.data() + text.size(), &out, &errors);
    }

    std::string to_json(const Json::Value& value, bool pretty)
    {
        Json::StreamWriterBuilder builder;
        builder["indentation"] = pretty ? "  " : "";
        return Json::writeString(builder, value);
    }

    bool read_json_file(const std::filesystem::path& file, Json::Value& out)
    {
        std::ifstream in(file, std::ios::binary);
        if (!in)
        {
            return false;
        }
        std::stringstream buffer;
        buffer << in.rdbuf();
        if (!parse_json(buffer.str(), out))
        {
            log("Could not parse " + file.string());
            return false;
        }
        return true;
    }

    bool write_json_file(const std::filesystem::path& file, const Json::Value& value)
    {
        std::error_code ec;
        if (file.has_parent_path())
        {
            std::filesystem::create_directories(file.parent_path(), ec);
        }
        auto temp = file;
        temp += ".tmp";
        {
            std::ofstream out(temp, std::ios::binary | std::ios::trunc);
            if (!out)
            {
                log("Could not write " + temp.string());
                return false;
            }
            out << to_json(value, true) << '\n';
            if (!out.good())
            {
                log("Could not write " + temp.string());
                return false;
            }
        }
        std::filesystem::rename(temp, file, ec);
        if (ec)
        {
            log("Could not replace " + file.string() + ": " + ec.message());
            return false;
        }
        return true;
    }
} // namespace rqap

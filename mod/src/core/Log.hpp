#pragma once

#include <functional>
#include <string>

namespace rqap
{
    // Where log lines go. The UE4SS mod points this at the UE4SS console and the mod's own log file;
    // tests and the harness leave the default (stderr).
    using LogSink = std::function<void(const std::string&)>;

    void set_log_sink(LogSink sink);
    void log(const std::string& line);
} // namespace rqap

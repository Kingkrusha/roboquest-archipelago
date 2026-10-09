#include "Log.hpp"

#include <cstdio>
#include <mutex>

namespace rqap
{
    namespace
    {
        std::mutex g_log_mutex;
        LogSink g_log_sink;
    } // namespace

    void set_log_sink(LogSink sink)
    {
        std::lock_guard lock(g_log_mutex);
        g_log_sink = std::move(sink);
    }

    void log(const std::string& line)
    {
        std::lock_guard lock(g_log_mutex);
        if (g_log_sink)
        {
            g_log_sink(line);
        }
        else
        {
            std::fprintf(stderr, "[RoboquestAP] %s\n", line.c_str());
        }
    }
} // namespace rqap

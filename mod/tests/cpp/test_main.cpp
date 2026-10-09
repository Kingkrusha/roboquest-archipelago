#include "test.hpp"

#include "core/Log.hpp"

int main()
{
    rqap::set_log_sink([](const std::string&) {});
    int failed_tests = 0;
    for (const auto& test : rqap_test::registry())
    {
        const int before = rqap_test::failures();
        test.body();
        const bool ok = rqap_test::failures() == before;
        failed_tests += ok ? 0 : 1;
        std::printf("%s %s\n", ok ? "PASS" : "FAIL", test.name);
    }
    std::printf("%zu tests, %d failed\n", rqap_test::registry().size(), failed_tests);
    return failed_tests == 0 ? 0 : 1;
}

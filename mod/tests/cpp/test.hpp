#pragma once

// A tiny test framework: no dependencies, enough for a handful of tests.

#include <cstdio>
#include <functional>
#include <string>
#include <vector>

namespace rqap_test
{
    struct TestCase
    {
        const char* name;
        std::function<void()> body;
    };

    inline std::vector<TestCase>& registry()
    {
        static std::vector<TestCase> tests;
        return tests;
    }

    inline int& failures()
    {
        static int count = 0;
        return count;
    }

    struct Registrar
    {
        Registrar(const char* name, std::function<void()> body) { registry().push_back({name, std::move(body)}); }
    };
} // namespace rqap_test

#define RQAP_CONCAT2(a, b) a##b
#define RQAP_CONCAT(a, b) RQAP_CONCAT2(a, b)
#define TEST(name)                                                                                                     \
    static void name();                                                                                                \
    static rqap_test::Registrar RQAP_CONCAT(registrar_, name)(#name, name);                                           \
    static void name()

#define CHECK(condition)                                                                                               \
    do                                                                                                                 \
    {                                                                                                                  \
        if (!(condition))                                                                                              \
        {                                                                                                              \
            std::fprintf(stderr, "  %s:%d: CHECK(%s) failed\n", __FILE__, __LINE__, #condition);                     \
            ++rqap_test::failures();                                                                                   \
        }                                                                                                              \
    } while (0)

cmake_minimum_required(VERSION 3.28)

# RoboquestAP builds in two layers:
#  - rqap_core: the Archipelago connection (APCpp), AP profile, separate save and the Lua bridge.
#    Plain C++, builds anywhere, covered by the tests and the integration harness.
#  - the UE4SS mod DLL (main.dll): a thin UE4SS C++ mod around rqap_core. Needs a RE-UE4SS checkout
#    with its Unreal submodule, passed as -DRQAP_UE4SS_DIR=<path>. See README.md.

set(RQAP_UE4SS_DIR "" CACHE PATH "RE-UE4SS source checkout. When set, the UE4SS mod DLL is built too.")
option(RQAP_BUILD_TESTS "Build the unit tests and the integration harness" ON)

project(RoboquestAP LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 23)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

include(cmake/Dependencies.cmake)

find_package(Lua 5.4 QUIET)

add_library(rqap_core STATIC
    src/core/ApClient.cpp
    src/core/Config.cpp
    src/core/Json.cpp
    src/core/Log.cpp
    src/core/Process.cpp
    src/core/Profile.cpp
    src/core/Runtime.cpp
    src/core/SaveGuard.cpp
    src/core/SaveSwap.cpp
)
target_include_directories(rqap_core PUBLIC src)
target_link_libraries(rqap_core PUBLIC apcpp_static)
if(MSVC)
    target_compile_options(rqap_core PRIVATE /W4 /utf-8 /permissive-)
else()
    target_compile_options(rqap_core PRIVATE -Wall -Wextra)
endif()

# Restores the normal save after the game closes; ships next to main.dll.
add_executable(RoboquestAP-SaveGuard src/guard/main.cpp)
target_link_libraries(RoboquestAP-SaveGuard PRIVATE rqap_core)
if(MSVC)
    # No console window: it is a Windows-subsystem program with a wmain entry point.
    target_link_options(RoboquestAP-SaveGuard PRIVATE /SUBSYSTEM:WINDOWS /ENTRY:wmainCRTStartup)
endif()

if(RQAP_UE4SS_DIR)
    # Like any UE4SS C++ mod workspace: RE-UE4SS is added from the top-level project and brings its own
    # build configurations (configure with -DCMAKE_BUILD_TYPE=Game__Shipping__Win64).
    add_subdirectory(${RQAP_UE4SS_DIR} RE-UE4SS)

    add_library(RoboquestAP SHARED
        src/ue4ss/dllmain.cpp
        src/core/LuaBridge.cpp
    )
    target_link_libraries(RoboquestAP PRIVATE rqap_core UE4SS)
    # UE4SS loads Mods/<name>/dlls/main.dll.
    set_target_properties(RoboquestAP PROPERTIES OUTPUT_NAME main)
    if(MSVC)
        target_compile_options(RoboquestAP PRIVATE /utf-8)
    endif()
endif()

if(RQAP_BUILD_TESTS)
    enable_testing()

    add_executable(rqap_tests
        tests/cpp/test_main.cpp
        tests/cpp/test_profile.cpp
        tests/cpp/test_save_swap.cpp
        tests/cpp/test_save_guard.cpp
        tests/cpp/test_runtime.cpp
    )
    target_link_libraries(rqap_tests PRIVATE rqap_core)
    add_dependencies(rqap_tests RoboquestAP-SaveGuard)
    target_compile_definitions(rqap_tests PRIVATE RQAP_SAVE_GUARD_EXE="$<TARGET_FILE:RoboquestAP-SaveGuard>")
    add_test(NAME rqap_tests COMMAND rqap_tests)

    # Connects to a real Archipelago server; driven by tests/integration/run.py.
    add_executable(rqap_harness tests/cpp/harness.cpp)
    target_link_libraries(rqap_harness PRIVATE rqap_core)

    if(LUA_FOUND)
        # Runs the mod's Lua scripts against the real native bridge with a fake game.
        add_executable(rqap_lua_host tests/cpp/lua_host.cpp src/core/LuaBridge.cpp)
        target_include_directories(rqap_lua_host PRIVATE ${LUA_INCLUDE_DIR})
        target_link_libraries(rqap_lua_host PRIVATE rqap_core ${LUA_LIBRARIES})
    endif()
endif()

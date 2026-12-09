include(FetchContent)

# APCpp: the C++ Archipelago client library (WebSocket, data package, DeathLink, reconnects).
# Pinned to a known commit, with a small patch that makes it safe to call from the game thread
# while its socket thread is running (see apcpp-thread-safety.patch).
set(RQAP_APCPP_COMMIT d074f0ffcd6a8e8d78d36dd74f14f7a804f65ed4)

set(BUNDLED_JSONCPP ON CACHE BOOL "" FORCE)
set(JSONCPP_WITH_TESTS OFF CACHE BOOL "" FORCE)
set(JSONCPP_WITH_POST_BUILD_UNITTEST OFF CACHE BOOL "" FORCE)
set(JSONCPP_WITH_PKGCONFIG_SUPPORT OFF CACHE BOOL "" FORCE)
set(JSONCPP_WITH_CMAKE_PACKAGE OFF CACHE BOOL "" FORCE)
set(BUILD_OBJECT_LIBS OFF CACHE BOOL "" FORCE)

FetchContent_Declare(apcpp
    GIT_REPOSITORY https://github.com/N00byKing/APCpp.git
    GIT_TAG ${RQAP_APCPP_COMMIT}
    GIT_SUBMODULES_RECURSE ON
    PATCH_COMMAND ${CMAKE_COMMAND} -DPATCH_FILE=${CMAKE_CURRENT_LIST_DIR}/apcpp-thread-safety.patch
                  -P ${CMAKE_CURRENT_LIST_DIR}/ApplyPatch.cmake
    UPDATE_DISCONNECTED ON
    EXCLUDE_FROM_ALL
)
FetchContent_MakeAvailable(apcpp)

# APCpp only offers a shared library. The mod links it statically instead, so the UE4SS mod is a
# single DLL with nothing else to place next to it.
add_library(apcpp_static STATIC
    ${apcpp_SOURCE_DIR}/Archipelago.cpp
    ${apcpp_SOURCE_DIR}/Archipelago_DataStorageSim.cpp
    ${apcpp_SOURCE_DIR}/Archipelago_Gifting.cpp
)
target_compile_features(apcpp_static PUBLIC cxx_std_17)
target_include_directories(apcpp_static
    PUBLIC ${apcpp_SOURCE_DIR} ${apcpp_SOURCE_DIR}/jsoncpp/include
    PRIVATE ${apcpp_SOURCE_DIR}/IXWebSocket)
target_link_libraries(apcpp_static PUBLIC ixwebsocket jsoncpp_static)
set_target_properties(apcpp_static PROPERTIES POSITION_INDEPENDENT_CODE ON)
if(WIN32)
    target_link_libraries(apcpp_static PUBLIC ws2_32 crypt32)
endif()
if(MSVC)
    # APCpp and its dependencies are third-party code; keep their warnings out of our build log.
    target_compile_options(apcpp_static PRIVATE /W0 /utf-8)
endif()

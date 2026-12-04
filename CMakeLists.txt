cmake_minimum_required(VERSION 3.20)
project(DragonBallZBuusFuryRecomp VERSION 0.0.12 LANGUAGES C CXX)
set(GBARECOMP_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/gbarecomp" CACHE PATH "Shared engine")
include("${GBARECOMP_ROOT}/cmake/GbaGame.cmake")
gbarecomp_add_game(DragonBallZBuusFuryRecomp
    CONFIG game.toml DEBUG_PORT 19889 WINDOW_TITLE "DragonBallZBuusFuryRecomp"
    BOXART recomp/launcher/boxart.tga
    SOURCES src/main.cpp
        src/buus_fury_extended_view.cpp
        src/mods/buus_fury_adaptive_view_plugin.cpp)

include(CTest)
if(BUILD_TESTING)
    add_executable(buus_fury_view_cache_test tests/view_cache_test.cpp
        "${GBARECOMP_ROOT}/tools/bios_smoke/dispatch_stub.cpp")
    target_include_directories(buus_fury_view_cache_test PRIVATE src
        "${GBARECOMP_ROOT}/src/runtime" "${GBARECOMP_ROOT}/src/gba"
        "${GBARECOMP_ROOT}/src/armv4t" "${GBARECOMP_ROOT}/src/debug")
    target_link_gbarecomp_runtime_stack(buus_fury_view_cache_test)
    target_link_libraries(buus_fury_view_cache_test PRIVATE DragonBallZBuusFuryRecomp_launcher)
    add_test(NAME buus_fury_view_cache COMMAND buus_fury_view_cache_test)
endif()

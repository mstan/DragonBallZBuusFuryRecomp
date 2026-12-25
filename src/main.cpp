#include "game_entry.h"
#include "buus_fury_extended_view.h"

namespace {
void configure_game(gbarecomp::RunOptions& opts, bool mobile) {
    (void)mobile;
#if defined(GBARECOMP_GAME_VERSION)
    opts.launcher_game_version = GBARECOMP_GAME_VERSION;
#endif
    opts.bios_free_supported = true;
    opts.builtin_game_name = "Dragon Ball Z: Buu's Fury";
    opts.builtin_rom_sha1 = "f1c4b07554d2a3b1ad2f325307051e775ce68087";
    opts.builtin_rom_crc32 = 0x01C1707Fu;
    opts.mod_game_id = "dragon-ball-z-buus-fury-us";
    opts.mod_owns_adaptive_view = true;
    opts.max_view_width = 480;
    opts.max_resize_view_width = 480;
    opts.resize_driven_view = true;
    opts.extended_view_init = &buus_fury::install_extended_view;
    opts.launcher_expose_widescreen = false;
    opts.launcher_expose_adaptive_view = false;
    opts.launcher_region = "USA";
    opts.launcher_game_config = "game.toml";
}
}  // namespace

namespace gbarecomp {
GameEntry game_entry() {
    return {configure_game, nullptr};
}
}  // namespace gbarecomp

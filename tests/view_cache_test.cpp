#define BUUS_FURY_VIEW_TEST 1
#include "../src/buus_fury_extended_view.cpp"
#include <memory>
#include <vector>

static void check(bool yes, const char* message) {
    if (!yes) { std::fprintf(stderr, "FAIL: %s\n", message); std::exit(1); }
}
int main() {
    auto bus = std::make_unique<gba::GbaBus>();
    gba::GbaPpu ppu;
    std::vector<std::uint8_t> rom(0x10000);
    bus->set_rom(rom.data(), rom.size());
    gbarecomp::set_active_bus(bus.get());
    gbarecomp::set_active_ppu(&ppu);
    auto put = [&](unsigned offset, unsigned value) {
        auto* p = bus->ewram_ptr() + offset;
        for (int i = 0; i < 4; ++i) p[i] = value >> (8 * i);
    };
    auto layer = [&](unsigned offset, unsigned index) {
        put(offset, buus_fury::kFieldLayerVtable); put(offset + 4, index);
        put(offset + 8, 0x08000000); put(offset + 0x3c, 1024); put(offset + 0x40, 1024);
    };
    buus_fury::install_extended_view(24, 24);
    buus_fury::g_field_scans = 0;
    for (int i = 0; i < 1000; ++i) buus_fury::resolve_field_objects(bus.get());
    check(buus_fury::g_field_scans == 1, "missing layers require one scan per frame");
    layer(0x100, 0);
    ppu.tick(gba::GbaPpu::kCyclesPerFrame);
    buus_fury::resolve_field_objects(bus.get());
    check(buus_fury::g_field_objects[0] == 0x02000100 && buus_fury::g_field_scans == 2,
          "newly allocated layer discovered on next frame despite other missing layers");
    for (int i = 0; i < 1000; ++i) buus_fury::resolve_field_objects(bus.get());
    check(buus_fury::g_field_scans == 2, "partial layer set does not rescan per pixel");
    // A current-build restore can keep the exact same frame number while
    // replacing the object arena. The runtime increments this host epoch.
    put(0x100, 0); layer(0x300, 1); ++g_runtime_state_epoch;
    buus_fury::resolve_field_objects(bus.get());
    check(buus_fury::g_field_objects[0] == 0 && buus_fury::g_field_objects[1] == 0x02000300 &&
          buus_fury::g_field_scans == 3, "same-frame restore invalidates cached presence and absence");
    buus_fury::install_extended_view(24, 24);
    buus_fury::resolve_field_objects(bus.get());
    check(buus_fury::g_field_scans == 4, "reset/install invalidates discovery cache");
    // A narrow/decorative layer can end before the camera's native viewport.
    // Framing must not hide a native-centered actor or cancel real scrolling.
    g_ws_active = 1; g_ws_extra_left = 24; g_ws_extra_right = 24;
    buus_fury::g_content_x_bounds[0x08000000] = {0,800};
    put(0x300 + 0x24,3);
    bus->io().write16(0x000,0x1f40);
    for (unsigned bg=0;bg<4;++bg) bus->io().write16(0x008+bg*2,(28+bg)<<8);
    bus->io().write16(0x014,120);
    const int first_shift=buus_fury::calculate_view_shift(bus.get());
    buus_fury::g_render_view_shift=first_shift;
    int actor_x=0, hud_x=0;
    check(buus_fury::buus_fury_obj_x_provider(3,80,120,0,&actor_x)==1 &&
          actor_x+24>=0 && actor_x+24+16<=288,
          "a native-centered actor remains within the widened viewport");
    check(buus_fury::buus_fury_obj_x_provider(10,0x6008,0x8008,0x0766,&hud_x)==1 && hud_x+24==8,
          "boundary framing preserves the native HUD anchor");
    auto sprite = [&](unsigned slot, unsigned a0, unsigned a1, unsigned a2) {
        auto* p = bus->oam_ptr() + slot * 8;
        for (unsigned attr : {a0, a1, a2}) {
            *p++ = attr & 0xFFu;
            *p++ = attr >> 8;
        }
    };
    for (unsigned base : {0x0756u, 0x0772u}) {
        sprite(12,0x6008,0x8008,base);
        sprite(6,0x2008,0x4028,base+16);
        sprite(9,0x6008,0x8038,base+24);
        int left=0, middle=0, right=0;
        check(buus_fury::buus_fury_obj_x_provider(12,0x6008,0x8008,base,&left)==1 &&
              buus_fury::buus_fury_obj_x_provider(6,0x2008,0x4028,base+16,&middle)==1 &&
              buus_fury::buus_fury_obj_x_provider(9,0x6008,0x8038,base+24,&right)==1 &&
              left+24==8 && middle-left==32 && right-middle==16,
              "all health strip pieces anchor across native tile allocations and slots");
        int badge=0;
        check(buus_fury::buus_fury_obj_x_provider(13,0x2008,0x405c,base-8,&badge)==1 &&
              badge-left==84, "the STAT badge keeps its place beside the health strip");
    }
    sprite(9,0x6008,0x8038,0x078c);
    int unmatched=0;
    check(buus_fury::buus_fury_obj_x_provider(12,0x6008,0x8008,0x0772,&unmatched)==1 &&
          unmatched==8-first_shift,
          "objects without a matching strip move with the field");
    check(buus_fury::buus_fury_obj_x_provider(13,0x2008,0x405c,0x076a,&unmatched)==1 &&
         unmatched==92-first_shift, "a lone piece at the badge position is part of the field");
    int panel_left=0, panel_middle=0, panel_right=0;
    check(buus_fury::buus_fury_obj_x_provider(0,0x2108,0xc028,0x0380,&panel_left)==1 &&
          buus_fury::buus_fury_obj_x_provider(1,0x2108,0xc068,0x0300,&panel_middle)==1 &&
          buus_fury::buus_fury_obj_x_provider(2,0xa108,0xc0a8,0x02c0,&panel_right)==1 &&
          panel_left==40-first_shift && panel_middle-panel_left==64 && panel_right-panel_middle==64,
          "all three native dialogue pieces receive the same field offset");
    bus->io().write16(0x014,200);
    const int second_shift=buus_fury::calculate_view_shift(bus.get());
    check(first_shift>=-24 && first_shift<=24 && second_shift>=-24 && second_shift<=24,
          "framing stays within the added margins");
    check((968+second_shift)-(888+first_shift)==80,
          "a far-scrolled decorative layer cannot pin the rendered camera");
    g_ws_extra_left = 16; g_ws_extra_right = 32;
    buus_fury::g_content_x_bounds[0x08000000] = {100,800};
    put(0x300 + 0x24,0); bus->io().write16(0x014,8);
    check(buus_fury::calculate_view_shift(bus.get())==16,
          "left framing uses only the available left margin");
    g_ws_extra_left = 0; g_ws_extra_right = 0;
    check(buus_fury::calculate_view_shift(bus.get())==0,
          "native width never changes the game's camera origin");
    // West City, camera (480,340): the player stands at (592,412) while a
    // citizen at (96,400) is checked for visibility and rejected. The citizen
    // is nearer to the player's pieces read 512 pixels too far left.
    for (unsigned margin : {22u, 120u}) {
        buus_fury::install_extended_view(margin, margin);
        g_ws_extra_left = margin; g_ws_extra_right = margin;
        auto iwram = [&](std::uint32_t address, int value) {
            auto* p = bus->iwram_ptr() + (address - 0x03000000u);
            for (int i = 0; i < 4; ++i) p[i] = static_cast<unsigned>(value) >> (8 * i);
        };
        iwram(buus_fury::kCameraX, 480); iwram(buus_fury::kCameraY, 340);
        auto actor = [&](unsigned offset, int ax, int ay) {
            put(offset, 0x0804c92c);
            put(offset + 0x1A0u, ax * 256);
            put(offset + 0x1A4u, ay * 256);
            buus_fury::remember_actor(bus.get(), 0x02000000u + offset, {0x1A0u, 8});
        };
        actor(0x2000, 592, 412); actor(0x3000, 96, 400);
        int body = 0, edge = 0, leaving = 0;
        check(buus_fury::buus_fury_obj_x_provider(20,0x0030,0x8000|120,0x0100,&body)==1 && body==120,
              "a rejected actor 512 pixels away cannot hide the player");
        check(buus_fury::buus_fury_obj_x_provider(21,0x0030,0x8000|(512-10),0x0100,&leaving)==1 &&
              leaving==-10, "a piece leaving through the left edge stays there");
        actor(0x4000, 480 + 240 + static_cast<int>(margin), 400);
        check(buus_fury::buus_fury_obj_x_provider(22,0x0030,0xC000|(240+margin-8),0x0100,&edge)==1 &&
              edge==static_cast<int>(240+margin)-8, "a piece in the right margin stays there");
        // Every kind of object, and every piece-by-piece sprite writer, is
        // drawn across the whole widened view; behavior tests stay native.
        const int shift = buus_fury::calculate_view_shift(bus.get());
        const int grow_left = static_cast<int>(margin) - shift + buus_fury::kActorCullPadding;
        const int grow_right = static_cast<int>(margin) + shift + buus_fury::kActorCullPadding;
        const auto widened = [&](std::uint32_t pc, std::uint32_t address, int value, int expected) {
            std::uint32_t out = 0;
            return buus_fury::buus_fury_bus_read_override(pc, address, 4u,
                static_cast<std::uint32_t>(value), &out) == 1 && static_cast<int>(out) == expected;
        };
        bool objects = true, pieces = true;
        for (const auto& test : buus_fury::kCameraTests)
            objects = objects &&
                widened(test.left_pc, buus_fury::kCameraLeft, 480, 480 - grow_left) &&
                widened(test.right_pc, buus_fury::kCameraRight, 720, 720 + grow_right);
        for (const auto& test : buus_fury::kScreenTests)
            pieces = pieces && widened(test.left_pc, test.rectangle, 0, -grow_left) &&
                widened(test.right_pc, test.rectangle + 8u, 240, 240 + grow_right);
        check(objects, "every object kind uses the widened camera rectangle");
        check(pieces, "every sprite writer uses the widened screen rectangle");
        std::uint32_t untouched = 0;
        check(!buus_fury::buus_fury_bus_read_override(0x080379DAu, buus_fury::kCameraLeft, 4u, 480u, &untouched) &&
              !buus_fury::buus_fury_bus_read_override(0x080092DAu, buus_fury::kCameraLeft, 4u, 480u, &untouched),
              "behavior tests and coordinate reads keep the native camera");
    }
    gbarecomp::set_active_ppu(nullptr); gbarecomp::set_active_bus(nullptr);
    std::puts("Buu view discovery cache: PASS");
}

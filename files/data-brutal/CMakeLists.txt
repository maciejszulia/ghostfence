if (NOT DEFINED OPENMW_RESOURCES_ROOT)
    return()
endif()

# The Brutal Morrowind scripts, translations, post-processing shaders and
# textures. They go into vfs-mw next to OpenMW's own game scripts, and their
# script list is appended to builtin.omwscripts (see files/data-mw), so the
# mod is always loaded. Each feature has its own switch in the mod settings.
set(BRUTAL_DATA_FILES
    l10n/BrutalEmission/en.yaml
    l10n/BrutalAlife/en.yaml
    l10n/BrutalHands/en.yaml
    l10n/BrutalAlifeUI/en.yaml
    l10n/BrutalMovers/en.yaml
    l10n/BrutalMorrowind/en.yaml
    l10n/BrutalMorrowind/ru.yaml
    scripts/brutal_morrowind/actor.lua
    scripts/brutal_morrowind/adrenaline.lua
    scripts/brutal_morrowind/adrenaline_fx.lua
    scripts/brutal_morrowind/adrenaline_time.lua
    scripts/brutal_morrowind/adrenaline_ui.lua
    scripts/brutal_morrowind/alife/actor.lua
    scripts/brutal_morrowind/alife/global.lua
    scripts/brutal_morrowind/alife/guard.lua
    scripts/brutal_morrowind/alife/player.lua
    scripts/brutal_morrowind/alife/sim/data.lua
    scripts/brutal_morrowind/alife/sim/rng.lua
    scripts/brutal_morrowind/alife/sim/sim.lua
    scripts/brutal_morrowind/alife_ui/bindings.lua
    scripts/brutal_morrowind/alife_ui/global.lua
    scripts/brutal_morrowind/alife_ui/player.lua
    scripts/brutal_morrowind/alife_ui/settings_menu.lua
    scripts/brutal_morrowind/alife_ui/viewmodel.lua
    scripts/brutal_morrowind/clinch.lua
    scripts/brutal_morrowind/camera_motion.lua
    scripts/brutal_morrowind/clinch_fx.lua
    scripts/brutal_morrowind/combat_effects.lua
    scripts/brutal_morrowind/config.lua
    scripts/brutal_morrowind/decapitation.lua
    scripts/brutal_morrowind/effects_global.lua
    scripts/brutal_morrowind/emission/global.lua
    scripts/brutal_morrowind/emission/logic.lua
    scripts/brutal_morrowind/emission/player.lua
    scripts/brutal_morrowind/emission/settings_menu.lua
    scripts/brutal_morrowind/feedback_player.lua
    scripts/brutal_morrowind/global.lua
    scripts/brutal_morrowind/hands/bindings.lua
    scripts/brutal_morrowind/hands/player.lua
    scripts/brutal_morrowind/hands/settings_menu.lua
    scripts/brutal_morrowind/hands/state.lua
    scripts/brutal_morrowind/hands/wheel.lua
    scripts/brutal_morrowind/hands/wheel_layout.lua
    scripts/brutal_morrowind/input_bindings.lua
    scripts/brutal_morrowind/kick_global.lua
    scripts/brutal_morrowind/movers/core.lua
    scripts/brutal_morrowind/movers/routes.lua
    scripts/brutal_morrowind/movers/ambient.lua
    scripts/brutal_morrowind/movers/global.lua
    scripts/brutal_morrowind/movers/settings_menu.lua
    scripts/brutal_morrowind/movers/vehicle.lua
    scripts/brutal_morrowind/native_impulse.lua
    scripts/brutal_morrowind/object_grab.lua
    scripts/brutal_morrowind/player.lua
    scripts/brutal_morrowind/ragdoll_global.lua
    scripts/brutal_morrowind/ragdoll_local.lua
    scripts/brutal_morrowind/settings.lua
    scripts/brutal_morrowind/settings_menu.lua
    scripts/brutal_morrowind/settings_player.lua
    scripts/brutal_morrowind/slide.lua
    scripts/brutal_morrowind/slide_speed_fx.lua
    scripts/brutal_morrowind/stamina.lua
    shaders/brutal_adrenaline.omwfx
    shaders/brutal_clinch_blur.omwfx
    shaders/brutal_slide_speed.omwfx
)

foreach (f ${BRUTAL_DATA_FILES})
    copy_resource_file("${CMAKE_CURRENT_SOURCE_DIR}/${f}" "${OPENMW_RESOURCES_ROOT}" "resources/vfs-mw/${f}")
endforeach (f)

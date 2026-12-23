-- GENERATED — DO NOT EDIT — source: motion.tokens
-- K.OX motion tokens (contract C2/C3). Hyprland speeds are deciseconds
-- (100 ms units): looknfeel.lua convention, converted from the
-- millisecond tiers by the kox-scale motion generator only.
return {
    curves = {
        koxOutCubic = { type = "bezier", points = { { 0.05, 0.9 }, { 0.1, 1.0 } } },
        koxOutExpo = { type = "bezier", points = { { 0.16, 1.0 }, { 0.3, 1.0 } } },
    },
    animations = {
        windows = { speed = 2.5, bezier = "koxOutCubic" },
        windowsIn = { speed = 2.5, bezier = "koxOutCubic" },
        windowsOut = { speed = 2.5, bezier = "koxOutCubic" },
        workspaces = { speed = 2.5, bezier = "koxOutCubic" },
        layers = { speed = 2, bezier = "koxOutExpo" },
    },
}

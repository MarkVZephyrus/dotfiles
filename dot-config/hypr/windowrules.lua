---@diagnostic disable: undefined-global
hl.window_rule({
  match = {
    class = "Lxappearance",
  },
  float = true,
})

hl.window_rule({
  match = {
    class = "feh",
  },
  float = true,
})

hl.window_rule({
  match = {
    class = "Blueman-manager",
  },
  float = true,
})

hl.window_rule({
  match = {
    class = "pavucontrol",
  },
  float = true,
})

hl.window_rule({
  match = {
    class = "qimgv",
  },
  float = true,
})

hl.layer_rule({
  name = "fix-rofi",
  match = {
    namespace = "rofi",
  },
  no_anim = true,
})
hl.window_rule({
  name = "float-renderer",
  match = { title = "^(This beautiful Engine of mine.)$" },
  float = true,
})
-- Force Zoom popups, toolbars, and menus to float and maintain focus
hl.window_rule({
  match = {
    class = "^(zoom|Zoom Workplace)$",
    title = "^(menu window|sub menu window|floating toolbar)$",
  },
  float = true,
  stay_focused = true,
  move = "onscreen cursor",
})

hl.window_rule({
  match = {
    class = "zen",
    title = "^(Little Zen)$",
  },
  float = true,
})
hl.window_rule({
  match = {
    class = "zen",
    title = "^Opening .*",
  },
  float = true,
  size = "600 350",
  center = true,
  fullscreen_state = "0 0",
  suppress_event = "maximize",
})

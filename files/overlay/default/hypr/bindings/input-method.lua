-- Same terminal tag test as clipboard.lua.
local function active_window_is_terminal()
  local window = hl.get_active_window()
  if not window then
    return false
  end

  for _, tag in ipairs(window.tags or {}) do
    if tag:gsub("%*$", "") == "terminal" then
      return true
    end
  end

  return false
end

-- Keep the desktop shortcut independent of Fcitx's custom switching keys.
-- Read the live Fcitx group so setup works without a compositor reload.
o.bind("SUPER + I", "Switch input language", "omarchy-input-method cycle")
o.bind("SUPER + SHIFT + I", "Switch input language back", "omarchy-input-method cycle back")

-- CTyunOS deployment: Ctrl+Space is the Fcitx input-method trigger (see
-- config/fcitx5/config + default/input-methods/configure.py). Upstream binds
-- CTRL+SPACE here to `fcitx5-remote --check -c` in terminals, which would run
-- right after the toggle and immediately switch the input method back off in
-- terminal windows. That binding is intentionally omitted; Super+I /
-- Super+Shift+I still cycle input languages.

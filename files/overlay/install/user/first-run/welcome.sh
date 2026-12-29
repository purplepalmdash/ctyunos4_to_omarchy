# CTyunOS deployment: send the welcome hints as TRANSIENT, timed cards.
# Upstream sends them as sticky (-u critical, no timeout) notifications, which
# omarchy-shell persists in ~/.local/state/omarchy/notifications/live.json and
# restores on every shell start. Because first-run used to fail on CTyunOS
# (missing GSettings schemas / user units), each login stacked two new sticky
# cards on top of the restored ones. With first-run fixed, send them once as
# transient cards that expire by themselves and are never restored.
#
# Toasts stack newest-on-top, so the theme invitation goes first to sit below
# the keybindings one.
omarchy-notification-send --transient -t 15000 -u critical -g 󰸌 "$(omarchy-i18n firstRun.themeTitle)" \
  "$(omarchy-i18n firstRun.themeBody)" \
  --exec omarchy-shell shell summon omarchy.image-picker '{"source":"themes"}'

# The catalog entry holds a real newline, not a literal \n: the card renders the
# body as it arrives, and elides past three lines.
omarchy-notification-send --transient -t 15000 -u critical -g  "$(omarchy-i18n firstRun.keybindingsTitle)" \
  "$(omarchy-i18n firstRun.keybindingsBody)" \
  --exec omarchy-menu-keybindings

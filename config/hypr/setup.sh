#!/bin/bash
# Patches Omarchy's Hyprland Lua config: global workspaces, input, keybinds.
#
# Omarchy 4 (Quattro) configures Hyprland in Lua, not .conf. The user files in
# ~/.config/hypr/ are loaded *after* Omarchy's defaults, so a later hl.config()
# call simply overrides the keys it sets. We append a marked block rather than
# uncommenting the shipped template, so package updates can rewrite the template
# freely without breaking us.
set -euo pipefail

HYPRLAND_LUA="$HOME/.config/hypr/hyprland.lua"
INPUT_LUA="$HOME/.config/hypr/input.lua"
BINDINGS_LUA="$HOME/.config/hypr/bindings.lua"

BEGIN_MARKER="-- >>> omarchy-dotfiles (managed) >>>"
END_MARKER="-- <<< omarchy-dotfiles (managed) <<<"

# Drop any previous managed block, then append the current one. Re-running with
# changed values therefore updates them instead of stacking duplicates.
apply_block() {
  local file="$1" block="$2"
  sed -i "/^${BEGIN_MARKER}$/,/^${END_MARKER}$/d" "$file"
  printf '\n%s\n%s\n%s\n' "$BEGIN_MARKER" "$block" "$END_MARKER" >>"$file"
}

# Like apply_block, but inserts the block just above the first line matching
# $anchor (for code that must run before Omarchy's defaults load).
insert_block_before() {
  local file="$1" anchor="$2" block="$3"
  sed -i "/^${BEGIN_MARKER}$/,/^${END_MARKER}$/d" "$file"
  BLOCK="$BEGIN_MARKER"$'\n'"$block"$'\n'"$END_MARKER" ANCHOR="$anchor" \
    awk 'index($0, ENVIRON["ANCHOR"]) == 1 && !done { print ENVIRON["BLOCK"]; print ""; done = 1 } { print }' \
    "$file" >"$file.tmp" && mv "$file.tmp" "$file"
}

# --- hyprland.lua: global workspace numbers (pre-Quattro behavior) ---
# Omarchy gives each monitor its own workspaces 1-10 (blocks 1-10, 11-20, ...).
# This mutes that module's event hooks (so it never renumbers workspaces) and
# makes Super+N / Super+Shift+N / bar clicks use global numbers again. Must load
# before require("default.hypr.omarchy"). Relies on Omarchy internals
# (default.hypr.monitor-workspaces, o.workspaces); recheck after omarchy update.
if [[ -f "$HYPRLAND_LUA" ]]; then
  insert_block_before "$HYPRLAND_LUA" 'require("default.hypr.omarchy")' 'require("default.hypr.helpers")
do
  -- Keep the module for identities() (monitor-settings uses it), hooks muted.
  local on = hl.on
  hl.on = function() end
  local M = require("default.hypr.monitor-workspaces")
  hl.on = on

  local function action(fn, expression)
    o.bind_expressions[fn] = expression
    return fn
  end

  -- monitor_name (passed by the bar) is ignored: numbers are global.
  function M.focus(slot)
    return action(function()
      hl.dispatch(hl.dsp.focus({ workspace = tostring(slot) }))
    end, "o.workspaces.focus(" .. slot .. ")")
  end

  function M.move_window(slot, follow)
    return action(function()
      hl.dispatch(hl.dsp.window.move({ workspace = tostring(slot), follow = follow ~= false }))
    end, "o.workspaces.move_window(" .. slot .. (follow == false and ", false" or "") .. ")")
  end

  function M.move_to_monitor(direction)
    return action(function()
      local target = hl.get_monitor(direction)
      if target then
        hl.dispatch(hl.dsp.workspace.move({ monitor = target.name }))
      end
    end, "o.workspaces.move_to_monitor(" .. string.format("%q", direction) .. ")")
  end
end'
  # The bar reads monitor->block from this file; empty means "block of the
  # shown workspace", i.e. 1-10 everywhere. Nothing rewrites it once hooks are muted.
  state="${XDG_STATE_HOME:-$HOME/.local/state}/omarchy/monitors/workspaces"
  mkdir -p "$(dirname "$state")"
  : >"$state"
  echo "Set global workspace numbers in hyprland.lua"
else
  echo "WARNING: $HYPRLAND_LUA not found"
fi

# --- input.lua: no mouse acceleration (kb_layout is set per-machine, not here) ---
if [[ -f "$INPUT_LUA" ]]; then
  apply_block "$INPUT_LUA" 'hl.config({
  input = {
    accel_profile = "flat",
  },
})'
  echo "Set accel_profile = flat in input.lua"
else
  echo "WARNING: $INPUT_LUA not found"
fi

# --- bindings.lua: layout switch + web apps + Bujo ---
if [[ -f "$BINDINGS_LUA" ]]; then
  apply_block "$BINDINGS_LUA" 'o.bind("SUPER + ALT + PERIOD", "Switch keyboard layout", "hyprctl switchxkblayout all next")
o.bind("SUPER + SHIFT + L", "Linear", { webapp = "https://linear.app" })
hl.unbind("SUPER + SHIFT + E")
o.bind("SUPER + SHIFT + E", "Email", { webapp = "https://mail.google.com" })
hl.unbind("SUPER + SHIFT + C")
o.bind("SUPER + SHIFT + C", "Calendar", { webapp = "https://calendar.google.com" })
hl.unbind("SUPER + SHIFT + G")
o.bind("SUPER + SHIFT + G", "Google Drive", { webapp = "https://drive.google.com" })
o.bind("SUPER + CTRL + J", "Todos", "omarchy-shell shell toggle io.github.jonashan.bujo")
o.bind("SUPER + CTRL + ALT + J", "Capture a todo", "bujo add-interactive")
o.bind("SUPER + CTRL + SHIFT + J", "Jot a note", "bujo note-interactive")
o.bind("SUPER + CTRL + SHIFT + O", "Daily note in Obsidian", "bujo open")
-- Super+Enter: T3 Code -> Ctrl+O (open in Zed); Claude Desktop -> terminal in the
-- session cwd (written by the cwd-export mod, config/claude-mods); else default
hl.unbind("SUPER + RETURN")
o.bind("SUPER + RETURN", "Terminal", function()
  local w = hl.get_active_window()
  if w and w.class == "com.t3tools.T3Code" then
    hl.dispatch(hl.dsp.send_key_state({ mods = "CTRL", key = "O", state = "down" }))
    hl.timer(function()
      hl.dispatch(hl.dsp.send_key_state({ mods = "CTRL", key = "O", state = "up" }))
    end, { timeout = 50, type = "oneshot" })
  elseif w and w.class == "com.anthropic.Claude" then
    hl.exec_cmd([[setsid uwsm-app -- xdg-terminal-exec --dir="$(cat ~/.cache/claude-cwd 2>/dev/null || echo ~)"]])
  else
    hl.exec_cmd("omarchy-launch-terminal")
  end
end)'
  echo "Added keybinds: language switch, Linear, Gmail (Super+Shift+E), Google Calendar (Super+Shift+C), Google Drive (Super+Shift+G), Bujo (Super+Ctrl+J, +Alt todo, +Shift note, +Shift+O the note in Obsidian), Super+Enter (T3 Code / Claude Desktop cwd)"
else
  echo "WARNING: $BINDINGS_LUA not found"
fi

# Hyprland auto-reloads on save, but reload explicitly so we can surface errors.
if command -v hyprctl &>/dev/null && [[ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]]; then
  hyprctl reload >/dev/null
  # A clean config prints only whitespace (older builds print "no errors").
  errors="$(hyprctl configerrors | tr -d '[:space:]')"
  if [[ -z "$errors" || "$errors" == *"noerrors"* ]]; then
    echo "Hyprland reloaded, config OK"
  else
    echo "WARNING: hyprctl configerrors reported:"
    echo "$errors"
  fi
else
  echo "Hyprland not running — changes apply on next login"
fi

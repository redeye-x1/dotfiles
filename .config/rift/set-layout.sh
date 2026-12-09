#!/bin/bash
# Sets the focused window's container to a layout, the way AeroSpace's
# `layout tiles|v_accordion|h_accordion` does. Rift only offers toggles, so
# this reads the container's current kind and applies whichever toggles reach
# the target.
#
# Usage: set-layout.sh tiles | v_accordion | h_accordion
#
# What the toggles do in Rift 0.8 (src/layout_engine/{engine,systems/groups}.rs),
# with default_orientation = "same" in config.toml:
#   toggle-stack        parent or an ancestor stacked: unstack the nearest one
#                       (keeps its orientation); otherwise stack the parent in
#                       its own orientation.
#   toggle-orientation  parent stacked: flip the stack's orientation.
#                       parent tiled but an ancestor stacked: stack the parent
#                       in its own orientation.
#                       nothing stacked: flip the parent's orientation.

set -euo pipefail
# Rift runs this from launchd, whose PATH lacks Homebrew.
PATH="/opt/homebrew/bin:$PATH"

target="${1:?usage: set-layout.sh tiles|v_accordion|h_accordion}"

# "<parent kind> <true|false: a container above the parent is stacked>".
# Empty when no tiled window is selected (floating window, empty workspace).
read -r kind stacked_above < <(rift-cli query layout | jq -r '
  .container_tree as $t
  | first($t | paths(type == "object" and .node_type == "window" and .is_selected)) // empty
  | .[:-2] as $parent
  | [range(0; $parent | length; 2) as $i | $t | getpath($parent[:$i]) | .layout_kind]
  | "\($t | getpath($parent) | .layout_kind) \(any(.[]; endswith("_stack")))"') || true

[[ -z "${kind:-}" ]] && exit 0

stack() { rift-cli execute layout toggle-stack >/dev/null; }
flip() { rift-cli execute layout toggle-orientation >/dev/null; }

case "$target" in
  tiles) want_orientation="" ;;
  v_accordion) want_orientation=vertical ;;
  h_accordion) want_orientation=horizontal ;;
  *) echo "set-layout.sh: unknown target '$target'" >&2; exit 1 ;;
esac

if [[ -z "$want_orientation" ]]; then
  [[ "$kind" == *_stack ]] && stack
  exit 0
fi

case "$kind" in
  "${want_orientation}_stack") ;;
  *_stack) flip ;;
  "$want_orientation")
    if [[ "$stacked_above" == true ]]; then flip; else stack; fi ;;
  *)
    # Tiled in the other orientation.
    if [[ "$stacked_above" == true ]]; then flip; flip; else flip; stack; fi ;;
esac

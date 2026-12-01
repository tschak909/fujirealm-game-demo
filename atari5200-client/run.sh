#!/bin/bash
# Run the FujiRealm 5200 cartridge in MAME's a5200 with the FujiNet cart.
#
#   ./run.sh                 windowed, against FUJINET_TCP (default: none)
#   ./run.sh probe           headless: emu/probe.lua drives and checks it
#
# MAME is the FujiNet a5200 build (MAME=~/Workspace/mame-a5200 by default; it
# must run from its own directory). FUJINET_TCP=host:port points the cart at
# a fujinet-pc BoIP port; the default 127.0.0.1:1 means no FujiNet at all, so a
# stray run never talks to someone else's fujinet-pc. A claimed 32K -cart
# image replaces CONFIG at power-on, so no SD card setup is needed.
#
# Probe settings are PROBE_* (see emu/probe.lua). Live runs must be throttled:
# the game's timers count frames and assume real time. FAST=1 unthrottles a
# server-less probe.
set -eu
HERE="$(cd "$(dirname "$0")" && pwd)"
MAME="${MAME:-$HOME/Workspace/mame-a5200}"
ROMS="${ROMS:-$HOME/Workspace/mame/roms}"
IMG="${IMG:-$HERE/fujirealm.a52}"
SYSTEM="${SYSTEM:-a5200}"
OUT="${OUT:-$HERE/build/run}"
export FUJINET_TCP="${FUJINET_TCP:-127.0.0.1:1}"

[ -x "$MAME/a5200" ] || { echo "run.sh: no a5200 binary in $MAME" >&2; exit 1; }
[ -f "$IMG" ] || { echo "run.sh: no image $IMG (make first)" >&2; exit 1; }
mkdir -p "$OUT/snap" "$OUT/cfg" "$OUT/nvram"
args=("$SYSTEM" -rompath "$ROMS" -cartslot fujinet -cart "$IMG"
      -snapshot_directory "$OUT/snap" -cfg_directory "$OUT/cfg"
      -nvram_directory "$OUT/nvram" -skip_gameinfo -nomouse)

if [ "${1:-}" = probe ]; then
    export PROBE_LAB="${PROBE_LAB:-$HERE/build/fujirealm5200.lab}"
    args+=(-autoboot_script "$HERE/emu/probe.lua" -video none -sound none
           -seconds_to_run "$(( ${PROBE_SECS:-20} + 10 ))")
    [ -n "${FAST:-}" ] && args+=(-nothrottle)
    [ -n "${WAV:-}" ] && args+=(-sound auto -wavwrite "$WAV")
    cd "$MAME"
    if [ -n "${RAW:-}" ]; then
        SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy ./a5200 "${args[@]}" 2>&1 || true
    else
        SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy ./a5200 "${args[@]}" 2>&1 | grep -E "^PROBE|rror" || true
    fi
else
    args+=(-window -nomax)
    cd "$MAME"
    exec ./a5200 "${args[@]}"
fi

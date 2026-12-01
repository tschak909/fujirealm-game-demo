#!/bin/bash
# A private live rig: FujiRealm's servers + fujinet-pc + MAME a5200, all in
# their own network namespace, so nothing reaches the internet (or a server
# someone is playing on) and no port clashes with anything outside.
#
#   ./rig.sh                    run ./run.sh probe against the rig (PROBE_* as usual)
#   ./rig.sh window             the same, windowed, to play it yourself
#   SERVER_ARGS="--test-pvp-bots 4 --test-pvp-bot-mode orbit" ./rig.sh
#   KEEP_SESSIONS=1 ./rig.sh    keep the rig's player identities from last time
#   KILL_AT=20 RESTART_AT=30 ./rig.sh   kill the game server at 20 s (wall
#                               clock from rig start), start it again at 30 s
#
# The servers run from a copy of server/ in build/rig/ (its own sessions.json);
# fujinet-pc from FNPC (default ~/Workspace/fnpc-5200-realm, BoIP 9983 in its
# fnconfig.ini), whose SD card holds the AppKeys the game writes. The image
# must be built for SERVER_HOST=localhost (the default). Logs: build/rig/*.log.
set -eu
HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
FNPC="${FNPC:-$HOME/Workspace/fnpc-5200-realm}"
BOIP="${BOIP:-9983}"
WEB="${WEB:-8083}"
RIG="$HERE/build/rig"
MODE="${1:-probe}"

[ -x "$FNPC/fujinet" ] || { echo "rig.sh: no fujinet-pc in $FNPC" >&2; exit 1; }
mkdir -p "$RIG"
if [ -z "${KEEP_SESSIONS:-}" ] || [ ! -d "$RIG/server" ]; then
    rm -rf "$RIG/server"
    cp -r "$REPO/server" "$RIG/server"
    rm -f "$RIG/server/sessions.json" "$RIG/server/positions.json"
    rm -f "$FNPC"/SD/FujiNet/302202*.key
fi
rm -rf "$RIG/server/__pycache__"

export HERE RIG FNPC BOIP WEB MODE SERVER_ARGS="${SERVER_ARGS:-}" KILL_AT="${KILL_AT:-}" RESTART_AT="${RESTART_AT:-}"
exec unshare -rn bash -c '
set -u
ip link set lo up
pids=()
cleanup() { for p in "${pids[@]}"; do kill "$p" 2>/dev/null; done; pkill -P $$ 2>/dev/null; wait 2>/dev/null; }
trap cleanup EXIT
cd "$RIG"
stamp() { while IFS= read -r line; do printf "%s %s\n" "$(date +%T.%N | cut -c1-12)" "$line"; done; }
start_game_server() {
    python3 -u -m server.hybrid_server --port 9000 --debug $SERVER_ARGS > >(stamp >>"$RIG/hybrid.log") 2>&1 &
    hpid=$!
    pids+=($hpid)
}
: >"$RIG/hybrid.log"
start_game_server
if [ -n "$KILL_AT" ]; then
    # take the game server down mid-game (and maybe back up) on a wall clock
    ( sleep "$KILL_AT"; kill "$hpid"; echo "rig: game server killed" >>"$RIG/hybrid.log"
      if [ -n "$RESTART_AT" ]; then
          sleep "$(( RESTART_AT - KILL_AT ))"
          cd "$RIG"; echo "rig: game server restarted" >>"$RIG/hybrid.log"
          exec python3 -u -m server.hybrid_server --port 9000 --debug $SERVER_ARGS >>"$RIG/hybrid.log" 2>&1
      fi ) &
    pids+=($!)
fi
python3 -u -m server.login_server --port 9010 --debug 2>&1 | stamp >"$RIG/login.log" &
pids+=($!)
cd "$FNPC"
./fujinet -u "http://127.0.0.1:$WEB" -c fnconfig.ini -s SD >"$RIG/fujinet.log" 2>&1 &
pids+=($!)
for i in $(seq 100); do
    n=$(ss -ltn | grep -cE ":(9000|9010|$BOIP) ")
    [ "$n" -ge 3 ] && break
    sleep 0.1
done
[ "$n" -ge 3 ] || { echo "rig.sh: servers did not come up" >&2; exit 1; }
export FUJINET_TCP="127.0.0.1:$BOIP"
if [ "$MODE" = window ]; then "$HERE/run.sh"; else "$HERE/run.sh" probe; fi
'

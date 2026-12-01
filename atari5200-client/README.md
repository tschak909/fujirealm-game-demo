# FujiRealm for the Atari 5200

The Atari 8-bit client, running on the 5200 from a FujiNet 5200 cartridge.
There is no separate game here: `make` assembles `atari8-client/fujirealm.asm`
with `-d:A5200=1`, and this directory supplies what the 800 client got from
its OS and SIO. Same art, same protocol, same server. The 800 build is
unchanged by any of it, byte for byte.

## Build

```sh
make                              # -> fujirealm.a52 (32K, flat)
make SERVER_HOST=fujinet.online   # or set it once in config.mk
```

Needs `mads` and `python3`. The build regenerates
`atari8-client/generated/` with this client's settings (MADS looks for the
shared source's includes next to it), lints the listing (`tools/checkrom.py`),
and packs the image (`tools/mka52.py`). Put `fujirealm.a52` where your FujiNet
can reach it and boot it from CONFIG.

## Controls

| 5200 | Does |
|---|---|
| Stick | Move; with fire, aim |
| Bottom button | Fire (hold a direction), talk or pick up; start on the title |
| Top button, START | Interact, pick up, accept, next page, close; START starts on the title |
| 1 / 2 / 3 / 4 / 5 | Inventory / map / help / PvP on-off / walk speed |
| `*` | Back to the title; decline in a dialogue; on the title, back to CONFIG |
| 0 (title) | Change username |
| `#` (title) | Server host |

Names and hosts are typed on an on-screen keyboard: the stick picks a key,
the bottom button types it, the top button deletes, START finishes, `*`
cancels.

## How the 800 client runs here

The game reads and writes 800 things; on the 5200 each one is a stand-in:

| The game uses | On the 5200 |
|---|---|
| GTIA `$D0xx`, POKEY `$D2xx` | the same registers at `$C0xx` and `$E8xx` |
| `RTCLOK`, colour and display-list shadows | the BIOS's zero-page equivalents; `src/crt0.asm`'s VBI ticks the clock |
| `KEY`, `SKSTAT` bit 2 | RAM bytes: the keypad IRQ and VBI turn keypad keys and the top button into the 800 key codes the game compares |
| `PORTA` (joystick) | a RAM byte the VBI builds from the analog stick |
| `CONSOL` (title keys) | a RAM byte: `#` held is the 800's SELECT |
| `SIOV` (AppKeys, N: login) | `src/siov.asm`: the DCB becomes one cart mailbox transaction |
| `CIOV` (E: prompts) | `src/ciov.asm`: just enough E: for the prompts, with the stick keyboard |
| The Netstream handler | `src/nstrans.asm`: the same entry points over an `N2:TCP` socket, polled by a small state machine |
| The OS ROM font | the 5200 BIOS font at `$F800`, which is the same font |

`fujirealm.asm` marks the few places that differ with `.if A5200`. The OS
and hardware equates, the memory map, and a handful of key-naming strings
have 5200 values. The HUD's mid-screen font switch reads a font prepared in
zero page, because the 5200 BIOS reaches a DLI a few cycles later than the 800
OS. The dialogue modal latches the `*` that declined it.

## Memory

| Range | ROM |
|---|---|
| `$4000-$9xxx` | crt0, the game's code and data packed in order, the 5200 layer |
| `$B000-$B7FF` | left as `$FF`: the cart's mailbox lives here |
| `$B800-$BBFF` | the game font |
| `$BFE0` | the `FUJI` claim and the BIOS header (`$BFE7` = `$02`, `$BFFD` = `$FF`) |

| Range | RAM (16K) |
|---|---|
| `$0080-$00A2` | the game's zero page, as on the 800 |
| `$00E0-$00EF` | the 5200 layer's zero page |
| `$0220-$02A7` | stand-ins, network and keyboard state |
| `$0300`, `$0340` | the DCB and IOCB the game fills |
| `$0400` | display lists, then the game's variables |
| `$0A00` | tile2x2 tables (filled at run time) |
| `$0B00`, `$0C00` | network receive and transmit rings |
| `$1000`, `$1C00` | `WORLD`, `WORLD_PENDING` |
| `$2800`, `$2C00` | the two screens |
| `$3000-$33FF` | scratch: the 800's `$8C00` buffers at the same offsets |
| `$3800-$3FFF` | Player/Missile RAM |

On the 800 the game keeps its variables among its code. Here each of those
blocks is assembled at a RAM address but stored in ROM (`org ram,*`), and
crt0 copies them over at start-up (`src/blocks.asm`), initial values included.

## Rules for the cartridge

- The console can only read the cart. Every byte it sends rides in the
  address of a read (`lda $B500+register`, `lda $B600+value`,
  `lda $B700+byte`). Only `src/mailbox.asm` does that, and never with a store
  or a read-modify-write. `tools/checkrom.py` fails the build otherwise.
- crt0 writes `CONSOL = $04`. Without it a real console's pots never charge
  and the stick reads as held. Emulators don't show this.
- ANTIC must never fetch from `$B000-$B7FF`. crt0 shows a blank display list
  until the game has its own.

## Testing

`./run.sh` runs the image in the FujiNet a5200 MAME build
(`MAME=~/Workspace/mame-a5200`); `./run.sh probe` runs it headless under
`emu/probe.lua`.

`./rig.sh` is a whole private rig in its own network namespace: the game and
login servers (from a copy of `server/` in `build/rig/`), a fujinet-pc
(`FNPC`, BoIP 9983), and MAME. Nothing reaches outside it.

```sh
PROBE_PAD='5=fire;5.2=-fire' PROBE_AT=12 PROBE_SECS=15 ./rig.sh   # start, look at 12 s
PROBE_HUNT=12,60 PROBE_SECS=62 ./rig.sh                            # play by itself
SERVER_ARGS="--test-pvp-bots 4 --test-pvp-bot-mode orbit" ./rig.sh
KILL_AT=20 RESTART_AT=30 ./rig.sh                                  # lose the server
KEEP_SESSIONS=1 ./rig.sh                                           # same player as last time
```

The probe prints the screen as text, peeks RAM by label, saves snapshots, and
fails the run on:

- a CPU write to the cartridge ROM;
- a display-list or font change outside vertical blank;
- a stopped clock or game loop.

Move the rig's player with `tools/manage_test_player.py --store
atari5200-client/build/rig/server/sessions.json`.

MAME runs throttled: the game's timers count frames. Lua taps on the mailbox
pages crash this MAME, so the probe doesn't watch hotspot reads; the lint does.

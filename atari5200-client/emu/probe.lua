-- FujiRealm 5200 headless probe for MAME's a5200 (-autoboot_script).
--
-- Drives the controller on a timetable, prints the displayed screen as text,
-- peeks RAM by label, saves snapshots, and fails the run on:
--   - a CPU write to the cart's ROM, $4000-$AFFF or $B800-$BFFF,
--   - a read of a mailbox hotspot page ($B500-$B7FF) from outside mailbox.asm
--     (PROBE_GUARDS=rom,hot,antic; off by default, see below),
--   - a DLISTL/DLISTH/CHBASE write while ANTIC is drawing (the HUD DLI aside),
--   - RTCLOK stopping, or the game's frame counter stopping while the game
--     display list is up.
--
-- Environment:
--   PROBE_LAB    the MADS label file (build/fujirealm5200.lab)
--   PROBE_SECS   emulated seconds to run, then exit (default 20)
--   PROBE_AT     comma-separated seconds: print the screen, RAM and a snapshot
--   PROBE_PAD    "T=act[+act];T=..." with act one of fire top start pause reset
--                star hash k0..k9 up down left right centre x=HH y=HH;
--                a leading '-' releases (fire, top, keys)
--   PROBE_RAM    comma-separated labels or $hex addresses to print at PROBE_AT
--   PROBE_TAG    prefix for snapshot names
--   PROBE_HUNT   "from,to" seconds: play by itself (see hunt_step)
-- Every line this prints starts with "PROBE".

local cpu = manager.machine.devices[":maincpu"]
local space = cpu.spaces["program"]
local screen = manager.machine.screens[":screen"]

local labels = {}
do
  local path = os.getenv("PROBE_LAB")
  if path then
    for line in io.lines(path) do
      local addr, name = line:match("^%x+%s+(%x+)%s+(%S+)$")
      if addr then labels[name:upper()] = tonumber(addr, 16) end
    end
  end
end
local function lab(name)
  local a = labels[name:upper()]
  if not a then error("probe: no label " .. name) end
  return a
end

local function out(...) print("PROBE " .. string.format(...)) end
local function now() return manager.machine.time:as_double() end
local failures = 0
-- After a hand-over (the cart's swap counter at $B423 moves) another program
-- runs: the guards, labels and watchdogs no longer apply.
local swapped = false
local swaps0 = nil
-- Failures wait for the end of their frame: the frame of a hand-over runs
-- the next program before the swap counter shows it, and those are dropped.
local pending = {}
local function fail(fmt, ...)
  if swapped then return end
  pending[#pending + 1] = string.format(fmt, ...)
end
local function flush_failures()
  for _, msg in ipairs(pending) do
    failures = failures + 1
    if failures <= 20 then out("FAIL %s", msg) end
  end
  pending = {}
end
local function pc() return cpu.state["PC"].value end

-- ---------------------------------------------------------------- guards
local taps = {}
-- "hot" (the hotspot read tap) is opt-in: in throttled runs it races the
-- FujiNet cart device's worker thread and can crash this MAME. checkrom.py
-- covers every absolute hotspot read statically.
local guards = os.getenv("PROBE_GUARDS") or "rom,antic"
local mbx_lo, mbx_hi = labels["A52_MBX_START"], labels["A52_MBX_END"]
-- Not over the mailbox ($B000-$B7FF): the cart device's worker thread paints
-- replies there through the bus, and a Lua tap must only ever run on the
-- emulation thread. checkrom.py covers absolute stores into the mailbox.
local function romwrite(offset, data, mask)
  fail("write $%02X to cart $%04X from PC $%04X", data, offset, pc())
end
if guards:find("rom") then
  taps[#taps + 1] = space:install_write_tap(0x4000, 0xAFFF, "romwrite", romwrite)
  taps[#taps + 1] = space:install_write_tap(0xB800, 0xBFFF, "romwrite2", romwrite)
end
if mbx_lo and guards:find("hot") then
  taps[#taps + 1] = space:install_read_tap(0xB500, 0xB7FF, "hotspot", function(offset, data, mask)
    local p = pc()
    -- the stub's own fetches at $B5F0-$B5F2 are the hand-over
    if not (p >= mbx_lo and p < mbx_hi) and not (p >= 0xB5F0 and p <= 0xB5F3) then
      fail("hotspot $%04X read from PC $%04X", offset, p)
    end
    return data
  end)
end
-- Display list and font switches belong in vertical blank. The tap must not
-- touch the bus (reading VCOUNT from inside a tap crashes this MAME), so the
-- beam position comes from the screen's time to the next vblank: up to ~22
-- lines after vblank starts (to scanline 8) the next one is >= 15 ms away.
-- Only the HUD DLI may write CHBASE mid-frame.
local dli_lo, dli_hi = labels["HUD_FONT_DLI"], labels["APPLY_DISPLAY_NOW"]
local reset_lo, reset_hi = labels["A52_RESET"], labels["A52_COPY_BLOCKS"]
if guards:find("antic") then taps[#taps + 1] = space:install_write_tap(0xD402, 0xD409, "antic", function(offset, data, mask)
  if offset == 0xD402 or offset == 0xD403 or offset == 0xD409 then
    local p = pc()
    if offset == 0xD409 and dli_lo and p >= dli_lo and p < dli_hi then return end
    if reset_lo and p >= reset_lo and p < reset_hi then return end  -- crt0, DMA off
    local ms = screen:time_until_vblank_start():as_double() * 1000
    if ms < 15.0 then
      fail("ANTIC $%04X = $%02X written %.2f ms before vblank (PC $%04X)", offset, data, ms, p)
    end
  end
end) end

-- ---------------------------------------------------------------- input
local KEYS = {
  fire = { ":djoy_b", "P1 Button 1" }, top = { ":djoy_b", "P1 Button 2" },
  hash = { ":keypad.0", "[#]" }, star = { ":keypad.0", "[*]" }, k0 = { ":keypad.0", "[0]" },
  reset = { ":keypad.1", "Reset" }, k9 = { ":keypad.1", "[9]" }, k8 = { ":keypad.1", "[8]" },
  k7 = { ":keypad.1", "[7]" }, pause = { ":keypad.2", "Pause" }, k6 = { ":keypad.2", "[6]" },
  k5 = { ":keypad.2", "[5]" }, k4 = { ":keypad.2", "[4]" }, start = { ":keypad.3", "Start" },
  k3 = { ":keypad.3", "[3]" }, k2 = { ":keypad.3", "[2]" }, k1 = { ":keypad.3", "[1]" },
}
local AXIS = { x = { ":analog_0", "AD Stick X" }, y = { ":analog_1", "AD Stick Y" } }
local ENDS = { left = { "x", 0x00 }, right = { "x", 0xE4 }, up = { "y", 0x00 }, down = { "y", 0xE4 } }

local function field(port, name)
  local p = manager.machine.ioport.ports[port]
  local f = p and p.fields[name]
  if not f then error("probe: no input " .. port .. " / " .. name) end
  return f
end
local function axis(a, v)
  local f = field(AXIS[a][1], AXIS[a][2])
  if v then f:set_value(v) else f:clear_value() end
end
local function act(a)
  local release = a:sub(1, 1) == "-"
  if release then a = a:sub(2) end
  if KEYS[a] then
    field(KEYS[a][1], KEYS[a][2]):set_value(release and 0 or 1)
  elseif ENDS[a] then
    if release then axis(ENDS[a][1], nil) else axis(ENDS[a][1], ENDS[a][2]) end
  elseif a == "centre" then
    axis("x", nil); axis("y", nil)
  else
    local ax, v = a:match("^([xy])=(%x+)$")
    if not ax then error("probe: unknown action " .. a) end
    axis(ax, tonumber(v, 16))
  end
end

local steps = {}
for t, acts in (os.getenv("PROBE_PAD") or ""):gmatch("([%d.]+)=([^;]+)") do
  steps[#steps + 1] = { t = tonumber(t), acts = acts }
end
local shots = {}
for t in (os.getenv("PROBE_AT") or ""):gmatch("[%d.]+") do shots[#shots + 1] = tonumber(t) end
local secs = tonumber(os.getenv("PROBE_SECS") or "20")
local tag = os.getenv("PROBE_TAG") or "probe"

-- ---------------------------------------------------------------- dumps
local function ascii(c)
  c = c & 0x7F
  if c < 64 then return string.char(c + 32) end
  if c >= 96 then return string.char(c) end
  return "."
end
local function dump_screen()
  local dl = space:read_u8(0x05) | space:read_u8(0x06) << 8
  local lms = space:read_u8(dl + 4) | space:read_u8(dl + 5) << 8
  out("screen DL $%04X LMS $%04X", dl, lms)
  for y = 0, 23 do
    local s = {}
    for x = 0, 39 do s[#s + 1] = ascii(space:read_u8(lms + y * 40 + x)) end
    out("|%s|", table.concat(s))
  end
end
local function dump_ram()
  local spec = os.getenv("PROBE_RAM")
  if not spec then return end
  local parts = {}
  for item in spec:gmatch("[^,]+") do
    local a = item:match("^%$(%x+)$")
    a = a and tonumber(a, 16) or lab(item)
    parts[#parts + 1] = string.format("%s=%02X", item, space:read_u8(a))
  end
  out("ram %s", table.concat(parts, " "))
end

-- ---------------------------------------------------------------- hunt
-- PROBE_HUNT="from,to" (seconds): steer at the nearest enemy, fire when it is
-- lined up within range, walk onto dropped items and press START on them.
local hunt_from, hunt_to = (os.getenv("PROBE_HUNT") or ""):match("([%d.]+),([%d.]+)")
hunt_from, hunt_to = tonumber(hunt_from), tonumber(hunt_to)
local hunt = { tick = 0, fire = false, start = false, stuck = 0, lastpos = -1, detour = 0 }
local function sgn(v) return v > 0 and 1 or (v < 0 and -1 or 0) end
local function stick(dx, dy)
  if dx < 0 then axis("x", 0x00) elseif dx > 0 then axis("x", 0xE4) else axis("x", nil) end
  if dy < 0 then axis("y", 0x00) elseif dy > 0 then axis("y", 0xE4) else axis("y", nil) end
end
local function hunt_step()
  local r = function(n) return space:read_u8(lab(n)) end
  local px, py = r("PLAYER_X"), r("PLAYER_Y")
  local best, bd, bitem
  for i = 0, 7 do
    local kind = space:read_u8(lab("ENEMY_KIND") + i) & 0x7F
    if space:read_u8(lab("ENEMY_ALIVE") + i) ~= 0 and kind >= 1 and kind <= 6 then
      local ex, ey = space:read_u8(lab("ENEMY_X") + i), space:read_u8(lab("ENEMY_Y") + i)
      local d = math.abs(ex - px) + math.abs(ey - py)
      if not bd or d < bd then best, bd, bitem = { ex, ey }, d, false end
    end
  end
  for i = 0, 3 do
    if space:read_u8(lab("ITEM_ALIVE") + i) ~= 0 then
      local ix, iy = space:read_u8(lab("ITEM_X") + i), space:read_u8(lab("ITEM_Y") + i)
      local d = math.abs(ix - px) + math.abs(iy - py)
      if not bd or d < bd then best, bd, bitem = { ix, iy }, d, true end
    end
  end
  local fire = false
  local pos = px * 256 + py
  if pos == hunt.lastpos then hunt.stuck = hunt.stuck + 1 else hunt.stuck = 0 end
  hunt.lastpos = pos
  if not best then
    stick(0, 0)
  else
    local dx, dy = best[1] - px, best[2] - py
    if bitem and dx == 0 and dy == 0 then
      stick(0, 0)
      hunt.start = not hunt.start
      field(KEYS.start[1], KEYS.start[2]):set_value(hunt.start and 1 or 0)
    elseif not bitem and (dx == 0 or dy == 0 or math.abs(dx) == math.abs(dy)) and bd <= 10 then
      stick(sgn(dx), sgn(dy))
      fire = not hunt.fire
    elseif hunt.detour > 0 then
      hunt.detour = hunt.detour - 1
    elseif hunt.stuck > 6 then
      hunt.detour = 8
      if math.random() < 0.5 then stick(0, math.random() < 0.5 and -1 or 1) else stick(math.random() < 0.5 and -1 or 1, 0) end
    elseif math.abs(dx) >= math.abs(dy) then
      stick(sgn(dx), 0)
    else
      stick(0, sgn(dy))
    end
  end
  hunt.fire = fire
  field(KEYS.fire[1], KEYS.fire[2]):set_value(fire and 1 or 0)
end

-- ---------------------------------------------------------------- frame loop
local last_rt, rt_still, last_hud, hud_still = -1, 0, -1, 0
local hud_lo = labels["HUD_CLOCK_LO"]
local game_dl = labels["DISPLAY_LIST_GAME"]
local next_step, next_shot, frames = 1, 1, 0
_G.__probe_sub = emu.add_machine_frame_notifier(function()
  frames = frames + 1
  local t = now()
  while next_step <= #steps and t >= steps[next_step].t do
    for a in steps[next_step].acts:gmatch("[^+]+") do act(a) end
    next_step = next_step + 1
  end
  local sw = space:read_u8(0xB423)
  if swaps0 == nil then swaps0 = sw end
  if sw ~= swaps0 and not swapped then
    swapped = true
    pending = {}
    out("hand-over at %.1fs: swap count %d -> %d, guards off", t, swaps0, sw)
  end
  flush_failures()
  if hunt_from and t >= hunt_from and t < hunt_to and not swapped then
    hunt.tick = hunt.tick + 1
    if hunt.tick % 6 == 0 then hunt_step() end
  end
  -- watchdogs
  local rt = space:read_u8(0x02)
  if rt == last_rt then rt_still = rt_still + 1 else rt_still = 0 end
  last_rt = rt
  if rt_still == 30 then fail("RTCLOK stopped (PC $%04X)", pc()) end
  local dl_now = space:read_u8(0x05) | space:read_u8(0x06) << 8
  if hud_lo and game_dl and dl_now == game_dl then
    local h = space:read_u8(hud_lo)
    if h == last_hud then hud_still = hud_still + 1 else hud_still = 0 end
    last_hud = h
    if hud_still == 180 then fail("game frame counter stopped in play (PC $%04X)", pc()) end
  end
  if next_shot <= #shots and t >= shots[next_shot] then
    next_shot = next_shot + 1
    out("at %.1fs (frame %d) PC $%04X", t, frames, pc())
    local ok, err = pcall(function() dump_screen(); dump_ram() end)
    if not ok then out("dump error %s", tostring(err)) end
    screen:snapshot(string.format("%s_%05.1f.png", tag, t))
  end
  if t >= secs then
    flush_failures()
    out("done %d frames, %d failures", frames, failures)
    out(failures == 0 and "PASS" or "FAILED")
    manager.machine:exit()
  end
end)
out("probe up: mailbox code $%04X-$%04X", mbx_lo or 0, mbx_hi or 0)

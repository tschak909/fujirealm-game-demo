' sound.bas -- minimal PSG effects, channel 0 only, no PLAY (the music
' player would cost 28 of the 8-bit variable pool).
'
' Effects 1-5 (SFX_SHOOT/HURT/DEATH/KILL/LEVELUP) are the five shared with
' the Atari and Lynx clients, in the Lynx's order, so all three say the same
' things at the same moments -- see lynx-client/src/sfx.c. Effects 6-7 (step,
' pickup) are Intellivision-local cues the other two have no equivalent for.
'
' Flat SFX_ROW-wide rows indexed (id-1)*SFX_ROW: a power of two, so no
' runtime multiply. A row ends early on a zero volume, which is how the two
' short local cues share the same table shape as the long ones.
'
' One row step is one LOOP PASS, not one frame. A pass is 2-8 frames, which
' is why these rows are 4 steps where the Lynx uses 8 -- an 8-step row here
' would run up to a second.
'
' The period column is the PSG's 12-bit divisor: pitch = 111860 / divisor.
' These are the Lynx's frequency targets converted, and have not been heard
' on hardware -- treat them as a starting point for a tuning pass, not as
' final. Volume is the PSG's 0-15 amplitude (the Lynx's 0-127 / 8).

sfx_per_tab:
    DATA   20,  30,  45,  73        ' 1 SHOOT    descending zap
    DATA  360, 324, 288, 252        ' 2 HURT     rising
    DATA   38,  73, 109, 163        ' 3 DEATH    long fall
    DATA   55,  73,  91, 109        ' 4 KILL
    DATA   64,  54,  54,  43        ' 5 LEVELUP  rising arpeggio
    DATA 1400,   0,   0,   0        ' 6 STEP     (local extra)
    DATA  500, 600,   0,   0        ' 7 PICKUP   (local extra)
sfx_vol_tab:
    DATA  8,  8,  6,  4
    DATA 14, 12,  8,  4
    DATA 14, 12,  8,  4
    DATA 14, 12,  8,  4
    DATA  8,  8,  8,  8
    DATA  4,  0,  0,  0
    DATA  9,  5,  0,  0

' Indexed straight by the server's MSG_* id (server/quests.py); anything not
' listed, including id 0, is deliberately silent -- most messages make no
' sound on any client. Same choices as the Atari's sfx_message_map, extended
' over the ids added since: that table stops at 21, so PVP_KILL had no sound
' there. Damage is NOT in here -- a bite arrives as a message, but the
' reliable signal is the HUD health drop, which is where all three clients
' trigger SFX_HURT.
sfx_msg_tab:
    ' 0 none        1 qst started  2 qst progress 3 qst ready   4 qst complete
    DATA 0, 0, 0, 0, 0
    ' 5 beaver kill 6 got sticks   7 beaver bites 8 qst remind  9 farmer thanks
    DATA SFX_KILL, 0, 0, 0, 0
    ' 10 level up      11 died       12 respawn grave 13 respawn cave 14 gold
    DATA SFX_LEVELUP, SFX_DEATH, SFX_DEATH, SFX_DEATH, 0
    ' 15 goblin kill 16 goblin bites 17 qst offer 18 welcome new 19 welcome back
    DATA SFX_KILL, 0, 0, 0, 0
    ' 20 goblin thanks 21 pvp hit  22 player entered 23 player left 24 pvp kill
    DATA 0, 0, 0, 0, SFX_KILL
    ' 25 pvp arena locked
    DATA 0

' ---------------------------------------------------------------------------
' sfx_start: request effect sfx_id.
'
' The two local cues (ids >= SFX_STEP) are LOW PRIORITY: they only play into
' an idle channel, so a footstep -- which fires on every predicted step --
' can never stomp a kill or a level-up. Everything else preempts, which for
' effects this short is inaudible (the same call the Lynx makes).
' ---------------------------------------------------------------------------
sfx_start: PROCEDURE
    IF sfx_id = 0 THEN RETURN
    IF sfx_id > SFX_PICKUP THEN RETURN
    IF sfx_id >= SFX_STEP THEN
        IF sfx_end <> 0 THEN RETURN
    END IF
    sfx_at = (sfx_id - 1) * SFX_ROW
    sfx_end = sfx_at + SFX_ROW
END

' ---------------------------------------------------------------------------
' sfx_tick: advance one step, once per loop pass.
'
' sfx_end = 0 is the idle sentinel, and no playing effect can have it (the
' earliest end is SFX_ROW). The distinction matters: running out of steps and
' being silent are one pass apart, and collapsing them leaves the last tone
' sounding forever.
' ---------------------------------------------------------------------------
sfx_tick: PROCEDURE
    IF sfx_end = 0 THEN RETURN
    IF sfx_at = sfx_end THEN
        SOUND 0, 1, 0
        sfx_end = 0
        RETURN
    END IF
    #t0 = sfx_vol_tab(sfx_at)
    IF #t0 = 0 THEN                 ' zero padding ends a short row early
        SOUND 0, 1, 0
        sfx_end = 0
        RETURN
    END IF
    SOUND 0, sfx_per_tab(sfx_at), #t0
    sfx_at = sfx_at + 1
END

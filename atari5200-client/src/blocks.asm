; FujiRealm for the Atari 5200 -- where the game's variable blocks live.
;
; fujirealm.asm assembles each of its in-code variable clusters at
; A52_Vn_RAM (and its display lists at A52_DL_RAM) while storing the bytes in
; ROM at A52_Vn_ROM; crt0 copies every block listed here at start-up, so
; initial values survive with no change to the game's code.

A52_V1_RAM      = A52_VARS_RAM
A52_V2_RAM      = A52_V1_END
A52_V3_RAM      = A52_V2_END
A52_V4_RAM      = A52_V3_END
A52_V5_RAM      = A52_V4_END
A52_V6_RAM      = A52_V5_END
A52_V7_RAM      = A52_V6_END
A52_V8_RAM      = A52_V7_END
.if BUILD_PMG_PLAYER
A52_V9_RAM      = A52_V8_END
A52_V10_RAM     = A52_V9_END
A52_VARS_END    = A52_V10_END
.else
A52_VARS_END    = A52_V8_END
.endif

a52_copytab
        dta a(A52_VDL_ROM),a(A52_DL_RAM),a(A52_VDL_END-A52_DL_RAM)
        dta a(A52_V1_ROM),a(A52_V1_RAM),a(A52_V1_END-A52_V1_RAM)
        dta a(A52_V2_ROM),a(A52_V2_RAM),a(A52_V2_END-A52_V2_RAM)
        dta a(A52_V3_ROM),a(A52_V3_RAM),a(A52_V3_END-A52_V3_RAM)
        dta a(A52_V4_ROM),a(A52_V4_RAM),a(A52_V4_END-A52_V4_RAM)
        dta a(A52_V5_ROM),a(A52_V5_RAM),a(A52_V5_END-A52_V5_RAM)
        dta a(A52_V6_ROM),a(A52_V6_RAM),a(A52_V6_END-A52_V6_RAM)
        dta a(A52_V7_ROM),a(A52_V7_RAM),a(A52_V7_END-A52_V7_RAM)
        dta a(A52_V8_ROM),a(A52_V8_RAM),a(A52_V8_END-A52_V8_RAM)
.if BUILD_PMG_PLAYER
        dta a(A52_V9_ROM),a(A52_V9_RAM),a(A52_V9_END-A52_V9_RAM)
        dta a(A52_V10_ROM),a(A52_V10_RAM),a(A52_V10_END-A52_V10_RAM)
.endif
        dta a(0)

; Guards.
        ert A52_VARS_END>A52_VARS_LIMIT                 ; variables overran
        ert A52_VDL_END>A52_VARS_RAM                    ; display lists overran
        ert (A52_DL_RAM&$FC00)<>((A52_VDL_END-1)&$FC00) ; a display list crosses 1K
        ert (FONT&$3FF)<>0                              ; ANTIC needs a 1K-aligned font
        ert tile2x2_br+(tile2x2_br-tile2x2_bl)>A52_TILE_END
        ert (SCREEN&$F000)<>((SCREEN_BACK+959)&$F000)   ; screens cross 4K
.if BUILD_PMG_PLAYER
        ert (PM_BASE_ADDR&$7FF)<>0                      ; single-line PM needs 2K
.endif

; FujiRealm for the Atari 5200 -- build root.
;
; Assemble with -d:A5200=1. The game is atari8-client/fujirealm.asm, shared
; with the 800; this file wraps it in a flat 32K cartridge:
;   $4000-$AFFF  the game's code and read-only data, packed, then the 5200
;                layer (src/); the game's variable blocks are stored here too
;                and copied to RAM by crt0
;   $B000-$B7FF  left as $FF: the FujiNet cart's mailbox
;   $B800-$BBFF  the game font (FONT)
;   $BFE0        the "FUJI" claim and the BIOS cartridge header
; MADS writes XEX-style segments; tools/mka52.py places them in the image.

        icl "src/ram5200.inc"

        org A52_ROM_START
        icl "../atari8-client/fujirealm.asm"
        icl "src/crt0.asm"
        icl "src/mailbox.asm"
        icl "src/siov.asm"
        icl "src/nstrans.asm"
        icl "src/ciov.asm"
        icl "src/blocks.asm"
A52_ROM_END
        ert A52_ROM_END>A52_MBX_HOLE                    ; code ran into the mailbox

        org A52_CLAIM
        dta c'FUJI',1,0,0                               ; claim: version 1, kind from size
        dta $02                                         ; $BFE7: PAL-compatible
        dta d'      FUJIREALM     '                     ; $BFE8: BIOS title (skipped)
        dta $FF                                         ; $BFFC
        dta $FF                                         ; $BFFD: skip the BIOS title
        dta a(a52_reset)                                ; $BFFE: entry

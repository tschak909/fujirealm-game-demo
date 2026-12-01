; FujiRealm for the Atari 5200 -- start-up, VBI and keypad IRQ.
;
; There is no OS: the BIOS jumps to a52_reset ($BFFE) and dispatches its NMI
; and IRQ through the vectors at $0200, pushing nothing. This file stands in
; for the 800 OS pieces the game leans on:
;   RTCLOK      ticked by the VBI (its only owner)
;   PORTA       the analog stick as the 800's joystick nibble
;   KEY/SKSTAT  keypad keys and the top button as the 800 keyboard codes the
;               game compares; SKSTAT bit 2 low while one is held
;   CONSOL      # held clears bit 1 (the 800's SELECT)
; and sets the hardware up the way the 800 OS would have left it.

A52_STICK_LO    = $40           ; pot readings below this: up / left
A52_STICK_HI    = $A4           ; above this: down / right
A52_HOLD_FRAMES = 4             ; a held keypad key repeats its IRQ; this long
                                ; without one and it counts as released
A52_K_SELECT    = $FE           ; keymap marker: # is the 800's SELECT

a52_reset
        sei
        cld
        ldx #$FF
        txs
        lda #0
        sta ANTIC_NMIEN
        sta ANTIC_DMACTL
        sta POKEY_IRQEN
        ldx #$1F
a52_reset_gtia
        sta $C000,x
        dex
        bpl a52_reset_gtia
        ldx #$0F
a52_reset_pokey
        sta $E800,x
        dex
        bpl a52_reset_pokey
; RAM: pages 1-$3F, then zero page.
        lda #$01
        sta a52_ptr+1
        lda #0
        sta a52_ptr
        tay
a52_reset_page
        sta (a52_ptr),y
        iny
        bne a52_reset_page
        inc a52_ptr+1
        ldx a52_ptr+1
        cpx #>A52_RAM_END
        bne a52_reset_page
        tax
a52_reset_zp
        sta $00,x
        inx
        bne a52_reset_zp
; Vectors.
        ldx #A52_VEC_END-VIMIRQ-1
a52_reset_vec
        lda a52_vectors,x
        sta VIMIRQ,x
        dex
        bpl a52_reset_vec
; A blank display list until the game shows its own; ANTIC must never be
; left on an unset list (it could fetch from the mailbox).
        lda #<a52_blank_dl
        sta ANTIC_DLISTL
        sta SDLSTL
        lda #>a52_blank_dl
        sta ANTIC_DLISTH
        sta SDLSTL+1
        lda #OS_FONT_PAGE
        sta ANTIC_CHBASE
        lda #$02                        ; inverse video on, as the 800 OS leaves it
        sta ANTIC_CHACTL
        lda #$22
        sta ANTIC_DMACTL
        sta SDMCTL
; POKEY: keypad scan on with debounce off (the 5200 keypad needs it off),
; keypad IRQ only.
        lda #$02
        sta POKEY_SKCTL
        lda #$40
        sta A52_POKMSK
        sta POKEY_IRQEN
; Pots on for controller 1. Without bit 2 the pots never charge and a real
; console reads the stick as held down (emulators don't model it).
        lda #$04
        sta GTIA_CONSOL
        sta POKEY_POTGO
        jsr a52_copy_blocks
; The 800 inputs at rest.
        lda #$FF
        sta A52_KEY
        sta A52_SKSTAT
        sta A52_PORTA
        lda #$07
        sta A52_CONSOL
        lda #$40                        ; VBI on: RTCLOK ticks before the game runs
        sta ANTIC_NMIEN
        cli
        jmp start

; Copy each (rom, ram, length) block in a52_copytab: the game's variables,
; which on the 800 sit among its code and load with it.
a52_copy_blocks
        ldx #0
a52_copy_blocks_next
        lda a52_copytab+1,x
        beq a52_copy_blocks_done        ; ROM address 0 ends the table
        sta a52_ptr+1
        lda a52_copytab,x
        sta a52_ptr
        lda a52_copytab+2,x
        sta a52_ptr2
        lda a52_copytab+3,x
        sta a52_ptr2+1
        lda a52_copytab+4,x
        sta a52_cnt
        lda a52_copytab+5,x
        sta a52_cnt+1
        ldy #0
a52_copy_blocks_byte
        lda a52_cnt
        ora a52_cnt+1
        beq a52_copy_blocks_step
        lda (a52_ptr),y
        sta (a52_ptr2),y
        inc a52_ptr
        bne a52_copy_blocks_dst
        inc a52_ptr+1
a52_copy_blocks_dst
        inc a52_ptr2
        bne a52_copy_blocks_cnt
        inc a52_ptr2+1
a52_copy_blocks_cnt
        lda a52_cnt
        bne a52_copy_blocks_lo
        dec a52_cnt+1
a52_copy_blocks_lo
        dec a52_cnt
        jmp a52_copy_blocks_byte
a52_copy_blocks_step
        txa
        clc
        adc #6
        tax
        bne a52_copy_blocks_next
a52_copy_blocks_done
        rts

; ---------------------------------------------------------------------------
; VBI. The BIOS has already acknowledged the NMI.
a52_vbi
        pha
        txa
        pha
        tya
        pha
        inc A52_RTCLOKL
        bne a52_vbi_clock
        inc A52_RTCLOKH
a52_vbi_clock
        lda current_font_page           ; the first DLI of a frame: game font
        sta A52_DLI_CHB
; Stick -> the 800's PORTA nibble: bit 0 up, 1 down, 2 left, 3 right, low =
; pushed. The pots were read by the scan the last VBI started.
        lda #$0F
        sta a52_vbi_save
        lda POKEY_POT1
        cmp #A52_STICK_LO
        bcs a52_vbi_not_up
        lda a52_vbi_save
        and #%1110
        sta a52_vbi_save
        jmp a52_vbi_x
a52_vbi_not_up
        cmp #A52_STICK_HI+1
        bcc a52_vbi_x
        lda a52_vbi_save
        and #%1101
        sta a52_vbi_save
a52_vbi_x
        lda POKEY_POT0
        cmp #A52_STICK_LO
        bcs a52_vbi_not_left
        lda a52_vbi_save
        and #%1011
        sta a52_vbi_save
        jmp a52_vbi_stick
a52_vbi_not_left
        cmp #A52_STICK_HI+1
        bcc a52_vbi_stick
        lda a52_vbi_save
        and #%0111
        sta a52_vbi_save
a52_vbi_stick
        lda a52_vbi_save
        sta A52_PORTA
        sta POKEY_POTGO
; Top button: a fresh press is the 800's RETURN.
        lda POKEY_SKSTAT
        and #$08
        bne a52_vbi_btn2_up
        lda a52_btn2_down
        bne a52_vbi_keys
        lda #1
        sta a52_btn2_down
        lda #KEY_RETURN
        sta A52_KEY
        jmp a52_vbi_keys
a52_vbi_btn2_up
        lda #0
        sta a52_btn2_down
a52_vbi_keys
        lda a52_keyhold
        beq a52_vbi_keyhold_done
        dec a52_keyhold
a52_vbi_keyhold_done
        lda a52_selhold
        beq a52_vbi_selhold_done
        dec a52_selhold
a52_vbi_selhold_done
        lda a52_keyhold
        ora a52_btn2_down
        beq a52_vbi_keys_up
        lda #$FB
        bne a52_vbi_skstat
a52_vbi_keys_up
        lda #$FF
a52_vbi_skstat
        sta A52_SKSTAT
        lda a52_selhold
        beq a52_vbi_select_up
        lda #$05
        bne a52_vbi_consol
a52_vbi_select_up
        lda #$07
a52_vbi_consol
        sta A52_CONSOL
a52_vbi_exit
        pla
        tay
        pla
        tax
        pla
a52_rti
        rti

; ---------------------------------------------------------------------------
; IRQ: the keypad (the only source enabled). Each press, and each scan while
; a key stays down, lands here.
a52_irq
        pha
        txa
        pha
        lda POKEY_IRQST
        and #$40
        php
        lda #0                          ; acknowledge whatever it was
        sta POKEY_IRQEN
        lda A52_POKMSK
        sta POKEY_IRQEN
        plp
        bne a52_irq_done
        lda POKEY_KBCODE
        lsr
        and #$0F
        tax
        cpx a52_keynum
        bne a52_irq_fresh
        lda a52_keyhold                 ; a repeat of the key still held
        ora a52_selhold
        bne a52_irq_held
a52_irq_fresh
        stx a52_keynum
        lda #1
        sta a52_keynew
a52_irq_held
        lda a52_keymap,x
        cmp #A52_K_SELECT
        beq a52_irq_select
        cmp #KEY_NONE
        beq a52_irq_unmapped
        sta A52_KEY
        lda #$FB                        ; down now, not at the next VBI
        sta A52_SKSTAT
a52_irq_unmapped
        lda #A52_HOLD_FRAMES
        sta a52_keyhold
        jmp a52_irq_done
a52_irq_select
        lda #A52_HOLD_FRAMES
        sta a52_selhold
        lda #$05
        sta A52_CONSOL
a52_irq_done
        pla
        tax
        pla
        rti

; Called from the game's title wait (and the connection-failed screen): *
; hands the console back to CONFIG. The * that left the game is still held
; when the title appears, so * counts only once the keys have been seen up
; here; ns_init disarms it again for the next visit.
a52_title_keys
        lda A52_SKSTAT
        and #KEY_DOWN_MASK
        beq a52_title_keys_down
        lda #1
        sta a52_title_armed
        rts
a52_title_keys_down
        lda a52_title_armed
        beq a52_title_keys_done
        lda A52_KEY
        cmp #KEY_ESC
        bne a52_title_keys_done
        jsr ns_end_stream
        jsr fn_go_config                ; returns only if the cart never arms
        lda #KEY_NONE
        sta A52_KEY
a52_title_keys_done
        rts

; Keypad key number ((KBCODE >> 1) & 15) -> the 800 keyboard code.
a52_keymap
        dta KEY_NONE                    ; 0  no key
        dta A52_K_SELECT                ; 1  #      server host (title)
        dta KEY_C                       ; 2  0      change username (title)
        dta KEY_ESC                     ; 3  *      back / decline
        dta KEY_NONE                    ; 4  RESET
        dta KEY_NONE                    ; 5  9
        dta KEY_NONE                    ; 6  8
        dta KEY_NONE                    ; 7  7
        dta KEY_NONE                    ; 8  PAUSE
        dta KEY_NONE                    ; 9  6
        dta KEY_V                       ; 10 5      walk speed
        dta KEY_P                       ; 11 4      toggle PvP
        dta KEY_RETURN                  ; 12 START  interact / accept / close
        dta KEY_H                       ; 13 3      help
        dta KEY_M                       ; 14 2      map
        dta KEY_I                       ; 15 1      inventory

a52_vectors
        dta a(a52_irq)                  ; VIMIRQ
        dta a(a52_vbi)                  ; VVBLKI
        dta a(a52_rti)                  ; VVBLKD (unused)
        dta a(a52_rti)                  ; VDSLST (the game installs its DLI)
        dta a(a52_rti)                  ; VKYBDI
        dta a(a52_rti)                  ; VKYBDF
        dta a(a52_rti)                  ; VTRIGR
        dta a(a52_rti)                  ; VBRKOP
        dta a(a52_rti)                  ; VSERIN
        dta a(a52_rti)                  ; VSEROR
        dta a(a52_rti)                  ; VSEROC
        dta a(a52_rti)                  ; VTIMR1
        dta a(a52_rti)                  ; VTIMR2
        dta a(a52_rti)                  ; VTIMR4

        .align $10
a52_blank_dl
        dta $70,$70,$70,$41,a(a52_blank_dl)

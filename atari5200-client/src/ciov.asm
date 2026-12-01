; FujiRealm for the Atari 5200 -- the 800's CIOV for E:, with an on-screen
; keyboard.
;
; The game asks for its username and server host through E: on IOCB1: OPEN,
; PUT_RECORD for the prompt, GET_RECORD for the answer, CLOSE. This is just
; enough of E: for that, so those routines run unchanged:
;   OPEN        clear the text screen and show it
;   PUT_RECORD  print ATASCII, $9B starts a new line
;   GET_RECORD  type on a stick-driven keyboard; the text, then $9B, goes to
;               ICBAL (at most ICBLL-2 characters, the game's own limit)
;   CLOSE       nothing
; Keyboard: stick picks a key, bottom button types it, top button deletes,
; START (or END) finishes, * cancels (Y = 128, as BREAK does on the 800).

CIO_ICCOM       = $0342
CIO_ICBAL       = $0344
CIO_ICBAH       = $0345
CIO_ICBLL       = $0348
CIO_ICBLH       = $0349

OSK_COLS        = 13
OSK_ROWS        = 4                     ; three of characters, then DEL / END
OSK_TOP         = 13                    ; first screen row of the keyboard
OSK_HELP_ROW    = 22                    ; key rows are 2 apart: 13 15 17, DEL/END 19
OSK_REPEAT      = 12                    ; frames between stick repeats

a52_ciov
        lda CIO_ICCOM,x
        cmp #CIO_OPEN
        beq e_open
        cmp #CIO_PUT_RECORD
        bne e_not_put
        jmp e_put
e_not_put
        cmp #CIO_GET_RECORD
        bne e_ok_rts
        jmp e_get
e_ok_rts
        ldy #1
        rts

e_open
        stx osk_save_x
        jsr wait_frame_tick
        ldx #<display_list_text
        ldy #>display_list_text
        lda #OS_FONT_PAGE
        jsr apply_display_now
        jsr e_clear
        lda #0
        sta e_row
        sta e_col
        ldx osk_save_x
        ldy #1
        rts

; Clear the text screen (40 x 24 at SCREEN).
e_clear
        lda #<SCREEN
        sta a52_ptr
        lda #>SCREEN
        sta a52_ptr+1
        ldx #4                          ; 4 x 256 covers 960
        lda #0
        tay
e_clear_loop
        sta (a52_ptr),y
        iny
        bne e_clear_loop
        inc a52_ptr+1
        dex
        bne e_clear_loop
        rts

; a52_ptr = SCREEN + row A * 40.
e_row_addr
        sta a52_t0
        lda #0
        sta a52_ptr+1
        lda a52_t0
        asl
        asl
        asl                             ; row*8 (row < 32)
        sta a52_t1
        asl
        rol a52_ptr+1
        asl
        rol a52_ptr+1                   ; row*32
        clc
        adc a52_t1
        bcc e_row_addr_nc
        inc a52_ptr+1
e_row_addr_nc
        clc
        adc #<SCREEN
        sta a52_ptr
        lda a52_ptr+1
        adc #>SCREEN
        sta a52_ptr+1
        rts

; ATASCII A -> screen code.
e_ata2int
        sta a52_t2
        and #$7F
        cmp #$20
        bcs e_ata_not_ctrl
        adc #$40
        bne e_ata_done
e_ata_not_ctrl
        cmp #$60
        bcs e_ata_done
        sec
        sbc #$20
e_ata_done
        sta a52_t3
        lda a52_t2
        and #$80
        ora a52_t3
        rts

e_put
        stx osk_save_x
        lda CIO_ICBAL,x
        sta a52_ptr2
        lda CIO_ICBAH,x
        sta a52_ptr2+1
        lda CIO_ICBLL,x
        sta a52_cnt
        beq e_put_done
e_put_loop
        ldy #0
        lda (a52_ptr2),y
        cmp #$9B
        beq e_put_eol
        jsr e_ata2int
        pha
        lda e_row
        jsr e_row_addr
        pla
        ldy e_col
        cpy #40
        bcs e_put_next
        sta (a52_ptr),y
        inc e_col
        bne e_put_next
e_put_eol
        jsr e_newline
e_put_next
        inc a52_ptr2
        bne e_put_dec
        inc a52_ptr2+1
e_put_dec
        dec a52_cnt
        bne e_put_loop
e_put_done
        ldx osk_save_x
        ldy #1
        rts

e_newline
        lda #0
        sta e_col
        lda e_row
        cmp #OSK_TOP-2
        bcs e_newline_done
        inc e_row
e_newline_done
        rts

; ---------------------------------------------------------------------------
e_get
        stx osk_save_x
        lda CIO_ICBLL,x
        sec
        sbc #2
        bcs e_get_max_ok
        lda #0
e_get_max_ok
        cmp #38
        bcc e_get_max_set
        lda #38
e_get_max_set
        sta osk_max
        lda #0
        sta osk_len
        sta osk_x
        sta osk_y
        sta a52_keynew
        lda #$FF                        ; buttons count only after a release
        sta osk_fire
        sta osk_stick
        lda e_row
        sta osk_row0
        jsr osk_draw_keys
        jsr osk_draw_text
e_get_loop
        jsr wait_frame_tick
        jsr osk_input
        cmp #1
        beq e_get_end
        cmp #2
        beq e_get_cancel
        jmp e_get_loop
e_get_end
; Copy the typed text and an EOL to ICBAL.
        ldx osk_save_x
        lda CIO_ICBAL,x
        sta a52_ptr2
        lda CIO_ICBAH,x
        sta a52_ptr2+1
        ldy #0
e_get_copy
        cpy osk_len
        beq e_get_eol
        lda osk_buf,y
        sta (a52_ptr2),y
        iny
        bne e_get_copy
e_get_eol
        lda #$9B
        sta (a52_ptr2),y
        iny
        tya
        ldx osk_save_x
        sta CIO_ICBLL,x
        lda #0
        sta CIO_ICBLH,x
        jsr e_newline
        ldy #1
        rts
e_get_cancel
        ldx osk_save_x
        ldy #128
        rts

; One frame of keyboard input. A = 0 keep going, 1 done, 2 cancelled.
osk_input
        lda a52_keynew
        beq osk_input_stick
        lda #0
        sta a52_keynew
        lda a52_keynum
        cmp #12                         ; START
        bne osk_input_not_start
        lda #1
        rts
osk_input_not_start
        cmp #3                          ; *
        bne osk_input_stick
        lda #2
        rts
osk_input_stick
        lda A52_PORTA
        and #$0F
        cmp #$0F
        bne osk_input_held
        sta osk_stick                   ; centred: next push moves at once
        jmp osk_input_buttons
osk_input_held
        cmp osk_stick
        beq osk_input_repeat
        sta osk_stick
        lda #OSK_REPEAT
        sta osk_rep
        jmp osk_input_move
osk_input_repeat
        dec osk_rep
        bne osk_input_buttons
        lda #OSK_REPEAT
        sta osk_rep
osk_input_move
        jsr osk_move
osk_input_buttons
; bit 0 of osk_fire: bottom button latched, bit 1: top button latched.
        lda TRIG0
        and #1
        bne osk_input_fire_up
        lda osk_fire
        and #1
        bne osk_input_top
        lda osk_fire
        ora #1
        sta osk_fire
        jsr osk_press
        rts
osk_input_fire_up
        lda osk_fire
        and #$FE
        sta osk_fire
osk_input_top
        lda a52_btn2_down
        beq osk_input_top_up
        lda osk_fire
        and #2
        bne osk_input_none
        lda osk_fire
        ora #2
        sta osk_fire
        jsr osk_backspace
        lda #0
        rts
osk_input_top_up
        lda osk_fire
        and #$FD
        sta osk_fire
osk_input_none
        lda #0
        rts

; Move the cursor by the stick nibble in osk_stick (bit 0 up, 1 down,
; 2 left, 3 right; low = pushed).
osk_move
        jsr osk_draw_cursor_off
        lda osk_stick
        and #1
        bne osk_move_not_up
        lda osk_y
        beq osk_move_not_up
        dec osk_y
osk_move_not_up
        lda osk_stick
        and #2
        bne osk_move_not_down
        lda osk_y
        cmp #OSK_ROWS-1
        bcs osk_move_not_down
        inc osk_y
osk_move_not_down
        lda osk_stick
        and #4
        bne osk_move_not_left
        lda osk_x
        beq osk_move_not_left
        dec osk_x
osk_move_not_left
        lda osk_stick
        and #8
        bne osk_move_not_right
        lda osk_x
        cmp #OSK_COLS-1
        bcs osk_move_not_right
        inc osk_x
osk_move_not_right
        jmp osk_draw_cursor_on

; Fire on the selected key. A = 0 keep going, 1 done.
osk_press
        lda osk_y
        cmp #OSK_ROWS-1
        bne osk_press_char
        lda osk_x
        cmp #OSK_COLS/2
        bcs osk_press_end
        jsr osk_backspace
        lda #0
        rts
osk_press_end
        lda #1
        rts
osk_press_char
        lda osk_len
        cmp osk_max
        bcs osk_press_full
        jsr osk_key_index
        tax
        lda osk_chars,x
        ldy osk_len
        sta osk_buf,y
        inc osk_len
        jsr osk_draw_text
osk_press_full
        lda #0
        rts

osk_backspace
        lda osk_len
        beq osk_backspace_done
        dec osk_len
        jsr osk_draw_text
osk_backspace_done
        rts

; X/A = index of the selected character key (osk_y * 13 + osk_x).
osk_key_index
        lda osk_y
        asl
        asl
        sta a52_t0                      ; y*4
        asl                             ; y*8
        clc
        adc a52_t0                      ; y*12
        adc osk_y                       ; y*13
        adc osk_x
        rts

; The typed text on osk_row0, with a block cursor.
osk_draw_text
        lda osk_row0
        jsr e_row_addr
        ldy #0
osk_draw_text_loop
        cpy osk_len
        beq osk_draw_text_cursor
        lda osk_buf,y
        jsr e_ata2int
        sta (a52_ptr),y
        iny
        bne osk_draw_text_loop
osk_draw_text_cursor
        lda #$80                        ; inverse space
        sta (a52_ptr),y
        iny
        lda #0
osk_draw_text_clear
        cpy #40
        bcs osk_draw_text_done
        sta (a52_ptr),y
        iny
        bne osk_draw_text_clear
osk_draw_text_done
        rts

; The key grid: 13 cells of 3 columns per row, DEL and END below.
osk_draw_keys
        lda #0
        sta osk_y
osk_draw_keys_row
        lda osk_y
        asl
        clc
        adc #OSK_TOP
        jsr e_row_addr
        lda #0
        sta osk_x
osk_draw_keys_cell
        jsr osk_key_index
        tax
        lda osk_chars,x
        jsr e_ata2int
        pha
        lda osk_x
        asl
        adc osk_x                       ; x*3
        tay
        iny
        iny                             ; centre of the cell, from column 1
        pla
        sta (a52_ptr),y
        inc osk_x
        lda osk_x
        cmp #OSK_COLS
        bne osk_draw_keys_cell
        inc osk_y
        lda osk_y
        cmp #OSK_ROWS-1
        bne osk_draw_keys_row
osk_draw_keys_last
        lda #OSK_TOP+(OSK_ROWS-1)*2
        jsr e_row_addr
        ldy #OSK_DEL_COL
        ldx #0
osk_draw_keys_del
        lda osk_del_text,x
        sta (a52_ptr),y
        iny
        inx
        cpx #3
        bne osk_draw_keys_del
        ldy #OSK_END_COL
        ldx #0
osk_draw_keys_end
        lda osk_end_text,x
        sta (a52_ptr),y
        iny
        inx
        cpx #3
        bne osk_draw_keys_end
        lda #OSK_HELP_ROW
        jsr e_row_addr
        ldy #0
osk_draw_keys_help
        lda osk_help_text,y
        cmp #$FF
        beq osk_draw_keys_done
        sta (a52_ptr),y
        iny
        bne osk_draw_keys_help
osk_draw_keys_done
        lda #0
        sta osk_x
        sta osk_y
        jmp osk_draw_cursor_on

OSK_DEL_COL     = 10
OSK_END_COL     = 26

osk_draw_cursor_on
        lda #$80
        bne osk_draw_cursor
osk_draw_cursor_off
        lda #0
osk_draw_cursor
        sta a52_t2
        lda osk_y
        asl
        clc
        adc #OSK_TOP
        jsr e_row_addr
        lda osk_y
        cmp #OSK_ROWS-1
        bne osk_draw_cursor_cell
        ldy #OSK_DEL_COL-1
        lda osk_x
        cmp #OSK_COLS/2
        bcc osk_draw_cursor_wide
        ldy #OSK_END_COL-1
osk_draw_cursor_wide
        ldx #5
        bne osk_draw_cursor_loop
osk_draw_cursor_cell
        lda osk_x
        asl
        adc osk_x
        tay
        iny
        ldx #3
osk_draw_cursor_loop
        lda (a52_ptr),y
        and #$7F
        ora a52_t2
        sta (a52_ptr),y
        iny
        dex
        bne osk_draw_cursor_loop
        rts

osk_chars
        dta c'ABCDEFGHIJKLM'
        dta c'NOPQRSTUVWXYZ'
        dta c'0123456789.-_'
osk_del_text
        dta d'DEL'
osk_end_text
        dta d'END'
osk_help_text
        dta d'FIRE TYPE  TOP DELETE  START OK  * BACK',$FF

; FujiRealm for the Atari 5200 -- the 800's SIOV, over the cart mailbox.
;
; The game fills the 800's DCB at $0300 and calls SIOV for its AppKey and N:
; (login) commands. On the 5200 the DCB is plain RAM, and this routine turns it
; into one mailbox transaction, so the game's SIO wrappers run unchanged.
; Returns Y = 1 on success (also in DSTATS), else an SIO-style error code:
; 138 timeout, 139 NAK, 144 device error.
;
; The parameter shape comes from a table keyed on device and command:
;   SIO_P_AUX12  two one-byte parameters, DAUX1 and DAUX2 (N: OPEN, STATUS)
;   SIO_P_WORD   one two-byte parameter, DAUX1/DAUX2 (N: READ, WRITE)
;   SIO_WR       send the DBUF payload (DBYT bytes)
;   SIO_LEN_AUX1 ...but only DAUX1 bytes (AppKey WRITE: the cart stores the
;                whole payload, unlike SIO, which honours DAUX1)
;   SIO_NUL      ...ending at the first NUL, kept (N: OPEN's devicespec)
;   SIO_RD       copy the reply to DBUF, at most DBYT bytes
;   SIO_NOP      nothing to do on the 5200 (netstream enable/STOP)

SIO_P_AUX12     = $01
SIO_P_WORD      = $02
SIO_WR          = $04
SIO_LEN_AUX1    = $08
SIO_NUL         = $10
SIO_RD          = $20
SIO_NOP         = $40

a52_siov_tab
        dta $70,$DC,SIO_WR                      ; AppKey OPEN (6-byte payload)
        dta $70,$DD,SIO_RD                      ; AppKey READ (length + data)
        dta $70,$DE,SIO_WR|SIO_LEN_AUX1         ; AppKey WRITE
        dta $70,$F0,SIO_NOP                     ; netstream enable / STOP
        dta $71,$4F,SIO_P_AUX12|SIO_WR|SIO_NUL  ; N: OPEN
        dta $71,$53,SIO_P_AUX12|SIO_RD          ; N: STATUS
        dta $71,$52,SIO_P_WORD|SIO_RD           ; N: READ
        dta $71,$57,SIO_P_WORD|SIO_WR           ; N: WRITE
        dta $71,$43,0                           ; N: CLOSE
        dta 0

a52_siov
        jsr ns_quiesce
        ldx #0
a52_siov_find
        lda a52_siov_tab,x
        beq a52_siov_unknown
        cmp DDEVIC
        bne a52_siov_next
        lda a52_siov_tab+1,x
        cmp DCOMND
        beq a52_siov_found
a52_siov_next
        inx
        inx
        inx
        bne a52_siov_find
a52_siov_unknown
        ldy #144
        sty DSTATS
        rts
a52_siov_found
        lda a52_siov_tab+2,x
        sta a52_t2                      ; shape flags
        and #SIO_NOP
        beq a52_siov_real
        ldy #1
        sty DSTATS
        rts
a52_siov_real
; FujiBus device = SIO device + unit - 1 (N1: is $71, N2: $72).
        lda DDEVIC
        clc
        adc DUNIT
        sec
        sbc #1
        sta fn_dev
        lda DCOMND
        sta fn_cmd
        lda a52_t2
        and #SIO_P_AUX12|SIO_P_WORD
        beq a52_siov_np0
        cmp #SIO_P_AUX12
        bne a52_siov_np1
        lda #2
        bne a52_siov_npset
a52_siov_np1
        lda #1
        bne a52_siov_npset
a52_siov_np0
        lda #0
a52_siov_npset
        sta fn_npr
        lda #48                         ; ~13 s: a TCP connect can take a while
        sta fn_tmo
        jsr fn_begin
; Parameters.
        lda a52_t2
        and #SIO_P_AUX12
        beq a52_siov_no_aux12
        lda DAUX1
        jsr fn_p8
        lda DAUX2
        jsr fn_p8
a52_siov_no_aux12
        lda a52_t2
        and #SIO_P_WORD
        beq a52_siov_no_word
        lda DAUX1
        ldx DAUX2
        jsr fn_p16
a52_siov_no_word
; Payload.
        lda a52_t2
        and #SIO_WR
        beq a52_siov_go
        lda DBUFLO
        sta a52_ptr
        lda DBUFHI
        sta a52_ptr+1
        lda DBYTLO
        sta a52_cnt
        lda DBYTHI
        sta a52_cnt+1
        lda a52_t2
        and #SIO_LEN_AUX1
        beq a52_siov_send
        lda DAUX1
        sta a52_cnt
        lda #0
        sta a52_cnt+1
a52_siov_send
        lda a52_cnt
        ora a52_cnt+1
        beq a52_siov_go
        ldy #0
        lda (a52_ptr),y
        pha
        jsr fn_txb
        pla
        bne a52_siov_send_next
        lda a52_t2                      ; a NUL ends a devicespec
        and #SIO_NUL
        bne a52_siov_go
a52_siov_send_next
        inc a52_ptr
        bne a52_siov_send_dec
        inc a52_ptr+1
a52_siov_send_dec
        lda a52_cnt
        bne a52_siov_send_dec_lo
        dec a52_cnt+1
a52_siov_send_dec_lo
        dec a52_cnt
        jmp a52_siov_send
a52_siov_go
        jsr fn_go
        beq a52_siov_ok
        cmp #$FF
        bne a52_siov_not_timeout
        ldy #138
        bne a52_siov_fail
a52_siov_not_timeout
        cmp #$15
        bne a52_siov_device_err
        ldy #139
        bne a52_siov_fail
a52_siov_device_err
        ldy #144
a52_siov_fail
        sty DSTATS
        rts
a52_siov_ok
        lda a52_t2
        and #SIO_RD
        beq a52_siov_done
; Copy min(reply length, DBYT) bytes to DBUF.
        lda DBUFLO
        sta a52_ptr
        lda DBUFHI
        sta a52_ptr+1
        lda FN_RXLEN
        sta a52_cnt
        lda FN_RXLEN+1
        sta a52_cnt+1
        lda a52_cnt+1
        cmp DBYTHI
        bcc a52_siov_copy
        bne a52_siov_clip
        lda a52_cnt
        cmp DBYTLO
        bcc a52_siov_copy
a52_siov_clip
        lda DBYTLO
        sta a52_cnt
        lda DBYTHI
        sta a52_cnt+1
a52_siov_copy
        jsr a52_copy_reply
a52_siov_done
        ldy #1
        sty DSTATS
        rts

; Copy a52_cnt bytes from FN_REPLY to (a52_ptr). The reply window is painted
; memory, not a hotspot page, so indexed and indirect reads are fine there.
a52_copy_reply
        lda #<FN_REPLY
        sta a52_ptr2
        lda #>FN_REPLY
        sta a52_ptr2+1
        ldy #0
a52_copy_reply_loop
        lda a52_cnt
        ora a52_cnt+1
        beq a52_copy_reply_done
        lda (a52_ptr2),y
        sta (a52_ptr),y
        iny
        bne a52_copy_reply_dec
        inc a52_ptr+1
        inc a52_ptr2+1
a52_copy_reply_dec
        lda a52_cnt
        bne a52_copy_reply_dec_lo
        dec a52_cnt+1
a52_copy_reply_dec_lo
        dec a52_cnt
        jmp a52_copy_reply_loop
a52_copy_reply_done
        rts

; FujiRealm for the Atari 5200 -- the Netstream handler's entry points, over
; an N2:TCP connection through the cart mailbox.
;
; On the 800 a serial IRQ fills a ring in the background. Here nothing
; arrives unless asked for, so a small state machine (ns_poll) keeps one
; mailbox transaction in flight: a queued WRITE first, else a READ of what the
; last STATUS said is waiting, else (at most once a frame) a STATUS. It runs
; from BytesAvail, from a full SendByte, and from the game's frame wait.
; Unread bytes simply wait in the FujiNet, so the 256-byte rings never drop
; anything. 8-bit ring indices: no 16-bit tearing to worry about.
;
; Entry points keep the 800 handler's conventions (the game calls them
; through the NETSTREAM_* names): Init A=0 on success; SendByte A=0 when
; queued, 1 when full; BytesAvail A = low, X = high; GetStatus A = error bits.
; All of them preserve the registers they do not return in.

NS_DEV          = $72           ; N2: (login uses N1:)
NS_CMD_OPEN     = $4F
NS_CMD_CLOSE    = $43
NS_CMD_READ     = $52
NS_CMD_WRITE    = $57
NS_CMD_STATUS   = $53
NS_READ_MAX     = 64            ; bounds one reply copy to ~0.9K cycles
NS_WRITE_MAX    = 128
NS_TMO_FRAMES   = 240           ; give up on a transaction after 4 s

; ---------------------------------------------------------------------------
; Init: A/X = the port byte-swapped (A high, X low), netstream_c_sp ($82)
; points at {baud lo, baud hi, flags, host lo, host hi}. Opens the socket.
ns_init
        sta ns_port_hi
        stx ns_port_lo
        sty ns_save_y
        lda #0
        sta a52_title_armed             ; leaving the title (crt0.asm)
        jsr ns_end_stream
        ldy #3
        lda (netstream_c_sp),y
        sta a52_ptr
        iny
        lda (netstream_c_sp),y
        sta a52_ptr+1
        lda netstream_c_sp
        clc
        adc #5
        sta netstream_c_sp
        bcc ns_init_spec
        inc netstream_c_sp+1
; "N2:TCP://" host ":" port "/" NUL
ns_init_spec
        ldx #0
ns_init_prefix
        lda ns_spec_prefix,x
        sta A52_NSSPEC,x
        inx
        cpx #NS_SPEC_PREFIX_LEN
        bne ns_init_prefix
        ldy #0
ns_init_host
        lda (a52_ptr),y
        beq ns_init_host_done
        sta A52_NSSPEC,x
        inx
        iny
        cpy #40
        bne ns_init_host
ns_init_host_done
        lda #':'
        sta A52_NSSPEC,x
        inx
        stx a52_t0
        jsr ns_port_digits              ; appends at A52_NSSPEC+a52_t0
        ldx a52_t0
        lda #'/'
        sta A52_NSSPEC,x
        inx
        lda #0
        sta A52_NSSPEC,x
; CLOSE first, even if we think it is shut: the FujiNet keeps a socket open
; across a console reset, when this RAM starts over.
        lda #1
        sta ns_open
        jsr ns_close_socket
        lda #NS_DEV
        sta fn_dev
        lda #NS_CMD_OPEN
        sta fn_cmd
        lda #2
        sta fn_npr
        lda #48
        sta fn_tmo
        jsr fn_begin
        lda #$0C                        ; read/write
        jsr fn_p8
        lda #0                          ; no translation
        jsr fn_p8
        ldx #0
ns_init_send
        lda A52_NSSPEC,x
        stx a52_t1
        pha
        jsr fn_txb
        ldx a52_t1
        inx
        pla
        bne ns_init_send
        jsr fn_go
        bne ns_init_fail
        lda #1
        sta ns_open
        lda #0
        ldy ns_save_y
        rts
ns_init_fail
        lda #1
        ldy ns_save_y
        rts

ns_spec_prefix
        dta c'N2:TCP://'
NS_SPEC_PREFIX_LEN = *-ns_spec_prefix

; Append ns_port_hi/lo in decimal at A52_NSSPEC+a52_t0, no leading zeros.
ns_port_digits
        lda ns_port_lo
        sta a52_cnt
        lda ns_port_hi
        sta a52_cnt+1
        lda #0
        sta a52_t2                      ; a digit has been written
        ldx #0
ns_port_place
        lda #0
        sta a52_t1                      ; this digit
ns_port_sub
        lda a52_cnt
        sec
        sbc ns_pow10_lo,x
        tay
        lda a52_cnt+1
        sbc ns_pow10_hi,x
        bcc ns_port_emit
        sta a52_cnt+1
        sty a52_cnt
        inc a52_t1
        bne ns_port_sub
ns_port_emit
        lda a52_t1
        ora a52_t2
        cpx #4
        beq ns_port_always
        cmp #0
        beq ns_port_next
ns_port_always
        lda a52_t1
        clc
        adc #'0'
        ldy a52_t0
        sta A52_NSSPEC,y
        inc a52_t0
        lda #1
        sta a52_t2
ns_port_next
        inx
        cpx #5
        bne ns_port_place
        rts

ns_pow10_lo
        dta <10000,<1000,<100,<10,<1
ns_pow10_hi
        dta >10000,>1000,>100,>10,>1

; ---------------------------------------------------------------------------
ns_begin_stream
        pha
        lda #1
        sta ns_active
        lda A52_RTCLOKL
        sec
        sbc #1
        sta ns_stat_clk                 ; let the first STATUS go at once
        pla
        rts

; End: finish what is in flight, close the socket, empty both rings. A byte
; left over from the bootstrap would otherwise lead the realtime connection
; ($BF before "RT3" makes the server treat it as a bootstrap).
ns_end_stream
        pha
        txa
        pha
        tya
        pha
        jsr ns_quiesce
        lda #0
        sta ns_active
        jsr ns_close_socket
        jsr ns_flush
        pla
        tay
        pla
        tax
        pla
        rts

ns_flush
        lda #0
        sta ns_rx_head
        sta ns_rx_tail
        sta ns_tx_head
        sta ns_tx_tail
        sta ns_wait_lo
        sta ns_wait_hi
        sta ns_state
        rts

ns_close_socket
        lda ns_open
        beq ns_close_done
        lda #NS_DEV
        sta fn_dev
        lda #NS_CMD_CLOSE
        sta fn_cmd
        lda #0
        sta fn_npr
        lda #20
        sta fn_tmo
        jsr fn_begin
        jsr fn_go
        lda #0
        sta ns_open
ns_close_done
        rts

; ---------------------------------------------------------------------------
; SendByte: queue A. A = 0 when queued, 1 when the ring is full.
ns_send_byte
        stx ns_save_x
        sty ns_save_y
        ldx ns_tx_head
        inx
        cpx ns_tx_tail
        beq ns_send_full
        ldx ns_tx_head
        sta A52_TXRING,x
        inc ns_tx_head
        lda #0
        clc
        bcc ns_send_out
ns_send_full
        jsr ns_poll
        lda #1
        sec
ns_send_out
        ldx ns_save_x
        ldy ns_save_y
        rts

; RecvByte: the next byte in A (0 with carry set when the ring is empty).
ns_recv_byte
        stx ns_save_x
        ldx ns_rx_tail
        cpx ns_rx_head
        beq ns_recv_empty
        lda A52_RXRING,x
        inc ns_rx_tail
        ldx ns_save_x
        clc
        rts
ns_recv_empty
        ldx ns_save_x
        lda #0
        sec
        rts

; BytesAvail: A = bytes in the ring, X = 0.
ns_bytes_avail
        sty ns_save_y
        jsr ns_poll
        lda ns_rx_head
        sec
        sbc ns_rx_tail
        ldx #0
        ldy ns_save_y
        rts

ns_get_status
ns_get_video_std
ns_get_final
        lda #0
        rts

; Called from the game's frame wait; keeps every register. Skips reply
; copies near the bottom of the frame so the game's early-VBlank work
; (PM update, display list switch) is not pushed late.
ns_frame_poll
        php
        sta ns_save_a
        stx ns_save_x
        sty ns_save_y
        lda ns_active
        beq ns_frame_poll_out
        lda VCOUNT
        cmp #112
        bcs ns_frame_poll_out
        jsr ns_poll
ns_frame_poll_out
        lda ns_save_a
        ldx ns_save_x
        ldy ns_save_y
        plp
        rts

; Finish any transaction in flight (before SIOV or a socket change).
ns_quiesce
        lda ns_state
        beq ns_quiesce_done
        jsr ns_poll_collect
        jmp ns_quiesce
ns_quiesce_done
        rts

; ---------------------------------------------------------------------------
; One step of the pump. Clobbers A, X, Y.
ns_poll
        lda ns_active
        beq ns_poll_done
        lda ns_state
        beq ns_poll_issue
        jsr ns_poll_collect
        lda ns_state
        bne ns_poll_done
ns_poll_issue
        lda ns_tx_head
        cmp ns_tx_tail
        beq ns_poll_no_write
        jmp ns_issue_write
ns_poll_no_write
        lda ns_wait_lo
        ora ns_wait_hi
        beq ns_poll_no_read
        jmp ns_issue_read
ns_poll_no_read
        lda A52_RTCLOKL
        cmp ns_stat_clk
        beq ns_poll_done
        sta ns_stat_clk
        jmp ns_issue_status
ns_poll_done
        rts

; If the transaction in flight has its reply, take it.
ns_poll_collect
        jsr fn_ready
        beq ns_collect
        lda A52_RTCLOKL
        sec
        sbc ns_t0
        cmp #NS_TMO_FRAMES
        bcc ns_collect_wait
        lda #$FF
        sta ns_err
        lda #0
        sta ns_state
        sta ns_wait_lo
        sta ns_wait_hi
ns_collect_wait
        rts
ns_collect
        lda ns_state
        ldx #0
        stx ns_state
        cmp #NS_CMD_STATUS
        beq ns_collect_status
        cmp #NS_CMD_READ
        beq ns_collect_read
        jsr fn_result                   ; WRITE: the bytes left at launch
        sta ns_err
        rts
ns_collect_status
        jsr fn_result
        sta ns_err
        bne ns_collect_status_none
        lda FN_REPLY+0
        sta ns_wait_lo
        lda FN_REPLY+1
        sta ns_wait_hi
        lda FN_REPLY+2
        sta ns_conn
        rts
ns_collect_status_none
        lda #0
        sta ns_wait_lo
        sta ns_wait_hi
        rts
ns_collect_read
        jsr fn_result
        sta ns_err
        bne ns_collect_status_none
        lda FN_RXLEN+1
        bne ns_collect_read_clip
        lda FN_RXLEN
        cmp ns_req
        bcc ns_collect_read_n
ns_collect_read_clip
        lda ns_req
ns_collect_read_n
        sta a52_t0                      ; bytes to take
        tay
        beq ns_collect_read_done
; ns_wait -= taken
        lda ns_wait_lo
        sec
        sbc a52_t0
        sta ns_wait_lo
        bcs ns_collect_read_copy
        dec ns_wait_hi
ns_collect_read_copy
        ldx ns_rx_head
        ldy #0
ns_collect_read_loop
        lda FN_REPLY,y
        sta A52_RXRING,x
        inx
        iny
        cpy a52_t0
        bne ns_collect_read_loop
        stx ns_rx_head
ns_collect_read_done
        rts

ns_issue_write
        lda ns_tx_head
        sec
        sbc ns_tx_tail
        cmp #NS_WRITE_MAX
        bcc ns_issue_write_n
        lda #NS_WRITE_MAX
ns_issue_write_n
        sta a52_t0
        lda #NS_CMD_WRITE
        jsr ns_cmd1
        lda a52_t0
        ldx #0
        jsr fn_p16
        ldx ns_tx_tail
ns_issue_write_loop
        lda A52_TXRING,x
        stx a52_t1
        jsr fn_txb
        ldx a52_t1
        inx
        dec a52_t0
        bne ns_issue_write_loop
        stx ns_tx_tail                  ; the cart has the bytes now
        lda #NS_CMD_WRITE
        jmp ns_launch

ns_issue_read
; min(waiting, ring free, NS_READ_MAX); free = 255 - used
        lda ns_rx_tail
        clc
        sbc ns_rx_head                  ; tail - head - 1 = free
        bne ns_issue_read_room
        rts
ns_issue_read_room
        cmp #NS_READ_MAX
        bcc ns_issue_read_free
        lda #NS_READ_MAX
ns_issue_read_free
        ldx ns_wait_hi
        bne ns_issue_read_n
        cmp ns_wait_lo
        bcc ns_issue_read_n
        lda ns_wait_lo
ns_issue_read_n
        sta ns_req
        lda #NS_CMD_READ
        jsr ns_cmd1
        lda ns_req
        ldx #0
        jsr fn_p16
        lda #NS_CMD_READ
        jmp ns_launch

ns_issue_status
        lda #NS_CMD_STATUS
        sta fn_cmd
        lda #NS_DEV
        sta fn_dev
        lda #2
        sta fn_npr
        jsr fn_begin
        lda #0
        jsr fn_p8
        lda #0
        jsr fn_p8
        lda #NS_CMD_STATUS
        jmp ns_launch

; Begin a one-parameter N2: command A.
ns_cmd1
        sta fn_cmd
        lda #NS_DEV
        sta fn_dev
        lda #1
        sta fn_npr
        jmp fn_begin

; Launch; ns_state = A (the command in flight).
ns_launch
        pha
        jsr fn_launch
        pla
        sta ns_state
        lda A52_RTCLOKL
        sta ns_t0
        rts

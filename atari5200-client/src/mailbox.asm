; FujiRealm for the Atari 5200 -- FujiNet cartridge mailbox primitives.
;
; The only code that touches the mailbox's hotspot pages ($B500-$B7FF);
; tools/checkrom.py fails the build if anything else does. The console
; cannot write to the cart, so every byte it sends rides in the address of a
; read: lda FN_REGSEL+register, lda FN_REGDATA+value, lda FN_TXDATA+byte.
;
; A transaction: fn_begin (device, command, parameter count; rewinds the TX
; stream), parameters (fn_p8/fn_p16: a size byte, then the value low byte
; first), payload (fn_txb), then fn_go or fn_launch + fn_ready. The reply sits
; at FN_REPLY until the next launch.

A52_MBX_START

; Register X = A. Clobbers Y.
fn_rw
        tay
        lda FN_REGSEL,x
        lda FN_REGDATA,y
        rts

; Append A to the TX stream. Clobbers Y.
fn_txb
        tay
        lda FN_TXDATA,y
        rts

; Start a command from fn_dev / fn_cmd / fn_npr. Clobbers A, X, Y.
fn_begin
        ldx #FN_REG_DEVICE
        lda fn_dev
        jsr fn_rw
        ldx #FN_REG_CMD
        lda fn_cmd
        jsr fn_rw
        ldx #FN_REG_NPARAM
        lda fn_npr
        jsr fn_rw
        ldx #FN_REG_DATA_RST
        lda #0
        jmp fn_rw

; Append a one-byte parameter (A). Clobbers Y.
fn_p8
        pha
        lda #1
        jsr fn_txb
        pla
        jmp fn_txb

; Append a two-byte parameter (A low, X high). Clobbers Y.
fn_p16
        stx fn_t0
        pha
        lda #2
        jsr fn_txb
        pla
        jsr fn_txb
        lda fn_t0
        jmp fn_txb

; Launch: SEQ = ACKSEQ+1, never 0. A local counter could repeat a SEQ the
; cart has already answered after a console reset; the cart's own echo
; cannot. Clobbers A, X, Y.
fn_launch
        lda FN_ACKSEQ
        clc
        adc #1
        bne fn_launch_seq
        lda #1
fn_launch_seq
        sta fn_seq
        ldx #FN_REG_SEQ
        jmp fn_rw

; Z set once the launched transaction has its reply. Clobbers A.
fn_ready
        lda FN_ACKSEQ
        cmp fn_seq
        rts

; A = 0 (Z set) if the finished transaction succeeded, else nonzero:
; the cart's error code, or $15 for a NAK.
fn_result
        lda FN_ERR
        bne fn_result_done
        lda FN_REPLYCMD
        cmp #FN_ACK
        beq fn_result_ok
        lda #$15
        rts
fn_result_ok
        lda #0
fn_result_done
        rts

; Launch and wait up to fn_tmo x 16 frames. A = 0 (Z set) on success,
; $FF on timeout, else as fn_result. Clobbers A, X, Y.
fn_go
        jsr fn_launch
        lda fn_tmo
        sta a52_t3
        lda A52_RTCLOKL
        sta fn_t0
fn_go_wait
        jsr fn_ready
        beq fn_go_done
        lda A52_RTCLOKL
        sec
        sbc fn_t0
        cmp #16
        bcc fn_go_wait
        lda A52_RTCLOKL
        sta fn_t0
        dec a52_t3
        bne fn_go_wait
        lda #$FF
        rts
fn_go_done
        jmp fn_result

; Hand the console back to CONFIG: stage and arm it, quiet the machine, clear
; RAM, and jump through the cart's stub, whose last read swaps CONFIG in
; under the BIOS's cold start. Returns only if the cart never arms.
fn_go_config
        ldx #FN_REG_CONFIG
        lda #FN_CONFIG_MAGIC
        jsr fn_rw
        lda #20                         ; ~5 s
        sta a52_t3
        lda A52_RTCLOKL
        sta fn_t0
fn_go_config_wait
        lda FN_ARMED
        bne fn_go_config_armed
        lda A52_RTCLOKL
        sec
        sbc fn_t0
        cmp #16
        bcc fn_go_config_wait
        lda A52_RTCLOKL
        sta fn_t0
        dec a52_t3
        bne fn_go_config_wait
        rts
fn_go_config_armed
        sei
        lda #0
        sta ANTIC_NMIEN
        sta ANTIC_NMIRES
        sta ANTIC_DMACTL
        sta GTIA_GRACTL
        sta POKEY_IRQEN
fn_go_config_vb
        lda ANTIC_VCOUNT
        cmp #124
        bcc fn_go_config_vb
; Clear the chips and all of RAM. No stack from here on.
        lda #0
        ldx #$1F
fn_go_config_gtia
        sta $C000,x
        dex
        bpl fn_go_config_gtia
        ldx #$0F
fn_go_config_pokey
        sta $E800,x
        dex
        bpl fn_go_config_pokey
        lda #$01
        sta a52_ptr+1
        lda #0
        sta a52_ptr
        tay
fn_go_config_page
        sta (a52_ptr),y
        iny
        bne fn_go_config_page
        inc a52_ptr+1
        ldx a52_ptr+1
        cpx #>A52_RAM_END
        bne fn_go_config_page
        tax
fn_go_config_zp
        sta $00,x
        inx
        bne fn_go_config_zp
        clc
        jmp FN_STUB

A52_MBX_END

; FujiRealm for the Atari 5200 -- memory map and hardware names.
;
; Included before atari8-client/fujirealm.asm, so everything here is an
; equate: names the shared source also defines (DMACTL, TRIG0, ...) are left
; to it, and everything else carries an A52_ or FN_ prefix.

; ---------------------------------------------------------------------------
; ROM: a flat 32K cartridge, $4000-$BFFF. The FujiNet cart lays its mailbox
; over $B000-$B7FF, so the image leaves that hole as $FF.
; ---------------------------------------------------------------------------
A52_ROM_START   = $4000
A52_MBX_HOLE    = $B000          ; $B000-$B7FF: the mailbox, never code or data
A52_FONT        = $B800          ; game font, 1K-aligned, just past the hole
A52_HIGH_ROM    = $BC00          ; $BC00-$BFDF: spare ROM after the font
A52_CLAIM       = $BFE0          ; "FUJI" claim + the BIOS cartridge header

; ---------------------------------------------------------------------------
; RAM: 16K, $0000-$3FFF.
; ---------------------------------------------------------------------------
; $00-$18     BIOS conventions the game's equates use: RTCLOK $01/$02 (low
;             byte $02), ATRACT $04, SDLST $05/$06, SDMCTL $07, PCOLR $08-$0B,
;             COLOR $0C-$10. The 5200 layer's own VBI owns RTCLOK.
; $80-$A2     the game's zero page (unchanged from the 800)
; $E0-$EF     the 5200 layer's zero page
; $0100       stack
; $0200-$021B interrupt vectors the BIOS dispatches through
; $0220-$02FF 5200 layer state
; $0300-$030B the DCB the game fills for SIOV (a52_siov reads it)
; $0340-$035F IOCB0/IOCB1 the game fills for CIOV (a52_ciov reads it)
; $0400       display lists, then the game's variable blocks (crt0 copies them)
; $0A00       tile2x2 copy targets (filled at runtime, never copied)
; $0B00/$0C00 network receive / transmit rings
; $0D00       network devicespec
; $1000/$1C00 WORLD / WORLD_PENDING terrain caches (page-aligned, 3K each)
; $2800/$2C00 the two 40x24 screens (one 4K block, as ANTIC needs)
; $3000-$33FF scratch: the 800's $8C00 buffers at the same offsets
; $3800-$3FFF Player/Missile RAM ($3800-$3AFF unused in single-line mode)

A52_RTCLOKH     = $01
A52_RTCLOKL     = $02
A52_POKMSK      = $00

A52_ZP          = $E0
a52_ptr         = $E0            ; general pointer (2)
a52_ptr2        = $E2            ; second pointer (2)
a52_t0          = $E4            ; scratch
a52_t1          = $E5
a52_t2          = $E6
a52_t3          = $E7
a52_cnt         = $E8            ; 16-bit counter (2)
a52_irq_save    = $EA            ; IRQ-only scratch
a52_vbi_save    = $EB            ; VBI-only scratch
A52_DLI_CHB     = $EC            ; the font the HUD DLI stores next

VIMIRQ          = $0200
VVBLKI          = $0202
VVBLKD          = $0204
VDSLST_5200     = $0206
VKYBDI          = $0208
VKYBDF          = $020A
VTRIGR          = $020C
VBRKOP          = $020E
A52_VEC_END     = $021C

; Stand-ins for the 800 OS and PIA bytes the game reads (fujirealm.asm maps
; KEY, SKSTAT, CONSOL, PORTA, ... onto these).
A52_KEY         = $0220          ; last key, as an 800 keyboard code; $FF none
A52_SKSTAT      = $0221          ; bit 2 low while a mapped key/button is held
A52_CONSOL      = $0222          ; bit 1 low while # (the 800's SELECT) is held
A52_PORTA       = $0223          ; stick as the 800's PORTA low nibble
A52_CHBAS       = $0224          ; written by the game, unused
A52_KEYDEL      = $0225          ; written by the game, unused
A52_GPRIOR      = $0226          ; written by the game, unused
A52_CRITIC      = $0227          ; written by the game, unused
A52_SKCTL       = $0228          ; written by the game, unused (crt0 owns SKCTL)
a52_keyhold     = $0229          ; frames until a held keypad key counts as up
a52_btn2_down   = $022A          ; top button state from the last VBI
a52_selhold     = $022B          ; frames until # counts as up
a52_keynum      = $022C          ; last keypad key number (0-15), for the 5200 code
a52_keynew      = $022D          ; set by the IRQ on each fresh keypad press
a52_title_armed = $022E          ; * on the title counts only after a release

; Network link state (nstrans.asm), $0230-$026F.
ns_state        = $0230          ; 0 idle, else the command in flight
ns_active       = $0231          ; 1 between Begin and End
ns_open         = $0232          ; 1 while N2: is open
ns_rx_head      = $0233          ; RX ring: written by the pump
ns_rx_tail      = $0234          ; RX ring: read by RecvByte
ns_tx_head      = $0235          ; TX ring: written by SendByte
ns_tx_tail      = $0236          ; TX ring: read by the pump
ns_wait_lo      = $0237          ; bytes the last STATUS said are waiting
ns_wait_hi      = $0238
ns_req          = $0239          ; bytes asked for by the READ in flight
ns_seq          = $023A          ; SEQ of the transaction in flight
ns_t0           = $023B          ; RTCLOK when it was launched
ns_stat_clk     = $023C          ; RTCLOK of the last idle STATUS
ns_port_lo      = $023D
ns_port_hi      = $023E
ns_conn         = $023F          ; STATUS "connected" byte
ns_err          = $0240          ; last error seen by the pump
ns_t1           = $0241          ; RTCLOK high byte at launch (timeouts)
ns_save_a       = $0242
ns_save_x       = $0243
ns_save_y       = $0244

; Mailbox call state (mailbox.asm).
fn_dev          = $0250
fn_cmd          = $0251
fn_npr          = $0252
fn_tmo          = $0253          ; timeout, frames/16 (16 = ~4 s)
fn_seq          = $0254
fn_t0           = $0255

; E: and on-screen keyboard state (ciov.asm), $0260-$027F.
e_row           = $0260          ; E: cursor row
e_col           = $0261          ; E: cursor column
osk_x           = $0262          ; OSK cursor column in the key grid
osk_y           = $0263          ; OSK cursor row
osk_len         = $0264          ; characters typed
osk_max         = $0265          ; buffer size from ICBLL (incl. EOL)
osk_stick       = $0266          ; stick latch (one step per push)
osk_fire        = $0267          ; button latches
osk_row0        = $0268          ; screen row of the typed text
osk_save_x      = $0269
osk_rep         = $026A          ; frames to the next stick repeat
osk_buf         = $0280          ; typed text, up to 38 characters ($0280-$02A7)

A52_DCB         = $0300
A52_IOCB        = $0340

A52_DL_RAM      = $0400          ; display lists (64 bytes, never across 1K)
A52_VARS_RAM    = $0440          ; the game's variable blocks, chained
A52_VARS_LIMIT  = $0A00
A52_TILE_RAM    = $0A00          ; tile2x2 tables, 4 x 52 bytes
A52_TILE_END    = $0AD0
A52_RXRING      = $0B00
A52_TXRING      = $0C00
A52_NSSPEC      = $0D00          ; "N2:TCP://host:port/" (64 bytes)

A52_WORLD       = $1000
A52_WORLD_PENDING = $1C00
A52_SCREEN      = $2800
A52_SCREEN_BACK = $2C00
A52_SCRATCH     = $3000
A52_PM_BASE     = $3800
A52_RAM_END     = $4000

; ---------------------------------------------------------------------------
; Hardware the 5200 layer uses that the game does not name.
; ---------------------------------------------------------------------------
GTIA_CONSOL     = $C01F          ; write $04: pots on, controller 1
GTIA_GRACTL     = $C01D
POKEY_POT0      = $E800
POKEY_POT1      = $E801
POKEY_KBCODE    = $E809
POKEY_POTGO     = $E80B
POKEY_IRQEN     = $E80E          ; write
POKEY_IRQST     = $E80E          ; read: 0 bits are pending
POKEY_SKCTL     = $E80F          ; write
POKEY_SKSTAT    = $E80F          ; read: bit 3 low = top button held
ANTIC_NMIRES    = $D40F
ANTIC_DMACTL    = $D400
ANTIC_CHACTL    = $D401
ANTIC_DLISTL    = $D402
ANTIC_DLISTH    = $D403
ANTIC_CHBASE    = $D409
ANTIC_VCOUNT    = $D40B
ANTIC_NMIEN     = $D40E

; ---------------------------------------------------------------------------
; FujiNet cartridge mailbox ($B000-$B7FF). The console can only read the
; cart: a register is set by reading REGSEL+n then REGDATA+v, and a TX byte
; is sent by reading TXDATA+b. Only lda/ldx/ldy abs or abs,x/y reach these
; pages, never a store or a read-modify-write, and only from mailbox.asm.
; ---------------------------------------------------------------------------
FN_REPLY        = $B000          ; reply bytes, valid until the next launch
FN_ACKSEQ       = $B400          ; = SEQ once the reply is complete
FN_STAT         = $B401
FN_ERR          = $B402          ; 0 ok, 1 no link, 2 timeout, 3 bad frame, 4 too big
FN_REPLYCMD     = $B403          ; $06 ACK, $15 NAK
FN_RXLEN        = $B404          ; reply length, low byte first
FN_MAGIC        = $B409          ; 'F','N' when a FujiNet cart is present
FN_ARMED        = $B41C          ; 1 once a hand-over is armed
FN_REGSEL       = $B500
FN_REGDATA      = $B600
FN_TXDATA       = $B700
FN_STUB         = $B5F0          ; JMP ($FFFC); reading $B5F2 swaps the image

FN_REG_DEVICE   = $00
FN_REG_CMD      = $01
FN_REG_NPARAM   = $02
FN_REG_DATA_RST = $05
FN_REG_SEQ      = $10
FN_REG_CONFIG   = $14
FN_CONFIG_MAGIC = $C5
FN_ACK          = $06

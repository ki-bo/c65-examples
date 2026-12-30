; Splits the screen into 80-column text at the top and a picture with 640 pixels
; per line and 16 colours below. The picture consists of four bitplanes. A raster
; interrupt switches the bitplanes on, and another one switches back to text.
;
; The VIC-III only takes over the new mode when a character row is complete. So the
; interrupts don't need any exact timing, they just have to come at some point
; during the last row before the split.
;
; The ROM's state is not saved anywhere, so the only way out is a reset.
;
; This file is all you need. Build it with
;
;   cl65 -t none -o mode-split.prg mode-split.s

        .setcpu "4510"

TOP          = 96               ; first pixel line of the picture, 12 rows of text
BOTTOM       = 200              ; first pixel line after the picture

; The first pixel line is raster line 51. Both interrupts come in the second line
; of a character row.
IRQ_PICTURE  = 51 + TOP - 7     ; in the last row of the text
IRQ_TEXT     = 51 + BOTTOM - 7  ; in the last row of the picture

colour  = $10                   ; base page, colour of the pixels to draw
line    = $11                   ; base page, half the pixel line

        .word   $2001           ; a PRG file starts with its load address
        .org    $2001           ; BASIC programs start here on the C65

; -----------------------------------------------------------------------------
; 10 BANK 0
; 20 SYS 8213
;
; Without the BANK 0, SYS would jump into the BASIC ROM, which is mapped to the
; same address.

line10: .word   line20          ; link to the next line
        .word   10
        .byte   $fe, $02, "0"   ; BANK 0
        .byte   0
line20: .word   basic_end
        .word   20
        .byte   $9e, "8213"     ; SYS 8213, the address of start
        .byte   0
basic_end:
        .word   0

; -----------------------------------------------------------------------------

start:
        .assert start = 8213, error, "SYS needs the address of start"

        sei

        ; With BANK 0, there is RAM at $fffa already, so the vectors can be set first.
        ; The NMI needs one as well, because RESTORE can trigger it at any time.
        lda     #<nmi
        sta     $fffa
        lda     #>nmi
        sta     $fffb
        lda     #<irq
        sta     $fffe
        lda     #>irq
        sta     $ffff

        ; BANK 0 also covers the I/O area with RAM, so no chip can be used until the
        ; mappings are removed. After that, the processor port decides what is
        ; visible, and it still has the C64 ROMs enabled. The CPU takes no interrupt
        ; between MAP and EOM, not even an NMI, so this is a safe place to switch
        ; the ROMs off.
        lda     #$00
        tax
        tay
        taz
        map
        lda     #$35            ; no C64 ROMs, just I/O at $d000
        sta     $01
        lda     #$00            ; no C65 ROM, and no colour RAM over the CIAs
        sta     $d030
        eom

        ; Disabling the interrupts of a CIA is not enough if one has just fired.
        ; The CIA holds the IRQ line until the register is read.
        lda     #$7f
        sta     $dc0d           ; disable all IRQ sources of CIA 1
        sta     $dd0d           ; disable all NMI sources of CIA 2
        lda     $dc0d           ; release the IRQ line

        ; Set up 80x25 text at $0800. The character ROM is visible to the VIC-III
        ; at $1000-$1fff, so there is no need for a custom font.
        lda     #$03
        tsb     $dd02           ; make the two video bank bits outputs
        tsb     $dd00           ; video bank at $0000-$3fff
        lda     #$26            ; screen at $0800, upper/lower case font at $1800
        sta     $d018
        lda     #$1b            ; display on, 25 rows, bit 8 of the raster line is 0
        sta     $d011
        lda     #$08            ; full width, no multicolour
        sta     $d016
        lda     #$c0            ; 80 columns, FAST mode (3.5 MHz), no bitplanes yet
        sta     $d031
        lda     #$00            ; sprites off
        sta     $d015
        lda     #$06            ; border and background in blue
        sta     $d020
        sta     $d021

        ; Clear the screen and fill the colour RAM with two DMA jobs. The write to
        ; $d700 starts a job, and the CPU stands still until it is done.
        lda     #$00            ; bank of the job list
        sta     $d702
        lda     #>fill_screen
        sta     $d701
        lda     #<fill_screen
        sta     $d700
        lda     #$00
        sta     $d702
        lda     #>fill_colours
        sta     $d701
        lda     #<fill_colours
        sta     $d700

        ldx     #0
copy:   lda     text,x
        beq     setup_planes    ; the text ends with a 0
        sta     $0800 + 5 * 80 + 2,x    ; line 5, column 2
        inx
        bra     copy

        ; Even planes are always in bank 0 and odd planes in bank 1. Each of them
        ; takes 16 KB.
setup_planes:
        lda     #$04            ; planes 0 and 1 at $4000 of their bank
        sta     $d033
        sta     $d034
        lda     #$08            ; planes 2 and 3 at $8000 of their bank
        sta     $d035
        sta     $d036
        lda     #$0f            ; show planes 0 to 3
        sta     $d032

        ; The planes give the colours 0 to 15, but these are the C64 colours that
        ; the text uses. This register inverts planes, and an unused plane counts
        ; as 0. Inverting plane 4 adds 16 to all colours of the picture.
        lda     #$10
        sta     $d03b

        ; Set the colours 16 to 31 to a gradient from blue to yellow.
        ldx     #15
palette:
        txa
        sta     $d110,x         ; red
        sta     $d210,x         ; green
        eor     #$0f
        sta     $d310,x         ; blue
        dex
        bpl     palette

        ; Draw the picture. The CPU can't see bank 1 without a mapping, but the
        ; VIC-III has a port for each plane at $d040-$d047. It only needs the
        ; column and the pixel line, and finds the right address by itself.
        ldy     #TOP
pixels: sty     $d03d           ; pixel line
        tya
        lsr
        sta     line
        ldx     #0
column: stx     $d03c           ; column, 8 pixels wide

        ; The colour is column * 2 EOR line / 2. This is for the left four pixels
        ; of the byte, and bit 0 is inverted for the right four.
        txa
        asl
        eor     line
        sta     colour

        ; Every plane gets one bit of the colour.
        lda     #$0f
        bbr0    colour, plane0
        lda     #$f0
plane0: sta     $d040
        lda     #$00
        bbr1    colour, plane1
        lda     #$ff
plane1: sta     $d041
        lda     #$00
        bbr2    colour, plane2
        lda     #$ff
plane2: sta     $d042
        lda     #$00
        bbr3    colour, plane3
        lda     #$ff
plane3: sta     $d043

        inx
        cpx     #80
        bne     column
        iny
        cpy     #BOTTOM
        bne     pixels

        lda     #IRQ_PICTURE
        sta     $d012           ; raster line of the first interrupt
        lda     #$0f            ; clear old interrupt flags of the VIC-III
        sta     $d019
        lda     #$01            ; enable the raster interrupt only
        sta     $d01a
        cli

forever:
        bra     forever

; -----------------------------------------------------------------------------
; Both interrupts use this handler. The raster line tells which one it is.

irq:    pha
        lda     $d012
        cmp     #IRQ_TEXT
        bcs     text_mode

        lda     #$d0            ; 80 columns, FAST mode, bitplanes on
        sta     $d031
        lda     #IRQ_TEXT       ; raster line of the next interrupt
        sta     $d012
        bra     done

text_mode:
        lda     #$c0            ; 80 columns, FAST mode, bitplanes off
        sta     $d031
        lda     #IRQ_PICTURE
        sta     $d012

done:   lda     #$01            ; acknowledge the interrupt
        sta     $d019
        pla
        rti

nmi:    rti

; -----------------------------------------------------------------------------
; The job lists for the DMAgic. There are two versions of this chip, and the
; older one doesn't know the last three bytes. It just ignores them, so these
; lists work on every C65 as long as they are not chained.

fill_screen:
        .byte   $03             ; fill
        .word   2000            ; number of bytes
        .word   $20             ; fill with spaces
        .byte   $00             ; source bank, not used by a fill
        .word   $0800           ; destination
        .byte   $00             ; destination bank
        .byte   $00             ; no special options
        .word   0               ; no modulo

fill_colours:
        .byte   $03             ; fill
        .word   2000
        .word   $01             ; fill with white
        .byte   $00
        .word   $f800           ; the colour RAM is at the end of bank 1
        .byte   $01
        .byte   $00
        .word   0

text:   .byte   "THE TEXT UP HERE HAS 80 COLUMNS, AND THE PICTURE BELOW HAS 640 X 104 PIXELS", 0

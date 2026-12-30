; Draws a red box by switching the background colour in the middle of each line.
; The edges are only straight if this happens in the same cycle of every line and
; every frame, which a normal raster interrupt can't do. It has to wait until the
; current instruction of the main program is done, so it starts a few cycles
; early or late each time. This program shows how to get rid of this jitter.
;
; The cycle counts are for FAST mode, and for lines that show 40 columns and no
; sprites. The CPU gets 141 cycles in each of these lines. This has only been
; tried on PAL so far.
;
; The ROM's state is not saved anywhere, so the only way out is a reset.
;
; This file is all you need. Build it with
;
;   cl65 -t none -o stable-raster.prg stable-raster.s

        .setcpu "4510"

IRQ_LINE   = 165                ; the box starts a few lines later
BOX_HEIGHT = 40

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

        ; Set up 40x25 text at $0800. The character ROM is visible to the VIC-III
        ; at $1000-$1fff, so there is no need for a custom font.
        lda     #$03
        tsb     $dd02           ; make the two video bank bits outputs
        tsb     $dd00           ; video bank at $0000-$3fff
        lda     #$26            ; screen at $0800, upper/lower case font at $1800
        sta     $d018
        lda     #$1b            ; display on, 25 rows, bit 8 of the raster line is 0
        sta     $d011
        lda     #$08            ; 40 columns wide, no multicolour
        sta     $d016
        lda     #$40            ; FAST mode (3.5 MHz), no 80 columns, no bitplanes
        sta     $d031
        lda     #$00            ; sprites off, as they would take CPU cycles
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
        beq     setup_irq       ; the text ends with a 0
        sta     $0800 + 12 * 40 + 13,x  ; line 12, column 13
        inx
        bra     copy

setup_irq:
        lda     #IRQ_LINE
        sta     $d012           ; raster line of the interrupt
        lda     #$0f            ; clear old interrupt flags of the VIC-III
        sta     $d019
        lda     #$01            ; enable the raster interrupt only
        sta     $d01a
        cli

        ; These instructions take between 1 and 5 cycles, so the interrupt comes
        ; at a different point of the loop each time.
spin:   inc     $0826           ; column 38 of the first line
        inx
        stx     $0827           ; column 39
        bra     spin

; -----------------------------------------------------------------------------
; The first interrupt comes somewhere in the main program, so its timing can't be
; trusted. It only requests another one for the next line, and waits for that in
; a loop that does nothing but branch to itself.
;
; Checking the line instead of using two vectors would be dangerous here. If the
; first interrupt is ever late by a whole line, it would be taken for the second.

irq:    pha
        phx
        phy
        lda     #$01            ; acknowledge the interrupt
        sta     $d019
        lda     #IRQ_LINE + 1
        sta     $d012
        lda     #<irq2
        sta     $fffe
        lda     #>irq2
        sta     $ffff
        cli                     ; allow the next interrupt inside of this one
wait:   bra     wait

; -----------------------------------------------------------------------------
; The BRA takes 2 cycles, so the second interrupt is at most one cycle late. As
; $d012 always changes in the same cycle of a line, it can tell the two cases
; apart. The delay loop ends just when $d012 changes. If the CMP still sees the
; old line, the code is early and has to wait for one more cycle.
;
; A branch takes 2 cycles on this CPU, no matter if it is taken or not. A NOP
; takes 1 cycle, and a loop of DEY and BNE takes 3 cycles per round.

irq2:   lda     $d012
        ldy     #41
delay:  dey
        bne     delay
        cmp     $d012           ; still the same line?
        bne     stable
        nop
stable:

; -----------------------------------------------------------------------------
; From here on, the timing is always the same. Every round of the loop has to take
; 141 cycles, which is exactly one line.

        ldx     #BOX_HEIGHT
        ldy     #19             ; move on to the left edge of the box
edge:   dey
        bne     edge
        nop
        nop

line:   lda     #$02            ; background in red
        sta     $d021
        ldy     #7              ; width of the box
box:    dey
        bne     box
        nop
        lda     #$06            ; background in blue
        sta     $d021
        ldy     #33             ; rest of the line
rest:   dey
        bne     rest
        nop
        dex
        bne     line

        lda     #$01            ; acknowledge the interrupt
        sta     $d019
        lda     #IRQ_LINE       ; back to the first interrupt for the next frame
        sta     $d012
        lda     #<irq
        sta     $fffe
        lda     #>irq
        sta     $ffff

        pla                     ; drop the flags and the return address of the
        pla                     ; second interrupt, as there is no need to go back
        pla                     ; to the wait loop
        ply
        plx
        pla
        rti

nmi:    rti

; -----------------------------------------------------------------------------
; The job lists for the DMAgic. There are two versions of this chip, and the
; older one doesn't know the last three bytes. It just ignores them, so these
; lists work on every C65 as long as they are not chained.

fill_screen:
        .byte   $03             ; fill
        .word   1000            ; number of bytes
        .word   $20             ; fill with spaces
        .byte   $00             ; source bank, not used by a fill
        .word   $0800           ; destination
        .byte   $00             ; destination bank
        .byte   $00             ; no special options
        .word   0               ; no modulo

fill_colours:
        .byte   $03             ; fill
        .word   1000
        .word   $01             ; fill with white
        .byte   $00
        .word   $f800           ; the colour RAM is at the end of bank 1
        .byte   $01
        .byte   $00
        .word   0

text:   .byte   "STABLE RASTER", 0

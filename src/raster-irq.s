; Moves a red bar up and down behind the text with two raster interrupts per
; frame. The first one switches to red at the top of the bar. The second one
; switches back to blue at its end and then moves the bar for the next frame.
; Both use the same handler, which looks at the raster line to tell them apart.
; Meanwhile, the main program keeps two characters spinning in the upper right
; corner.
;
; The ROM's state is not saved anywhere, so the only way out is a reset.
;
; This file is all you need. Build it with
;
;   cl65 -t none -o raster-irq.prg raster-irq.s

        .setcpu "4510"

BAR_HEIGHT = 16
BAR_FIRST  = 60                 ; the bar moves between these two raster lines
BAR_LAST   = 220

bar     = $10                   ; base page, raster line where the bar starts
bar_end = $11                   ; base page, first raster line after the bar
step    = $12                   ; base page, 1 when moving down and -1 when up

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
        beq     setup_irq       ; the text ends with a 0
        sta     $0800 + 12 * 40 + 12,x  ; line 12, column 12
        inx
        bra     copy

setup_irq:
        lda     #BAR_FIRST
        sta     bar
        sta     $d012           ; raster line of the first interrupt
        lda     #BAR_FIRST + BAR_HEIGHT
        sta     bar_end
        lda     #1
        sta     step
        lda     #$0f            ; clear old interrupt flags of the VIC-III
        sta     $d019
        lda     #$01            ; enable the raster interrupt only
        sta     $d01a

        ; The main program uses Z and has its base page on the screen. This only
        ; works as long as the interrupts restore both of them.
        lda     #$08
        tab                     ; base page at $0800
        cli
spin:   inc     $26             ; this is $0826, column 38 of the first line
        inz
        stz     $27             ; column 39
        bra     spin

; -----------------------------------------------------------------------------
; This is called at the top and at the end of the bar.
;
; On the VIC-III, the raster line in $d012 changes at the right end of a line,
; when the beam is already behind the right border. The interrupt comes at that
; moment. The colours have to change right away, while the beam is still on its
; way back to the left, so that the next line has the new colour from its first
; pixel on. Saving all registers first takes too long, and the old colour would
; still be visible at the left end.
;
; The base page can be anywhere now, so bar_end needs its absolute address.

irq:    pha
        lda     $d012
        cmp     a:bar_end
        bcs     end_of_bar

        lda     #$02            ; border and background in red
        sta     $d020
        sta     $d021
        lda     #$01            ; acknowledge, or the same interrupt comes again
        sta     $d019
        lda     a:bar_end       ; raster line of the next interrupt
        sta     $d012
        pla                     ; only A was used, so nothing else to restore
        rti                     ; also restores the flags

; -----------------------------------------------------------------------------
; There is a lot of time now, enough to save all registers and to set the base
; page to $0000. move_bar can then use whatever it wants. The decimal flag has to
; be cleared as well, because an interrupt doesn't do that.

end_of_bar:
        lda     #$06            ; border and background in blue
        sta     $d020
        sta     $d021

        phx
        phy
        phz
        tba                     ; there is no instruction to push B directly
        pha
        lda     #$00
        tab
        cld

        lda     #$01            ; acknowledge
        sta     $d019

        jsr     move_bar

        lda     bar             ; the beam is below this line already, so the
        sta     $d012           ; next interrupt comes in the next frame

        pla
        tab
        plz
        ply
        plx
        pla
        rti                     ; also restores the flags

; -----------------------------------------------------------------------------
; Moves the bar by one line and turns around at both ends.

move_bar:
        lda     bar
        clc
        adc     step
        sta     bar
        cmp     #BAR_FIRST
        beq     turn
        cmp     #BAR_LAST
        bne     moved
turn:   lda     step
        neg
        sta     step
moved:  lda     bar
        clc
        adc     #BAR_HEIGHT
        sta     bar_end
        rts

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

text:   .byte   "RASTER INTERRUPT", 0

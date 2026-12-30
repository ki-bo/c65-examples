; Counts seconds with a CIA timer that triggers 100 interrupts per second. The
; background is white while the interrupt handler is running, which gives two short
; streaks on the screen. They slowly wander through the picture, because the timer
; knows nothing about the raster beam and doesn't run at a multiple of the frame
; rate.
;
; The ROM's state is not saved anywhere, so the only way out is a reset.
;
; This file is all you need. Build it with
;
;   cl65 -t none -o cia-timer.prg cia-timer.s

        .setcpu "4510"

; The timers run at 1013393 Hz (PAL). An underflow happens every latch value + 1 
; ticks, so 10134 ticks are 1/100 of a second.
RATE     = 100                  ; interrupts per second
LATCH    = 10134 - 1

SECONDS  = $0800 + 12 * 40 + 12 ; four digits in line 12, column 12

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

        lda     #$00            ; disable all interrupts of the VIC-III
        sta     $d01a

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
        lda     #$1b            ; display on, 25 rows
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
        beq     setup_timer     ; the text ends with a 0
        sta     $0800 + 12 * 40 + 12,x  ; line 12, column 12
        inx
        bra     copy

setup_timer:
        lda     #<LATCH
        sta     $dc04
        lda     #>LATCH
        sta     $dc05
        lda     #$11            ; load the latch and start timer A, continuous mode
        sta     $dc0e
        lda     #$81            ; enable the interrupt of timer A
        sta     $dc0d
        cli

forever:
        bra     forever

; -----------------------------------------------------------------------------
; This is called 100 times per second. The timer reloads itself, so the handler
; doesn't have to set it again, and the time it takes doesn't add up.

irq:    pha
        phx
        lda     #$01            ; background in white
        sta     $d021

        ; Reading the register acknowledges the interrupt. Without it, the same
        ; interrupt would come again right after the RTI.
        lda     $dc0d

        dec     ticks
        bne     done
        lda     #RATE
        sta     ticks

        ; A second is over. Count up the digits right on the screen, starting with
        ; the last one, and go on to the next one as long as there is a carry.
        ldx     #3
digit:  inc     SECONDS,x
        lda     SECONDS,x
        cmp     #'9' + 1
        bne     done
        lda     #'0'
        sta     SECONDS,x
        dex
        bpl     digit

done:   lda     #$06            ; background back to blue
        sta     $d021
        plx
        pla
        rti

ticks:  .byte   RATE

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

text:   .byte   "0000 SECONDS", 0

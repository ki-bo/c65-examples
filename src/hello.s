; Prints a line of text in the middle of the screen. The program takes the machine
; over from the ROM, so there is no CHROUT to call. The text is just copied into
; screen memory, which needs screen codes instead of PETSCII.
;
; The ROM's state is not saved anywhere, so the only way out is a reset.
;
; This file is all you need. Build it with
;
;   cl65 -t none -o hello.prg hello.s

        .setcpu "4510"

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

        ; SEI doesn't stop an NMI, and RESTORE can trigger one at any time, so it
        ; needs a vector. With BANK 0, there is RAM at $fffa already.
        lda     #<nmi
        sta     $fffa
        lda     #>nmi
        sta     $fffb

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

        lda     #$7f            ; disable all NMI sources of CIA 2
        sta     $dd0d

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
        beq     forever         ; the text ends with a 0
        sta     $0800 + 12 * 40 + 11,x  ; line 12, column 11
        inx
        bra     copy

forever:
        bra     forever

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

text:   .byte   "HELLO, C65 WORLD!", 0

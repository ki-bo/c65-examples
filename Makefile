# Every .s file in src/ is a complete program that you can also build on its own
# with cl65. A plain "make" builds all of them into build/, and "make disk" also
# puts them on a D81 image. Use "make run-hello" to build src/hello.s and start it
# on the C65, which works the same way for all other programs.
#
# You need ca65 and ld65 from the cc65 package. The disk image is written with c1541 from
# VICE, and the run targets use the c65 command line tool that comes with the C65
# core for the MEGA65.

CA65     = ca65
LD65     = ld65
C1541    = c1541
C65      = c65

PROGRAMS = $(patsubst src/%.s,%,$(wildcard src/*.s))
PRGS     = $(PROGRAMS:%=build/%.prg)
DISK     = build/examples.d81

all: $(PRGS)

disk: $(DISK)

build/%.prg: src/%.s | build
	$(CA65) -l build/$*.lst -o build/$*.o $<
	$(LD65) -t none -o $@ build/$*.o

# The programs never return to BASIC, so the next one can only start after a reset.
run-%: build/%.prg
	$(C65) run --reset $<

$(DISK): $(PRGS)
	$(C1541) -format "c65 examples,65" d81 $@ \
		$(foreach p,$(PROGRAMS),-write build/$(p).prg $(p))

build:
	mkdir -p $@

clean:
	rm -rf build

.PHONY: all disk clean
.SECONDARY:

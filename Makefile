SPEC   ?= spec/example.yaml
SEED   ?= 1
CYCLES ?= 20000
VFLAGS  = --binary --timing -CFLAGS -fcoroutines -Wall -Wno-UNUSEDSIGNAL -Wno-DECLFILENAME
RTL     = out/demo_regs.sv
PKG     = out/demo_regs_map_pkg.sv

gen:
	ruby gen/regblock_gen.rb $(SPEC) out

lint: gen
	verilator --lint-only -Wall -Wno-UNUSEDSIGNAL $(RTL)

sim: gen
	verilator $(VFLAGS) -Mdir build --top-module tb_regs $(RTL) tb/tb_regs.sv -o simv
	./build/simv

rand: gen
	verilator $(VFLAGS) -Mdir build/rand --top-module tb_rand $(RTL) $(PKG) tb/tb_rand.sv -o simv
	./build/rand/simv +seed=$(SEED) +cycles=$(CYCLES)

hdr: gen
	mkdir -p build
	gcc -std=c99 -Wall -Wextra -Iout tb/hdr_test.c -o build/hdr_test
	./build/hdr_test

test: sim rand hdr

clean:
	rm -rf build obj_dir

.PHONY: gen lint sim rand hdr test clean mutate formal regress

mutate: gen
	ruby tools/mutate.rb

formal: gen
	cd formal && sby -f regs.sby bmc prove cover

SEEDS ?= 100

regress: rand
	perl tools/regress.pl --seeds $(SEEDS) --cycles $(CYCLES)

SPEC ?= spec/example.yaml
VFLAGS = --binary --timing -CFLAGS -fcoroutines -Wall -Wno-UNUSEDSIGNAL -Wno-DECLFILENAME

gen:
	ruby gen/regblock_gen.rb $(SPEC) out

lint: gen
	verilator --lint-only -Wall -Wno-UNUSEDSIGNAL out/*.sv

sim: gen
	verilator $(VFLAGS) -Mdir build --top-module tb_regs out/*.sv tb/tb_regs.sv -o simv
	./build/simv

hdr: gen
	mkdir -p build
	gcc -std=c99 -Wall -Wextra -Iout tb/hdr_test.c -o build/hdr_test
	./build/hdr_test

test: sim hdr

clean:
	rm -rf build obj_dir

.PHONY: gen lint sim hdr test clean

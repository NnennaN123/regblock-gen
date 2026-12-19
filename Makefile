SPEC ?= spec/example.yaml
VFLAGS = --binary --timing -CFLAGS -fcoroutines -Wall -Wno-UNUSEDSIGNAL -Wno-DECLFILENAME

gen:
	ruby gen/regblock_gen.rb $(SPEC) out

lint: gen
	verilator --lint-only -Wall -Wno-UNUSEDSIGNAL out/*.sv

sim: gen
	verilator $(VFLAGS) -Mdir build --top-module tb_regs out/*.sv tb/tb_regs.sv -o simv
	./build/simv

clean:
	rm -rf build obj_dir

.PHONY: gen lint sim clean

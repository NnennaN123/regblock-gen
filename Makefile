SPEC ?= spec/example.yaml

gen:
	ruby gen/regblock_gen.rb $(SPEC) out

lint: gen
	verilator --lint-only -Wall -Wno-UNUSEDSIGNAL out/*.sv

.PHONY: gen lint

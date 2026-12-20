# regblock-gen

Generate a memory-mapped register block from one YAML file, then check it four different ways.

From a single spec, the generator writes SystemVerilog RTL, a C header for firmware, a register map in markdown, and a small data package for the testbenches. The rest of the repo verifies the generated RTL with a directed test, a constrained-random test against an independent reference model, bug injection (mutation analysis), formal verification, and a multi-seed regression runner.

## Results

| Check | Result |
|---|---|
| Directed testbench | 26 of 26 checks pass |
| C header test (firmware's view) | 10 of 10 checks pass |
| Random test, one seed | 120,000 checks in 20,000 cycles |
| Regression | 100 seeds, 12,000,000 checks, 18,213 set/clear collisions hit, 0 failures |
| Bug injection (9 planted bugs) | directed test caught 5, random test caught 9, formal caught 9 |
| Formal | bounded check to depth 20 passes, k-induction proof passes, 3 cover points reached |

The bug injection table is in [docs/MUTATION.md](docs/MUTATION.md), the regression report is in [docs/REGRESSION.md](docs/REGRESSION.md), and a formal counterexample trace is in `docs/traces/`.

## What the spec looks like

```yaml
block: demo_regs
data_width: 32
addr_width: 8
registers:
  - name: INTR
    offset: 0x0C
    desc: Interrupt status
    fields:
      - {name: done, bits: [0, 0], access: W1C, reset: 0, desc: "Operation done. Hardware sets, write 1 to clear"}
```

Each register has a `name`, an `offset`, and a list of `fields`. Each field has `name`, `bits` as `[high, low]`, `access`, `reset` and `desc`. Put quotes around any `desc` that contains a comma.

| Access | Behavior |
|---|---|
| RW | Software reads and writes it. The value drives an output pin. |
| RO | Software reads a hardware input. Writes are ignored. |
| W1C | Hardware sets the bit. Software clears it by writing 1. If hardware sets it in the same cycle as a clear, the set wins. |

Bits with no field read 0 and ignore writes. An address with no register reads 0. Reset is asynchronous and active low (`rst_n`).

The generator rejects a bad spec with a clear message: overlapping fields, bits out of range, duplicate or oversized offsets, unknown access types, and unknown field keys.

## What it generates

| File | What it is |
|---|---|
| `out/demo_regs.sv` | The register block RTL |
| `out/demo_regs.h` | C header with `OFFSET`, `LSB`, `MASK` and `RESET` macros per field |
| `out/REGMAP.md` | Register map for documentation, with reserved bits shown |
| `out/demo_regs_map_pkg.sv` | Field data (offsets, bit ranges, access, reset) for the testbenches |

## Quick start

Tools used: Ruby, Verilator 5.x (tested with 5.054), gcc, make, Perl, Yosys, Z3 and SymbiYosys. On Ubuntu or WSL:

```bash
sudo apt install -y ruby gcc make perl yosys z3
pip install verilator --break-system-packages
git clone https://github.com/YosysHQ/sby.git ~/tools/sby
cd ~/tools/sby && make install PREFIX=$HOME/.local
```

Then, from this repo:

```bash
make gen       # generate RTL, header and register map from spec/example.yaml
make lint      # lint the generated RTL
make test      # directed test, random test and C header test
make formal    # bounded check, k-induction proof and cover checks
make mutate    # plant 9 bugs one at a time and see what catches each
make regress   # run the random test over 100 seeds in parallel
```

Useful options:

```bash
make rand SEED=5 CYCLES=50000     # one random run with a chosen seed
make regress SEEDS=20             # a shorter regression
make gen
# Notes

Design decisions, problems I ran into, and things to know before changing the code.

## Design decisions

**One spec drives everything.** The RTL, the C header and the register map all come from the same YAML file, so firmware and hardware cannot disagree about where a field lives.

**The reference model is independent of the generator.** The spec supplies only data (offsets, bit ranges, access types, resets). The behavior in `tb/tb_rand.sv` is written by hand. If the model reused the generator's templates, a template bug would appear in both and no test would catch it. The same rule applies to the formal properties.

**Inputs change on the falling edge.** The testbenches drive inputs on the negative clock edge while the block samples on the positive edge. This avoids races between the testbench and the block.

**Checks use `!==`.** This catches X and Z values that `!=` would treat as unknown and pass.

**Set wins over clear for W1C.** If hardware sets a bit in the same cycle that software writes 1 to clear it, the bit stays set. Otherwise an event could be lost.

**Every check was seen failing.** A check is only trustworthy if it has caught a planted bug. Each milestone has a break-it step, and `tools/mutate.rb` automates it for nine bugs.

**Seeds are recorded.** The random test prints its seed and counters, so any failing run can be repeated exactly.

## Problems I ran into

- **A comma in a YAML description silently cut the text.** An unquoted `desc` inside `{...}` was split at the comma and the rest was parsed as a new key. The generator now rejects unknown field keys, and long descriptions are quoted.
- **The read mux treated "not RW" as an input.** W1C fields are not RW, so the first version read a nonexistent input for them. Lint caught it. The fix was to test for `RO` explicitly.
- **The generator ran into `$past` rules in formal.** `$past` is only allowed inside clocked blocks, so the "previous reset" value is kept in its own register.
- **Boolector crashed with SymbiYosys** on the Ubuntu package, so the config uses Z3.
- **Empty files from unsaved editor tabs.** Several files were 0 bytes because they were never saved. Turn on autosave.
- **Stray text in pasted code** (a heading and the word `systemverilog`) caused syntax errors. Copy only the code.

## Things to know

- `make sim`, `make rand` and `make test` regenerate `out/demo_regs.sv`. If you plant a bug by hand, build with Verilator directly, then run `make gen` to restore the design. Never commit a planted bug. `git status` should show `out/demo_regs.sv` unmodified.
- Verilator needs `--binary --timing` plus `-CFLAGS -fcoroutines`. The Makefile sets this.
- `-Wall` warnings are fatal in the Makefile flags, so a missing newline at the end of a file fails the build.
- `sby` creates run folders under `formal/` (`regs_bmc`, `regs_prove`, `regs_cover`, `regs`). They are in `.gitignore`.
- `logs/` and `build/` are generated and ignored.

## Adding a new access type

1. Add it to `VALID_ACCESS` in `gen/regblock_gen.rb` and decide its ports and register logic.
2. Update the read mux, the `REGMAP.md` legend and the package constants.
3. Extend `tb/tb_rand.sv` with the model behavior, and add directed tests.
4. Add formal properties, and at least one planted bug in `tools/mutate.rb` that the new tests must catch.

## Known gaps

- The wiring in `tb/tb_rand.sv` uses field order for this spec (for example `hw_in[2]` is `busy`). A different spec needs its own wiring.
- Only nine bugs are planted, and I chose them. A different set could find gaps these did not.
- The regression runs only the random test. The directed test, formal and mutation checks run separately with `make test`, `make formal` and `make mutate`.
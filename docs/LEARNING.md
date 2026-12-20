# Learning outcomes: Spec-driven register block generator

## The project in one sentence
(write this at the end)

## Milestone log
Each entry: what I built and  why it matters.

### M1: Spec and generator
- Built: a Ruby script that reads a YAML register spec and writes SystemVerilog.
- Why: one spec drives the RTL, so the pieces can't drift apart.
- Interview line: 

### M2: Directed testbench
- Built: a self-checking SystemVerilog testbench with read/write tasks, checks, and a timeout.
- Why: drive on negedge to avoid races, compare with !== to catch X values, exit nonzero on failure.
- Limitation: expected values are hand-written for this spec. M5 replaces them with a model.
- Interview line: For the second milestone I wrote a testbench that acts like a bus master, the way firmware or a CPU would access registers. It writes and reads each address, compares every result to what the spec says should happen, and prints pass or fail on its own. I did this because the register block is generated, so a bug in my generator would produce a wrong block that still looks fine. The testbench is the independent check. When a check fails, I trace back from the failing register to find where the block and the spec disagree.

### M3: W1C register fields
- Built: A new kind of register field. The spec can now describe a field that hardware sets and software clears by writing a 1 to it. I added an interrupt status register with two of these bits (done and err), and the rest of the bits in that register are reserved.
- Why: Interrupt and status flags work this way in real chips, and it's easy to get wrong. Writing 0 must not clear a bit, writing 1 to a different bit must not clear it, and if hardware sets a bit in the same cycle software clears it, the new event can't be lost. I also made the generator reject bad specs (overlapping fields, bits out of range, duplicate addresses), because catching a bad spec early is cheaper than debugging a broken block in simulation.
- Limitation: The expected values in my tests are still hand-written, so they only cover this one spec. Also, "set wins over clear" is a design choice I made, not something the spec forces, so I would need to confirm it matches what the real firmware expects. M5 adds a reference model.
- Interview line: For the third milestone I added W1C fields, which are status bits that hardware sets and software clears by writing a 1. They show up in interrupt registers, and the tricky part is the corner cases: writing a 0 shouldn't clear anything, writing a 1 to a neighbor bit shouldn't clear this one, and if a new event arrives in the same cycle as a clear, the event can't be lost. I wrote directed tests for each case, then planted three bugs in the generated block to confirm the tests catch them. They did.


### M4: One spec, three outputs
- Built: The same spec file now produces three outputs: the RTL for the chip, a C header for firmware, and a register map table for people to read. I also wrote a small C program that uses the header the way a driver would and checks the values.
- Why: A register map is a contract between the hardware and software teams. If the firmware thinks a field is in one place and the RTL puts it somewhere else, the chip is broken even though both sides look fine on their own. Generating everything from one spec removes that kind of mismatch.
- Limitation: This only holds if the generator itself is correct. The header test uses values I worked out by hand, so it only covers this one spec. A stronger check would compare the header's offsets and masks against the RTL automatically.
- Interview line: For the fourth milestone, I made my generator produce a C header and a register table from the same spec as the RTL. That way firmware and hardware can't disagree about where a field lives. I also wrote a small C program that uses the header the way a driver would to check it. During this, a problem I ran into was a comma in a description silently cut the text in half, because YAML read it as a new key. So I made the generator reject any key it doesn't recognize.


### M5: Random testing with a reference model
- Built: A random testbench that drives random reads, writes, hardware events and resets into the RTL and into a reference model, and compares every output each cycle. The model's rules are hand-written from the spec, and only the field table (offsets, bits, access types, resets) is generated.
- Why: Directed tests only cover cases I thought of. Random stimulus finds the rest, but it needs the model to say what the right answer is. I kept the model separate from the generator so a generator bug can't hide in both. A seed makes any run repeatable, and counters show the hard cases were actually hit (187 set-and-clear collisions in the first run).
- Result: I planted two bugs that passed all 26 directed checks: CTRL.mode written from the wrong bits, and SCRATCH answering at a second address. The random test caught both within about 50 cycles.
- Limitation: The model reads offsets and bit positions from the same spec parse as the RTL, so a bug in the spec reader would affect both. The port wiring in the testbench is hand-written for this spec. I also don't measure coverage yet, so I can't say what the random test missed.
- Interview line: For the fifth milestone I wrote a random testbench with a reference model. It sends random reads, writes and hardware events into my register block and into a simple model of the spec, and compares them every cycle. I tested it by planting two bugs my directed tests passed, and it caught both within about 50 cycles.


### M6: Automated bug injection
- Built: A Ruby script that plants nine bugs one at a time in a copy of the generated RTL, runs both testbenches on each copy, and writes a table of which test caught which bug (docs/MUTATION.md).
- Why: A passing testbench only means something if it can fail. This measures how strong my tests are. The script also guards itself: every mutation must match the RTL exactly once, the clean design must pass first, and a bug that nothing catches makes the script fail.
- Result: The directed tests caught 5 of 9 bugs and the random test caught 9 of 9, also with seed 2. The four the directed tests missed were: CTRL.mode written from the wrong bits, a partly decoded address, a write that ignored write enable, and a synchronous reset in place of an asynchronous one.
- Limitation: I chose the nine bugs by hand, so 9 of 9 means "every bug I thought of", not "no bugs left". Real tools generate mutations automatically. I also ran the random test with one seed.
- Interview line: For the sixth milestone I wrote a script that plants nine bugs in my register block one at a time and checks which tests catch them. My directed tests caught five and my random test caught all nine, so I learned which kinds of bugs my directed tests can't see.


### M7: Formal properties

- Built: A properties file that wraps the register block with free inputs, plus a config that runs a bounded check, a proof, and cover checks.
- Why: Simulation only tests the inputs it tries. Formal covers every input sequence within the bound, and the proof task removes the bound. The rules were written by hand from the spec, so a generator bug can't hide in both.
- Limitation: The free tool only supports immediate assertions, not full SVA. Formal also only checks the rules I wrote, so a missing rule is a gap it can't see.
- Interview line: For the seventh milestone, I wrapped my register block in a properties file where the solver controls every input. It either proves a rule always holds or hands me the shortest input sequence that breaks it. To check that it works, I planted an address bug and it found the failing sequence in 3 steps.


Task -- Question it answers
bmc	-- Can any input sequence up to 20 cycles break a rule?
prove	-- Does every rule hold for all time (induction)?
cover	-- Can the interesting cases actually happen, so the rules aren't vacuous?



### M8: Formal added to the mutation report

- Built: Added a third column to the mutation report for the formal check, ran it against the same nine bugs, and saved a counterexample trace.
- Why: To find out how good my tests and rules are, and to compare the three methods on identical bugs.
- Result: Directed caught 5 of 9, random caught 9 of 9, and formal caught 9 of 9. Random catches a bug if the dice hit it, while formal covers every input sequence within the bound.
- Limitation: There are only nine hand-picked bugs, and the rules only cover what I thought to write.
- Interview line: For the eighth milestone, I ran formal verification against the same nine planted bugs as my simulation tests. Directed tests caught 5 of 9, while random and formal each caught all 9. The difference is that formal covers every input sequence within its bound, so it hands me the shortest failing example instead of relying on luck.


### M9: Perl regression runner

- Built: A script that runs the random test across 100 seeds in parallel and decides for each run whether it passed. For any run that didn't pass, it prints a repro command.
- Why: One seed is a sample, and many seeds make "it passes" much stronger. The runner sorts each run into PASS, FAIL, CRASH, TIMEOUT or SILENT. SILENT is the most important, because a test that exits 0 without checking anything looks like a pass.
- Result: 100 of 100 seeds passed, with 12 million checks and 18,213 set/clear collisions across the runs.
- Break-it: I used three fake simulators (one that prints nothing, one that crashes, one that hangs), and each was labeled correctly.
- Limitation: It only runs the random test, not the directed test, formal or the mutation check. The 100 seeds are the same 100 each time unless you change `--start`.
- Interview line: For the ninth milestone, I wrote a Perl runner that runs my random test across 100 seeds in parallel and sorts every run into pass, fail, crash, timeout or silent. The silent case matters most, because a test that exits cleanly without checking anything looks like a pass. All 100 seeds passed, with about 18,000 hard-case collisions hit along the way.


### M: 
- Built: 
- Why: 
- Limitation: 
- Interview line: 




## Questions I should be able to answer
- Why generate the register block instead of writing it by hand?
- Why is the generator itself a verification risk?
- Why drive inputs on the falling edge?
- How do you know your testbench can fail?
- Why do you need both directed and random tests?
- Why must the reference model be separate from the thing it checks?
- What does the seed do, and why does a regression log it?
- How do you know a random test actually exercised the hard cases?
- How do you know your testbench is good, beyond "it passes"?
- Why does the script check that the clean design passes first?
- Which bugs did your directed tests miss, and why?
- What is the limitation of choosing mutations by hand?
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






## Questions I should be able to answer
- Why generate the register block instead of writing it by hand?
- Why is the generator itself a verification risk?
- Why drive inputs on the falling edge?
- How do you know your testbench can fail?

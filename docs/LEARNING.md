# Learning outcomes: Spec-driven register block generator

## The project in one sentence
(write this at the end)

## Milestone log
Each entry: what I built, why it matters, what I'd say in an interview.

### M1: Spec and generator
- Built: a Ruby script that reads a YAML register spec and writes SystemVerilog.
- Why: one spec drives the RTL, so the pieces can't drift apart.
- Interview line: 

### M2: Directed testbench
- Built: a self-checking SystemVerilog testbench with read/write tasks, checks, and a timeout.
- Why: drive on negedge to avoid races, compare with !== to catch X values, exit nonzero on failure.
- Limitation: expected values are hand-written for this spec. M5 replaces them with a model.
- Interview line: For the second milestone I wrote a testbench that acts like a bus master, the way firmware or a CPU would access registers. It writes and reads each address, compares every result to what the spec says should happen, and prints pass or fail on its own. I did this because the register block is generated, so a bug in my generator would produce a wrong block that still looks fine. The testbench is the independent check. When a check fails, I trace back from the failing register to find where the block and the spec disagree.






## Questions I should be able to answer
- Why generate the register block instead of writing it by hand?
- Why is the generator itself a verification risk?
- Why drive inputs on the falling edge?
- How do you know your testbench can fail?

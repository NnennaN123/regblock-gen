# Learning outcomes: Spec-driven register block generator

## The project in one sentence
(write this at the end)

## Milestone log
Each entry: what I built, why it matters, what I'd say in an interview.

### M1: Spec and generator
- Built: a Ruby script that reads a YAML register spec and writes SystemVerilog.
- Why: one spec drives the RTL, so the pieces can't drift apart.
- Interview line: (rewrite in your own words)

### M2: Directed testbench
- Built: a self-checking SystemVerilog testbench with read/write tasks, checks, and a timeout.
- Why: drive on negedge to avoid races, compare with !== to catch X values, exit nonzero on failure.
- Limitation: expected values are hand-written for this spec. M5 replaces them with a model.
- Interview line: (rewrite in your own words)

## Questions I should be able to answer
- Why generate the register block instead of writing it by hand?
- Why is the generator itself a verification risk?
- Why drive inputs on the falling edge?
- How do you know your testbench can fail?

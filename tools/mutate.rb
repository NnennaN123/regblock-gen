#!/usr/bin/env ruby
# Mutation check (M6). Plants one bug at a time in a copy of the generated RTL,
# runs both testbenches and the formal check (M8) on it, and reports which caught it.
# A mutation that no testbench catches is a gap in the tests.
require 'fileutils'
require 'open3'

RTL    = 'out/demo_regs.sv'
PKG    = 'out/demo_regs_map_pkg.sv'
PROPS  = File.expand_path('formal/regs_props.sv')
WORK   = 'build/mut'
SEED   = ENV['SEED'] || '1'
CYCLES = ENV['CYCLES'] || '20000'
VFLAGS = %w[--binary --timing -CFLAGS -fcoroutines -CFLAGS -O0 -Wno-fatal]

TBS = {
  'directed' => { top: 'tb_regs', files: ['tb/tb_regs.sv'],   args: [] },
  'random'   => { top: 'tb_rand', files: [PKG, 'tb/tb_rand.sv'], args: ["+seed=#{SEED}", "+cycles=#{CYCLES}"] }
}.freeze

# Each mutation is one exact text change in the generated RTL.
MUTATIONS = [
  { id: 'reset_value',   desc: 'SCRATCH reset value off by one',
    find: "scratch_val_q <= 32'hdeadbeef", repl: "scratch_val_q <= 32'hdeadbeee" },
  { id: 'w1c_write0',    desc: 'W1C clears when software writes 0',
    find: "assign intr_done_clr = (wen && addr == 8'hc) ? wdata[0:0] : '0;",
    repl: "assign intr_done_clr = (wen && addr == 8'hc) ? ~wdata[0:0] : '0;" },
  { id: 'clear_beats_set', desc: 'W1C: clear wins over a same-cycle hardware set',
    find: "(intr_done_q & ~intr_done_clr) | intr_done_set_i",
    repl: "(intr_done_q | intr_done_set_i) & ~intr_done_clr" },
  { id: 'w1c_wrong_bit', desc: 'INTR.err cleared by the wrong write bit',
    find: "assign intr_err_clr = (wen && addr == 8'hc) ? wdata[1:1] : '0;",
    repl: "assign intr_err_clr = (wen && addr == 8'hc) ? wdata[0:0] : '0;" },
  { id: 'mode_wrong_bits', desc: 'CTRL.mode written from the wrong data bits',
    find: "ctrl_mode_q <= wdata[3:1]", repl: "ctrl_mode_q <= wdata[2:0]" },
  { id: 'stray_read_bit', desc: 'STATUS read returns an extra bit that has no field',
    find: "rdata[7:4] = status_err_code_i;",
    repl: "rdata[7:4] = status_err_code_i; rdata[8] = 1'b1;" },
  { id: 'addr_alias',    desc: 'SCRATCH address only partly decoded (also answers at 0x18, 0x28...)',
    find: "else if (wen && addr == 8'h8) scratch_val_q",
    repl: "else if (wen && addr[3:0] == 4'h8) scratch_val_q" },
  { id: 'missing_wen',   desc: 'CTRL.enable written without checking write enable',
    find: "else if (wen && addr == 8'h0) ctrl_enable_q",
    repl: "else if (addr == 8'h0) ctrl_enable_q" },
  { id: 'sync_reset',    desc: 'CTRL.enable reset made synchronous instead of asynchronous',
    find: "always_ff @(posedge clk or negedge rst_n) begin\n    if (!rst_n) ctrl_enable_q",
    repl: "always_ff @(posedge clk) begin\n    if (!rst_n) ctrl_enable_q" }
].freeze

# Build one testbench against one RTL file and run it.
# :pass = ran clean, :fail = testbench reported errors, :build_error = did not compile.
def run_tb(dir, rtl, name, tb)
  mdir = File.join(dir, name)
  FileUtils.mkdir_p(mdir)
  cmd = ['verilator', *VFLAGS, '-Mdir', mdir, '--top-module', tb[:top], rtl, *tb[:files], '-o', 'simv']
  _out, st = Open3.capture2e(*cmd)
  return :build_error unless st.success?
  _out, st = Open3.capture2e(File.join(mdir, 'simv'), *tb[:args])
  st.success? ? :pass : :fail
end

# Run the formal bounded check (M8) on one RTL file, depth 20, same properties as `make formal`.
# sby exit codes: 0 = pass, 2 = a property failed, anything else = tool or setup error.
def run_formal(dir, rtl)
  fdir = File.join(dir, 'formal')
  FileUtils.mkdir_p(fdir)
  cfg = <<~SBY
    [options]
    mode bmc
    depth 20

    [engines]
    smtbmc z3

    [script]
    read -formal demo_regs.sv
    read -formal regs_props.sv
    prep -top regs_props

    [files]
    #{File.expand_path(rtl)}
    #{PROPS}
  SBY
  File.write(File.join(fdir, 'formal.sby'), cfg)
  _out, st = Open3.capture2e('sby', '-f', 'formal.sby', chdir: fdir)
  case st.exitstatus
  when 0 then :pass
  when 2 then :fail
  else :build_error
  end
end

def run_all(dir, rtl)
  threads = TBS.map { |name, tb| [name, Thread.new { run_tb(dir, rtl, name, tb) }] }
  threads << ['formal', Thread.new { run_formal(dir, rtl) }]
  threads.map { |name, t| [name, t.value] }.to_h
end

abort "run `make gen` first: #{RTL} not found" unless File.exist?(RTL)
clean = File.read(RTL)

# Every mutation must match exactly once, or it would silently test nothing.
MUTATIONS.each do |m|
  n = clean.scan(m[:find]).size
  abort "mutation '#{m[:id]}': pattern found #{n} times, expected 1" unless n == 1
end

FileUtils.rm_rf(WORK)

# Baseline: the clean RTL must pass both testbenches, or "caught" means nothing.
puts "baseline (clean RTL)..."
FileUtils.mkdir_p(File.join(WORK, 'baseline'))
File.write(File.join(WORK, 'baseline', 'demo_regs.sv'), clean)
base = run_all(File.join(WORK, 'baseline'), File.join(WORK, 'baseline', 'demo_regs.sv'))
abort "baseline failed: #{base}. Fix the clean design before mutating." unless base.values.all? { |v| v == :pass }

results = []
MUTATIONS.each do |m|
  dir = File.join(WORK, m[:id])
  FileUtils.mkdir_p(dir)
  rtl = File.join(dir, 'demo_regs.sv')
  File.write(rtl, clean.sub(m[:find]) { m[:repl] })
  r = run_all(dir, rtl)
  results << [m, r]
  puts format('  %-16s directed=%-12s random=%-12s formal=%s', m[:id], r['directed'], r['random'], r['formal'])
end

caught = ->(v) { v == :fail }
total = results.size
d = results.count { |_, r| caught.(r['directed']) }
n = results.count { |_, r| caught.(r['random']) }
f = results.count { |_, r| caught.(r['formal']) }
either = results.count { |_, r| r.values.any? { |v| caught.(v) } }
bad = results.select { |_, r| r.values.include?(:build_error) }
survivors = results.reject { |_, r| r.values.any? { |v| caught.(v) } }

label = ->(v) { v == :fail ? 'caught' : (v == :pass ? 'MISSED' : 'build error') }
md = []
md << '# Mutation check'
md << ''
md << "Each row plants one bug in a copy of the generated RTL and runs both testbenches and the formal check (bounded, depth 20) on it."
md << "Random test settings: seed #{SEED}, #{CYCLES} cycles. Generated by `tools/mutate.rb`."
md << ''
md << '| Mutation | What it does | Directed test | Random test | Formal |'
md << '|---|---|---|---|---|'
results.each { |m, r| md << "| #{m[:id]} | #{m[:desc]} | #{label.(r['directed'])} | #{label.(r['random'])} | #{label.(r['formal'])} |" }
md << ''
md << "Caught by the directed test: #{d} of #{total}. Caught by the random test: #{n} of #{total}. Caught by formal: #{f} of #{total}. Caught by at least one: #{either} of #{total}."
File.write('docs/MUTATION.md', md.join("\n") + "\n")

puts
puts "directed caught #{d}/#{total}, random caught #{n}/#{total}, formal caught #{f}/#{total}, any #{either}/#{total}"
puts "wrote docs/MUTATION.md"
unless bad.empty?
  puts "BUILD ERRORS: #{bad.map { |m, _| m[:id] }.join(', ')} (mutation did not compile, fix the mutation)"
end
unless survivors.empty?
  puts "SURVIVORS (no testbench caught these): #{survivors.map { |m, _| m[:id] }.join(', ')}"
end
exit(bad.empty? && survivors.empty? ? 0 : 1)

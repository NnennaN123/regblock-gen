#!/usr/bin/perl
# Regression runner (M9). Runs the constrained-random test across many seeds in
# parallel and classifies every run:
#   PASS     all checks passed and the exit code was 0
#   FAIL     a check failed, or the exit code was nonzero after a normal summary
#   CRASH    nonzero exit with no summary line (segfault, abort, tool not found)
#   TIMEOUT  killed by the time limit
#   SILENT   looked fine but proved nothing (no summary, zero checks, wrong seed echo)
# Anything other than PASS makes the whole run fail, and each bad run prints a repro command.
use strict;
use warnings;
use Getopt::Long;
use File::Path qw(make_path);

my %o = (seeds => 100, start => 1, cycles => 20000, jobs => 4, timeout => 120,
         bin => '', report => 'docs/REGRESSION.md', 'min-checks' => 1);
GetOptions(\%o, 'seeds=i', 'start=i', 'cycles=i', 'jobs=i', 'timeout=i',
           'bin=s', 'report=s', 'min-checks=i')
  or die "usage: regress.pl [--seeds N] [--start S] [--cycles C] [--jobs J] [--timeout T] [--bin PATH] [--report FILE]\n";

# Find the simulator binary that `make rand` built.
my $bin = $o{bin};
if (!$bin) {
  for my $c ('build/rand/simv', 'build/rand/Vtb_rand') {
    if (-x $c) { $bin = $c; last; }
  }
}
die "no testbench binary found: run `make rand` first, or pass --bin PATH\n"
  unless $bin && -x $bin;

my $logdir = 'logs/regress';
make_path($logdir);
unlink glob("$logdir/seed_*.log");

my @seeds = map { $o{start} + $_ } 0 .. $o{seeds} - 1;
my $last  = $seeds[-1];
print "regression: $o{seeds} seeds ($o{start}..$last), $o{cycles} cycles each, $o{jobs} jobs, $bin\n";

# Run up to --jobs simulations at once. Each child writes its own log file.
my (%pid2seed, %status);
my @queue = @seeds;
my $running = 0;
$| = 1;
while (@queue || $running) {
  while (@queue && $running < $o{jobs}) {
    my $seed = shift @queue;
    my $pid = fork();
    die "fork failed: $!\n" unless defined $pid;
    if ($pid == 0) {
      open(STDOUT, '>', "$logdir/seed_$seed.log") or exit 125;
      open(STDERR, '>&', \*STDOUT) or exit 125;
      exec('timeout', $o{timeout}, $bin, "+seed=$seed", "+cycles=$o{cycles}");
      exit 127;
    }
    $pid2seed{$pid} = $seed;
    $running++;
  }
  my $pid = waitpid(-1, 0);
  if ($pid > 0 && exists $pid2seed{$pid}) {
    $status{ $pid2seed{$pid} } = $?;
    $running--;
  }
}

# Decide what happened in one run by reading its log.
sub classify {
  my ($seed, $st) = @_;
  my $code = ($st & 127) ? 128 + ($st & 127) : ($st >> 8);
  open(my $fh, '<', "$logdir/seed_$seed.log") or return { seed => $seed, class => 'CRASH', reason => 'no log file', code => $code };
  my @lines = <$fh>;
  close $fh;
  chomp @lines;
  my $text = join("\n", @lines);

  my ($pass, $total) = $text =~ m{(\d+)/(\d+) checks passed} ? ($1, $2) : (undef, undef);
  my ($statline) = grep { /^seed=/ } @lines;
  my ($echo) = defined $statline ? $statline =~ /^seed=(\d+)/ : (undef);
  my %stat;
  if (defined $statline) { $stat{$1} = $2 while $statline =~ /(\w+)=(\d+)/g; }
  my ($first) = grep { !/^seed=/ && !m{checks passed} && /\S/ } @lines;

  my ($class, $reason);
  if ($code == 124) {
    ($class, $reason) = ('TIMEOUT', "killed after $o{timeout}s");
  } elsif (!defined $total) {
    ($class, $reason) = $code != 0 ? ('CRASH', "exit code $code and no summary line")
                                   : ('SILENT', 'exit code 0 but no checks were reported');
  } elsif ($total < $o{'min-checks'}) {
    ($class, $reason) = ('SILENT', "only $total checks ran");
  } elsif (!defined $echo || $echo != $seed) {
    ($class, $reason) = ('SILENT', 'seed in the output does not match the seed requested');
  } elsif ($code != 0 || $pass != $total) {
    ($class, $reason) = ('FAIL', "$pass/$total checks passed, exit code $code");
  } else {
    ($class, $reason) = ('PASS', '');
  }
  return { seed => $seed, class => $class, reason => $reason, code => $code,
           pass => $pass, total => $total, stat => \%stat, first => $first };
}

my @res = map { classify($_, $status{$_}) } @seeds;
my %count = map { $_ => 0 } qw(PASS FAIL CRASH TIMEOUT SILENT);
$count{ $_->{class} }++ for @res;

my ($checks, $coll, $resets, $sets) = (0, 0, 0, 0);
for my $r (grep { $_->{class} eq 'PASS' } @res) {
  $checks += $r->{total};
  $coll   += $r->{stat}{set_clear_collisions} // 0;
  $resets += $r->{stat}{resets} // 0;
  $sets   += $r->{stat}{w1c_sets} // 0;
}

for my $r (grep { $_->{class} ne 'PASS' } @res) {
  print "  seed $r->{seed}  $r->{class}  $r->{reason}\n";
  print "      first line: $r->{first}\n" if defined $r->{first};
  print "      repro: $bin +seed=$r->{seed} +cycles=$o{cycles}\n";
  print "      log:   $logdir/seed_$r->{seed}.log\n";
}

print "\n";
printf "  %-8s %d\n", $_, $count{$_} for qw(PASS FAIL CRASH TIMEOUT SILENT);
print "  checks passed:        $checks\n";
print "  W1C hardware sets:    $sets\n";
print "  set/clear collisions: $coll\n";
print "  async resets:         $resets\n";
if ($count{PASS} > 0 && $coll == 0) {
  print "  WARNING: no set/clear collisions were hit, so that hard case was never exercised\n";
}

# Write a report with no timestamps, so it only changes when the results change.
if ($o{report}) {
  if (open(my $out, '>', $o{report})) {
    print $out "# Regression report\n\n";
    print $out "Generated by `tools/regress.pl`: $o{seeds} seeds ($o{start}..$last), $o{cycles} cycles each.\n\n";
    print $out "| Result | Runs |\n|---|---|\n";
    print $out "| $_ | $count{$_} |\n" for qw(PASS FAIL CRASH TIMEOUT SILENT);
    print $out "\nTotals over passing runs: $checks checks, $sets W1C hardware sets, $coll set/clear collisions, $resets async resets.\n";
    my @bad = grep { $_->{class} ne 'PASS' } @res;
    if (@bad) {
      print $out "\n## Runs that did not pass\n\n";
      print $out "- seed $_->{seed}: $_->{class}, $_->{reason}\n" for @bad;
    }
    close $out;
    print "  wrote $o{report}\n";
  }
}

my $ok = ($count{PASS} == scalar @res);
print "\nregression: ", ($ok ? 'PASS' : 'FAIL'), " $count{PASS}/", scalar(@res), " seeds, $checks checks, $coll set/clear collisions\n";
exit($ok ? 0 : 1);

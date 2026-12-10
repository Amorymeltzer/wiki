#!/usr/bin/env perl

use 5.036;

use English;
use autodie qw(close);

use File::Temp qw(tempfile);
use Test::More;

my $shim = './cron_shim.sh';

# Potential final log lines from the main script
my $done = "2026-10-13 12:42:00 (INFO): No updates needed\n";
my $off  = "2026-10-13 12:42:00 (FATAL): DISABLED on-wiki\n";
my $fail = "2026-10-13 12:42:00 (FATAL): MediaWiki error: HTTP access:\n";

my @both = ('updates needed', 'DISABLED on-wiki');

# Test name => [file content, search patterns, expected exit]
my %cases = (
  doneSearch   => [$done,       [@both],                 0],
  offSearch    => [$off,        [@both],                 0],
  failSearch   => [$fail,       [@both],                 1],
  doneUpdates  => [$done,       [$both[0]],              0],
  offUpdates   => [$off,        [$both[0]],              1],
  failUdpates  => [$fail,       [$both[0]],              1],
  doneDisabled => [$done,       [$both[1]],              1],
  offDisabled  => [$off,        [$both[1]],              0],
  failDisabled => [$fail,       [$both[1]],              1],
  twoLines     => [$done.$fail, [@both],                 1],
  emptyFile    => [q{},         [@both],                 1],
  emptyExtra   => [$fail,       ['updates needed', q{}], 1]
);

plan tests => 4 + scalar keys %cases;


ok(-x $shim, 'cron_shim.sh is executable');
# Test usage
is(shim(), 2, 'No arguments');
is(shim('/fake-path/log.log', 'x'), 2, 'Unreadable');
is(shim(logFile($done),       q{}), 2, 'No search pattern');


foreach my $name (sort keys %cases) {
  my ($content, $patterns, $code) = $cases{$name}->@*;
  is(shim(logFile($content), $patterns->@*), $code, $name);
}


# Run via sh so STDERR noise from any expected errors stays out of test output,
# just returning the exit code
sub shim {
  my @args = @_;
  # system returns -1 on failure
  if (system('sh', '-c', "$shim \"\$@\" 2>/dev/null", 'sh', @args) == -1) {
    return -1;
  }
  # Get the real error via bitwise right shift
  return $CHILD_ERROR >> 8;
}

# Spin up a temporary file with the content in it, returning the name so we can
# let the script search it
sub logFile {
  my ($content) = @_;
  my ($fh, $name) = tempfile(UNLINK => 1);
  print {$fh} $content;
  close $fh;
  return $name;
}

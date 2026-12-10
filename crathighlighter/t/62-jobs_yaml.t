#!/usr/bin/env perl
# Some simple sanity checks for the Toolforge jobs file

use 5.036;

use File::Slurper qw(read_text);
use Test::More;

# Each job starts with a "- name:" line; note positive lookahead and /m
my @chunks = split /^- (?=name:)/m, read_text('jobs.yaml');
# Toss the header
shift @chunks;

my (@commands, @images, @scripts);
foreach my $chunk (@chunks) {
  my ($name)    = $chunk =~ /^name:\s*(\S+)/m;
  my ($command) = $chunk =~ /^\s+command:\s*(.+?)\s*$/m;
  my ($image)   = $chunk =~ /^\s+image:\s*(\S+)/m;

  # Die here so we can test each item later
  die 'Job without a name'       if !$name;
  die "Job $name has no command" if !$command;
  die "Job $name has no image"   if !$image;

  push @commands, $command;
  push @images,   $image;
  # Map any script names to the location, so we can check it can be run.
  # Necessarily misses the log rotation, but so be it.
  push @scripts, map {[$name, $_]} $command =~ m{~/wiki/crathighlighter/(\S+?\.(?:pl|sh))\b}g;
}

plan tests => 4 + scalar @scripts;

is(scalar @chunks,  5, '5 jobs');
is(scalar @scripts, 5, '5 scripts');

# Each script exists
foreach my $script (@scripts) {
  ok(-e $script->[1], "$script->[0]: $script->[1] exists");
}

unlike(join("\n", @commands), qr/perlbrew/, 'No perlbrew');

# And in the same environment, so tests and production don't diverge
my %images = map {$_ => 1} @images;
is(scalar keys %images, 1, 'All jobs use same image ('.join(q{, }, sort keys %images).')');

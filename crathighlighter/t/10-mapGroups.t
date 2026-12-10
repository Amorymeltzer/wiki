#!/usr/bin/env perl

use 5.036;

use AmoryBot::CratHighlighter qw(mapGroups);
use Test::More;
use Test::Fatal qw(exception);

my %groups = (arbcom => 'AC', bureaucrat => 'B', oversight => 'OS', checkuser => 'CU', 'interface-admin' => 'IA', sysop => 'SYS', steward => 'SW');

plan tests => 5 + 2 * scalar keys %groups;

# Bad data
like(exception {mapGroups()},         qr/Missing data/,        'Empty');
like(exception {mapGroups('purple')}, qr/not found in lookup/, 'Bad group');

# Every group, bare and with a single user
foreach my $group (sort keys %groups) {
  is(mapGroups($group), $groups{$group}, "$group code");
  is_deeply([mapGroups($group, ['Bradv'])], ["Bradv ($groups{$group})"], "$group with user");
}

is_deeply([mapGroups('sysop', [])], [], 'Empty sysop');

is_deeply([mapGroups('arbcom', ['Bradv', 'DGG'])], ['Bradv (AC)', 'DGG (AC)'], 'AC multi');
is_deeply([mapGroups('sysop', ['Bradv', 'Xeno', 'DGG'])], ['Bradv (SYS)', 'Xeno (SYS)', 'DGG (SYS)'], 'SYS multi');

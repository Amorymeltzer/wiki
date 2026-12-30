#!/usr/bin/env perl

use 5.036;

use AmoryBot::CratHighlighter qw(buildEditSummary);
use Test::More tests => 8;
use Test::Fatal qw(exception);

# Bad data
like(exception {buildEditSummary()},                qr/Missing data for edit summary/, 'No summary');
like(exception {buildEditSummary('Added Aniq')},    qr/Missing data for edit summary/, 'No count');
like(exception {buildEditSummary('Added Aniq', 1)}, qr/Missing data for edit summary/, 'No botLink');

my $userPage = 'User:AmoryBot';
my $link     = $userPage.'/crathighlighter';
my $expected = "Update: Added Aniq (42 total) ([[$link|bot edit]])";
is(buildEditSummary('Added Aniq', 42, $link), $expected, 'Full summary');

# Too long
my $tail  = " (42 total) ([[$link|bot edit]])";
my @names = map {sprintf 'Aniq%03d', $_} 1 .. 100;
# Okay, it's not actually 42, but whatever
my $long = buildEditSummary('Added '.join(', ', @names), 42, $link);
cmp_ok(length $long, '<=', 497, 'Under the limit');
like($long, qr/\AUpdate: Added Aniq001, .*Aniq\d{3}, \.\.\.\Q$tail\E\z/, 'Trimmed between names');
# Push the envelope exactly
my $room  = 497 - length "Update: $tail";
my $exact = 'Added A, '.('x' x ($room - 9));
# These examples are bad because of the lack of spaces, so the truncated one
# comes out *much* shorter, but it's just an artifact of how the test is
# contructed
is(buildEditSummary($exact,     42, $link), "Update: $exact$tail",       'At the limit, untouched');
is(buildEditSummary($exact.'x', 42, $link), "Update: Added A, ...$tail", 'One over, trimmed');

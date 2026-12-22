#!/usr/bin/env perl

use 5.036;

use AmoryBot::CratHighlighter qw(buildEditSummary);
use Test::More tests => 4;
use Test::Fatal qw(exception);

# Bad data
like(exception {buildEditSummary()},                qr/Missing data for edit summary/, 'No summary');
like(exception {buildEditSummary('Added Aniq')},    qr/Missing data for edit summary/, 'No count');
like(exception {buildEditSummary('Added Aniq', 1)}, qr/Missing data for edit summary/, 'No botLink');

my $userPage = 'User:AmoryBot';
my $expected = "Update: Added Aniq (42 total) ([[$userPage/crathighlighter|bot edit]])";
is(buildEditSummary('Added Aniq', 42, $userPage.'/crathighlighter'), $expected, 'Full summary');

#!/usr/bin/env perl

use 5.036;

# Relies upon oxfordComma
use AmoryBot::CratHighlighter qw(changeSummary);
use Test::More tests => 8;
use Test::Fatal qw(exception);

my $added   = [qw(AmandaNP     Avraham)];
my $removed = [qw(Amorymeltzer Cyberpower678 Enterprisey)];

# Bad data
like(exception {changeSummary()},   qr/Missing data/, 'No addedRef');
like(exception {changeSummary([])}, qr/Missing data/, 'No removedRef');

# changeSummary relies on there being two array refs, so provide an empty ref
is(changeSummary([],     []),       q{},                                                                                'Empty');
is(changeSummary($added, []),       'Added AmandaNP and Avraham',                                                       'Added');
is(changeSummary([],     $removed), 'Removed Amorymeltzer, Cyberpower678, and Enterprisey',                             'Removed');
is(changeSummary($added, $removed), 'Added AmandaNP and Avraham; Removed Amorymeltzer, Cyberpower678, and Enterprisey', 'Added and removed');

# Starting from nothing: count, don't list
is(changeSummary($added,       [], 1), 'Created with 2 users', 'Created');
is(changeSummary(['AmandaNP'], [], 1), 'Created with 1 user',  'Created, singular');

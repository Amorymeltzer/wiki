#!/usr/bin/env perl

use 5.036;

# Alaa and Torai friendly
use utf8;

use File::Slurper qw(read_text);
use JSON::MaybeXS ();

use AmoryBot::CratHighlighter qw(encodeJSON);
use Test::More tests => 10;
use Test::Fatal qw(exception);


# Bad data
like(exception {encodeJSON()},     qr/Missing data/,           'No data');
like(exception {encodeJSON('42')}, qr/groupRef not a hashref/, 'Not a hashref');
like(exception {encodeJSON([])},   qr/groupRef not a hashref/, 'Arrayref not a hashref');

# Confirm basic formatting
is(encodeJSON({}),           "{}\n",                    'Empty');
is(encodeJSON({Bravo => 1}), "{\n   \"Bravo\": 1\n}\n", 'Single');
my $sorted = "{\n   \"Alpha\": 1,\n   \"Bravo\": 1,\n   \"Charlie\": 1\n}\n";
is(encodeJSON({Alpha   => 1, Bravo => 1, Charlie => 1}), $sorted, 'Sorted sorted');
is(encodeJSON({Charlie => 1, Bravo => 1, Alpha   => 1}), $sorted, 'Unsorted sorted');

# Check it encodes a la the main script, using stewards for some non-ASCII names
my $file = read_text('t/stewards.json');
my $deco = JSON::MaybeXS->new->decode($file);
is(encodeJSON($deco), $file, 'File round trips');
ok($deco->{AmandaNP}, 'Spot check');

# Characters, not escapes or bytes
like(encodeJSON({'علاء' => 1}), qr/"علاء"/, 'Alaa still good');

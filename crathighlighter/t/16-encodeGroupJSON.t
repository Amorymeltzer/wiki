#!/usr/bin/env perl

use 5.036;

# Alaa and Torai friendly
use utf8;

use File::Slurper qw(read_text);
use JSON::MaybeXS ();

use AmoryBot::CratHighlighter qw(encodeGroupJSON);
use Test::More tests => 10;
use Test::Fatal qw(exception);


# Bad data
like(exception {encodeGroupJSON()},     qr/Missing data/,           'No data');
like(exception {encodeGroupJSON('42')}, qr/groupRef not a hashref/, 'Not a hashref');
like(exception {encodeGroupJSON([])},   qr/groupRef not a hashref/, 'Arrayref not a hashref');

# Confirm basic formatting
is(encodeGroupJSON({}),           "{}\n",                    'Empty');
is(encodeGroupJSON({Bravo => 1}), "{\n   \"Bravo\": 1\n}\n", 'Single');
my $sorted = "{\n   \"Alpha\": 1,\n   \"Bravo\": 1,\n   \"Charlie\": 1\n}\n";
is(encodeGroupJSON({Alpha   => 1, Bravo => 1, Charlie => 1}), $sorted, 'Sorted sorted');
is(encodeGroupJSON({Charlie => 1, Bravo => 1, Alpha   => 1}), $sorted, 'Unsorted sorted');

# Confirm data decodes as the main script acts, with stewards for some non-ASCII
# names
my $file = read_text('t/stewards.json');
my $deco = JSON::MaybeXS->new->decode($file);
is(encodeGroupJSON($deco), $file, 'File round trips');
ok($deco->{AmandaNP}, 'Spot check');

# Characters, not escapes or bytes
like(encodeGroupJSON({'علاء' => 1}), qr/"علاء"/, 'Alaa still good');

#!/usr/bin/env perl

use 5.036;

# Alaa and Torai friendly
use utf8;

use File::Slurper qw(read_text);

use AmoryBot::CratHighlighter qw(decodeJSON);
use Test::More tests => 28;
use Test::Fatal qw(exception);

# Bad data
like(exception {decodeJSON()},     qr/Missing data/, 'No params');
like(exception {decodeJSON('{}')}, qr/Missing data/, 'No label');
# No init means be strict: anything bad croaks
like(exception {decodeJSON(undef,      'u.json')}, qr/u\.json is missing or empty/, 'Undef');
like(exception {decodeJSON(q{},        'e.json')}, qr/e\.json is missing or empty/, 'Empty');
like(exception {decodeJSON(" \n\t",    'w.json')}, qr/w\.json is missing or empty/, 'Whitespace-only');
like(exception {decodeJSON('{"A": 1,', 't.json')}, qr/t\.json is not valid JSON/,   'Stop short');
like(exception {decodeJSON('not JSON', 'g.json')}, qr/g\.json is not valid JSON/,   'Not JSON');
like(exception {decodeJSON('[]',       'a.json')}, qr/a\.json is not a hashRef/,    'Array');
# Okay, annoying.  Old JSON::PP versions (pre v4, before 2018/2019) reject bare
# scalars itself, but modern versions send back undef, so this could be two
# different errors, depending on where the test runs.  I *thought* Toolforge had
# modern JSON::PP, but the kubernetes test failed this one?  The webservice was
# fine?  I should check what was actually run, but for now...
like(exception {decodeJSON('null', 'n.json')}, qr/n\.json is not (?:a hashRef|valid JSON)/, 'Null');

# Some basic test cases
is_deeply(decodeJSON('{"A": 1, "B C": 1}', 'test.json'),            {'A' => 1, 'B C' => 1},            'Valid');
is_deeply(decodeJSON('{"Yamaguchi先生": 1, "علاء": 1}', 'test.json'), {'Yamaguchi先生' => 1, 'علاء' => 1}, 'Non-ASCII items');
is_deeply(decodeJSON('{}', 'test.json'),                            {},                                'Empty');
is_deeply(decodeJSON("\n  {\n    \"A\": 1\n  }\n", 'test.json'),    {'A' => 1},                        'Whitespace okay');

# Check it decodes a la the main script, using stewards for some non-ASCII names
my $file = read_text('t/stewards.json');
my $deco = decodeJSON($file, 'stewards.json');
ok($deco->{AmandaNP}, 'Spot check');
is(JSON::MaybeXS->new(canonical => 1, indent => 1, space_after => 1)->encode($deco), $file, 'File round trips');


{
  my @warnings;
  local $SIG{__WARN__} = sub {push @warnings, @_};

  # Init: Treat as if empty {} but carp
  my %empties = (missing => undef, empty => q{}, whitespace => " \n\t");
  foreach my $kind (sort keys %empties) {
    @warnings = ();
    my $hashData = decodeJSON($empties{$kind}, 'new.json', 1);
    is_deeply($hashData, {}, "Init $kind: empty hash");
    is(scalar @warnings, 1, "Init $kind: one warning");
    like($warnings[0], qr/new\.json is missing or empty, treating as \{\}/, "Init $kind: warning");
  }

  # Init does nothing with content exists
  @warnings = ();
  my $resultData = decodeJSON('{"A": 1}', 'new.json', 1);
  is_deeply($resultData, {'A' => 1}, 'Init with content: fine');
  is_deeply(\@warnings,  [],         'Init with content: no warning');
  like(exception {decodeJSON('{"A": 1,', 'bad.json', 1)}, qr/bad\.json is not valid JSON/, 'Init: bad JSON still croaks');
  like(exception {decodeJSON('[]',       'arr.json', 1)}, qr/arr\.json is not a hashRef/,  'Init: array still croaks');
}

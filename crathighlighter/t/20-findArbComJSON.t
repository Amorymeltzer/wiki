#!/usr/bin/env perl
# Tests for ArbCom members JSON processing

use 5.036;

# Alaa and Torai friendly
use utf8;

use AmoryBot::CratHighlighter qw (findArbComJSON getPageContent);

use File::Slurper qw(read_text);
use JSON::MaybeXS ();

use Test::More;
use Test::Fatal qw(exception);

# So many wrong things with JSON.  Name => [content, error]
my %bad = (
  truncated   => ['[{"user": "Foo"',                      qr/Invalid ArbCom members JSON/],
  notArray    => ['{"user":"Foo","status":"active"}',     qr/ArbCom members JSON is not an array/],
  notObject   => ['["Foo"]',                              qr/entry 0 is not an object/],
  nestedArray => ['[[]]',                                 qr/entry 0 is not an object/],
  noUser      => ['[{"status":"active"}]',                qr/entry 0 has no user/],
  blankUser   => ['[{"user":"","status":"active"}]',      qr/entry 0 has no user/],
  spaceUser   => ['[{"user":"   ","status":"active"}]',   qr/entry 0 has no user/],
  nullUser    => ['[{"user":null,"status":"active"}]',    qr/entry 0 has no user/],
  refUser     => ['[{"user":["Foo"],"status":"active"}]', qr/entry 0 has no user/],
  noStatus    => ['[{"user":"Foo"}]',                     qr/entry 0 \(Foo\) has no status/],
  nullStatus  => ['[{"user":"Foo","status":null}]',       qr/entry 0 \(Foo\) has no status/],
  unknown     => ['[{"user":"Foo","status":"retired"}]',  qr/entry 0 \(Foo\) has unknown status "retired"/],
  # Strict on purpose; one bad entry in an otherwise fine list still croaks
  caseStatus => [makeContent(Foo => 'active', Bar => 'Active'),    qr/entry 1 \(Bar\) has unknown status "Active"/],
  tooMany    => [makeContent(map {("Arb$_" => 'active')} 1 .. 16), qr/Found 16 ArbCom members, the max is 15/]
);

# Different ways the content might show up.  Name => [content, expected users,
# sorted].
my %quirks = (
  inactiveSeated => [makeContent(Foo => 'active', Bar => 'inactive'), ['Bar', 'Foo']],
  electSkipped   => [makeContent(Foo => 'active', Bar => 'elect'),    ['Foo']],
  onlyElect      => [makeContent(Foo => 'elect'),                     []],
  emptyArray     => ['[]',                                            []],
  # I don't think you can ever be active and elect, but why not check?
  duplicate      => [makeContent(Foo => 'active', Foo => 'active'),       ['Foo']],
  reElectedFirst => [makeContent(Foo => 'active', Foo => 'elect'),        ['Foo']],
  reElectedLast  => [makeContent(Foo => 'elect', Foo => 'active'),        ['Foo']],
  electTwice     => [makeContent(Foo => 'elect', Foo => 'elect'),         []],
  paddedName     => [makeContent(' Foo ' => 'active'),                    ['Foo']],
  underscore     => [makeContent('Girth_Summit' => 'active'),             ['Girth Summit']],
  lowerFirst     => [makeContent('theleekycauldron' => 'active'),         ['Theleekycauldron']],
  extraKeys      => ['[{"user":"Foo","status":"active","note":"chair"}]', ['Foo']],

  unicode => [makeContent('Yamaguchi先生' => 'active', 'علاء' => 'inactive'), ['Yamaguchi先生', 'علاء']]
);

plan tests => 6 + (scalar keys %bad) + (scalar keys %quirks);

# Bad data
like(exception {findArbComJSON()}, qr/Missing data/, 'No data');

foreach my $name (sort keys %bad) {
  like(exception {findArbComJSON($bad{$name}[0])}, $bad{$name}[1], $name);
}

foreach my $name (sort keys %quirks) {
  my @users = sort keys %{findArbComJSON($quirks{$name}[0])};
  is_deeply(\@users, $quirks{$name}[1], $name);
}


my @seated = map {("Arb$_"   => 'active')} 1 .. 15;
my @elect  = map {("Elect$_" => 'elect')} 1 .. 6;
is(scalar keys %{findArbComJSON(makeContent(@seated))},         15, 'Full Committee');
is(scalar keys %{findArbComJSON(makeContent(@seated, @elect))}, 15, 'Full Committee and elect still 15');

# Real data: 21 entries, six elect and 15 seated, including one inactive
my @arbcom = ('Aoidh', 'Asilvering', 'CaptainEek', 'Daniel', 'Elli', 'Girth Summit', 'Guerillero', 'HJ Mitchell', 'HouseBlaster', 'Izno', 'KrakatoaKatie', 'ScottishFinnishRadish', 'Sdrqaz', 'SilverLocust', 'Theleekycauldron');

# The members JSON page
my $pageText = read_text('t/arbcom_members.json');
my @users    = sort keys %{findArbComJSON($pageText)};
is_deeply(\@users, \@arbcom, 'Committee JSON');

# The queried API response
my $title        = 'Wikipedia:Arbitration Committee/Members.json';
my $file         = 't/arbcom_members_response.json';
my $fileJSON     = read_text($file);
my $response     = JSON::MaybeXS->new->decode($fileJSON);
my %responseData = %{${$response}{query}};
my $content      = getPageContent(\%responseData, $title);
@users = sort keys %{findArbComJSON($content)};
is_deeply(\@users, \@arbcom, 'API response');

is("$content\n", $pageText, 'EYE-DENTICAL!');


# Build page content from a list of user,status pairs.  A list rather than a
# hash so order is kept and a user can show up more than once (which is maybe
# not possible in real life but whatever).
sub makeContent {
  my @pairs = @_;
  my @entries;
  while (my ($user, $status) = splice @pairs, 0, 2) {
    push @entries, {user => $user, status => $status};
  }
  return JSON::MaybeXS->new->encode(\@entries);
}

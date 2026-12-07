#!/usr/bin/env perl
# Tests for choosing between the wikitext and JSON ArbCom members pages

use 5.036;

use AmoryBot::CratHighlighter qw (chooseArbCom oxfordComma);

use File::Slurper qw(read_text);
use JSON::MaybeXS ();

use Test::More;
use Test::Fatal qw(exception);

# Build things up, repeatedly used
my $wikiTitle = 'Wikipedia:Arbitration Committee/Members';
my $jsonTitle = 'Wikipedia:Arbitration Committee/Members.json';
# Warning prefixes
my $useWiki  = 'ArbCom JSON unusable, using wikitext: ';
my $useJSON  = 'ArbCom wikitext unusable, using JSON: ';
my $disagree = 'ArbCom pages disagree, using wikitext.  JSON vs wikitext: ';

# Make up various testing pages with some fakeass names.  Sorting is handled by
# cmpJSON so these need to be in the correct order here for things to work.
# Something to think about down the road, perhaps.
my @abc        = qw(Andromeda Belladonna Cassandra);
my $wikiABC    = makePage($wikiTitle, wikiText(@abc));
my $wikiAB     = makePage($wikiTitle, wikiText(qw(Andromeda Belladonna)));
my $wikiA      = makePage($wikiTitle, wikiText(qw(Andromeda)));
my $wikiMany   = makePage($wikiTitle, wikiText(map {"Arb$_"} 1 .. 16));
my $wikiSwap   = makePage($wikiTitle, "Haha nope game done changed [[$jsonTitle]].\n");
my $jsonABC    = makePage($jsonTitle, jsonText(map {$_ => 'active'} @abc));
my $jsonAB     = makePage($jsonTitle, jsonText(Andromeda => 'active', Belladonna => 'active'));
my $jsonAC     = makePage($jsonTitle, jsonText(Andromeda => 'active', Cassandra => 'active'));
my $jsonABCD   = makePage($jsonTitle, jsonText(map {$_ => 'active'} @abc, 'Deneb'));
my $jsonBCD    = makePage($jsonTitle, jsonText(map {$_ => 'active'} qw(Belladonna Cassandra Deneb)));
my $jsonMix    = makePage($jsonTitle, jsonText(Andromeda => 'active', Belladonna => 'inactive', Cassandra => 'active', Deneb => 'elect'));
my $jsonMany   = makePage($jsonTitle, jsonText(map {("Arb$_" => 'active')} 1 .. 16));
my $jsonNone   = makePage($jsonTitle, jsonText(Andromeda => 'elect'));
my $jsonEmpty  = makePage($jsonTitle, '[]');
my $jsonBlank  = makePage($jsonTitle, q{});
my $jsonObject = makePage($jsonTitle, '{}');
my $wikiBlank  = makePage($wikiTitle, q{});
# lol maybe?
my $jsonBadStat = makePage($jsonTitle, jsonText(Andromeda => 'retired'));
# Missing and no revs
my $wikiGone  = {title => $wikiTitle, missing => 1};
my $jsonGone  = {title => $jsonTitle, missing => 1};
my $wikiNoRev = {title => $wikiTitle};
my $jsonNoRev = {title => $jsonTitle};

# Go through various scenarios.  Each name key points => to an arrayRef of
# [pages in the response, expected members, expected warnings].
my %cases = (
  # Both good
  agree        => [[$wikiABC, $jsonABC], [@abc], []],
  agreeSwapped => [[$jsonABC, $wikiABC], [@abc], []],
  agreeMix     => [[$wikiABC, $jsonMix], [@abc], []],
  # Both good, but not the same: wikitext wins, so warnings are what JSON does
  jsonAdded   => [[$wikiAB,  $jsonABC],  [qw(Andromeda Belladonna)], [$disagree.'Added Cassandra']],
  jsonRemoved => [[$wikiABC, $jsonAB],   [@abc],                     [$disagree.'Removed Cassandra']],
  jsonBoth    => [[$wikiAB,  $jsonAC],   [qw(Andromeda Belladonna)], [$disagree.'Added Cassandra; Removed Belladonna']],
  jsonAdds    => [[$wikiA,   $jsonABCD], [qw(Andromeda)],            [$disagree.'Added Belladonna, Cassandra, and Deneb']],
  jsonBoths   => [[$wikiABC, $jsonBCD],  [@abc],                     [$disagree.'Added Deneb; Removed Andromeda']],
  disagreeTwo => [[$jsonAC,  $wikiAB],   [qw(Andromeda Belladonna)], [$disagree.'Added Cassandra; Removed Belladonna']],
  # JSON bad, wikitext fine
  jsonMissing => [[$wikiABC, $jsonGone], [@abc], [$useWiki."Page \"$jsonTitle\" does not exist on-wiki"]],
  jsonAbsent  => [[$wikiABC],            [@abc], [$useWiki."No page \"$jsonTitle\" in query result"]],
  jsonNoRevs  => [[$wikiABC,  $jsonNoRev],   [@abc], [$useWiki."No revision data for page \"$jsonTitle\""]],
  jsonEmpty   => [[$wikiABC,  $jsonEmpty],   [@abc], [$useWiki.'No ArbCom members found']],
  jsonNobody  => [[$wikiABC,  $jsonNone],    [@abc], [$useWiki.'No ArbCom members found']],
  jsonBlank   => [[$wikiABC,  $jsonBlank],   [@abc], [$useWiki.'Missing data']],
  jsonObject  => [[$wikiABC,  $jsonObject],  [@abc], [$useWiki.'ArbCom members JSON is not an array']],
  jsonBadStat => [[$wikiABC,  $jsonBadStat], [@abc], [$useWiki.'ArbCom members JSON entry 0 (Andromeda) has unknown status "retired"']],
  jsonTooMany => [[$wikiABC,  $jsonMany],    [@abc], [$useWiki.'Found 16 ArbCom members, the max is 15']],
  jsonGone    => [[$jsonGone, $wikiABC],     [@abc], [$useWiki."Page \"$jsonTitle\" does not exist on-wiki"]],
  # Wikitext bad, JSON fine
  wikiMissing => [[$wikiGone, $jsonABC],  [@abc], [$useJSON."Page \"$wikiTitle\" does not exist on-wiki"]],
  wikiAbsent  => [[$jsonABC],             [@abc], [$useJSON."No page \"$wikiTitle\" in query result"]],
  wikiNoRevs  => [[$wikiNoRev, $jsonABC], [@abc], [$useJSON."No revision data for page \"$wikiTitle\""]],
  wikiSwap    => [[$wikiSwap, $jsonABC],  [@abc], [$useJSON.'No ArbCom members found']],
  wikiBlank   => [[$wikiBlank, $jsonABC], [@abc], [$useJSON.'Missing data']],
  wikiTooMany => [[$wikiMany, $jsonABC],  [@abc], [$useJSON.'Found 16 ArbCom members, the max is 15']],
  wikiGone    => [[$wikiGone, $jsonMix],  [@abc], [$useJSON."Page \"$wikiTitle\" does not exist on-wiki"]]
);

# Name => [pages in the response, expected error], for when neither page works
my %fails = (
  bothMissing => [[$wikiGone, $jsonGone],    "wikitext: Page \"$wikiTitle\" does not exist on-wiki; JSON: Page \"$jsonTitle\" does not exist on-wiki"],
  bothAbsent  => [[],                        "wikitext: No page \"$wikiTitle\" in query result; JSON: No page \"$jsonTitle\" in query result"],
  bothNobody  => [[$wikiSwap, $jsonEmpty],   'wikitext: No ArbCom members found; JSON: No ArbCom members found'],
  mixedErrors => [[$wikiMany, $jsonBadStat], 'wikitext: Found 16 ArbCom members, the max is 15; JSON: ArbCom members JSON entry 0 (Andromeda) has unknown status "retired"']
);

plan tests => 13 + (2 * scalar keys %cases) + scalar keys %fails;


# Bad data
my $response = makeResponse($wikiABC, $jsonABC);
like(exception {chooseArbCom()},                             qr/Missing data/, 'No response');
like(exception {chooseArbCom($response)},                    qr/Missing data/, 'No titles');
like(exception {chooseArbCom($response, $wikiTitle)},        qr/Missing data/, 'No JSON title');
like(exception {chooseArbCom($response, undef, $jsonTitle)}, qr/Missing data/, 'No wikitext title');

# Make sure each case matches users and warnings
foreach my $name (sort keys %cases) {
  my ($members, @warn) = chooseArbCom(makeResponse(@{$cases{$name}[0]}), $wikiTitle, $jsonTitle);
  is_deeply([sort keys %{$members}], $cases{$name}[1], "$name - members");
  is_deeply(\@warn,                  $cases{$name}[2], "$name - warnings");
}
# Make sure each fail fails properly
foreach my $name (sort keys %fails) {
  my $expected = "No usable ArbCom members; $fails{$name}[1]";
  like(exception {chooseArbCom(makeResponse(@{$fails{$name}[0]}), $wikiTitle, $jsonTitle)}, qr/\A\Q$expected\E at /, $name);
}

# The message here can vary, so just check the start
my ($members, @warn) = chooseArbCom(makeResponse($wikiABC, makePage($jsonTitle, '[{"user": "Andromeda"')), $wikiTitle, $jsonTitle);
is_deeply([sort keys %{$members}], [@abc], 'invalid JSON - members');
is(scalar @warn, 1, 'invalid JSON - one warning');
like($warn[0], qr/\A\Q$useWiki\EInvalid ArbCom members JSON: /, 'Invalid JSON - warning');


# Okay let's use some real data
my $realJSON = JSON::MaybeXS->new->decode(read_text('t/arbcom_members_response.json'))->{query}{pages}[0];
my @arbcom   = ('Aoidh', 'Asilvering', 'CaptainEek', 'Daniel', 'Elli', 'Girth Summit', 'Guerillero', 'HJ Mitchell', 'HouseBlaster', 'Izno', 'KrakatoaKatie', 'ScottishFinnishRadish', 'Sdrqaz', 'SilverLocust', 'Theleekycauldron');
# Make a wikitext page agreeing with it
($members, @warn) = chooseArbCom(makeResponse(makePage($wikiTitle, wikiText(@arbcom)), $realJSON), $wikiTitle, $jsonTitle);
is_deeply([sort keys %{$members}], \@arbcom, 'real JSON, agreeing wikitext - members');
is_deeply(\@warn,                  [],       'real JSON, agreeing wikitext - warnings');

# Pretend the Committee went from a wikitext-based list to the new JSON-based
# list.  Metaphorical, really!  List the old, the added, and the removed, then
# check that we get the right errors/disagreement messages.
my @oldArbs = ('Barkeep49', 'Beeblebrox', 'Cabayi', 'CaptainEek', 'Enterprisey', 'GeneralNotability', 'Guerillero', 'Izno', 'L235', 'Moneytrees', 'Opabinia regalis', 'Primefac', 'SilkTork', 'Wugapodes');
my @added   = ('Aoidh', 'Asilvering', 'Daniel', 'Elli', 'Girth Summit', 'HJ Mitchell', 'HouseBlaster', 'KrakatoaKatie', 'ScottishFinnishRadish', 'Sdrqaz', 'SilverLocust', 'Theleekycauldron');
my @removed = ('Barkeep49', 'Beeblebrox', 'Cabayi', 'Enterprisey', 'GeneralNotability', 'L235', 'Moneytrees', 'Opabinia regalis', 'Primefac', 'SilkTork', 'Wugapodes');
($members, @warn) = chooseArbCom(makeResponse(makePage($wikiTitle, read_text('t/arbcom_members.txt')), $realJSON), $wikiTitle, $jsonTitle);
is_deeply([sort keys %{$members}], \@oldArbs,                                                                   'real JSON, test wikitext - wikitext wins');
is_deeply(\@warn,                  [$disagree.'Added '.oxfordComma(@added).'; Removed '.oxfordComma(@removed)], 'real JSON, test wikitext - warning');

# Now pretend the wikitext is donezo, leaving the JSON to carry the load
($members, @warn) = chooseArbCom(makeResponse($wikiGone, $realJSON), $wikiTitle, $jsonTitle);
is_deeply([sort keys %{$members}], \@arbcom,                                                'real JSON, wikitext gone - members');
is_deeply(\@warn,                  [$useJSON."Page \"$wikiTitle\" does not exist on-wiki"], 'real JSON, wikitext gone - warnings');


## Basic helper subroutines for all the above mishegoss

# Ape AC/M wikitext content listing users
sub wikiText {
  my @users = @_;
  return join q{}, map {"#{{user|$_}}\n"} @users;
}

# Ape AC/M JSON page listing user, status pairs
sub jsonText {
  my @pairs = @_;
  my @entries;
  while (@pairs) {
    push @entries, {user => shift @pairs, status => shift @pairs};
  }
  return JSON::MaybeXS->new->encode(\@entries);
}

# Ape the bare minimum for the pages array in the return hash
sub makePage {
  my ($title, $content) = @_;
  return {title => $title, revisions => [{slots => {main => {content => $content}}}]};
}

# Ape the query result, aka filling in the pages array with the above
sub makeResponse {
  my @pages = @_;
  return {pages => \@pages};
}

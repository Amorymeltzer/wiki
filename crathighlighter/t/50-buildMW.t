#!/usr/bin/env perl
# Test and confirm the mediawiki object, mainly to confirm UA

use 5.036;

use MediaWiki::API ();

use AmoryBot::CratHighlighter qw(buildMW dieNice);
use Test::More;
use Test::Fatal qw(exception);

my $user        = 'AmoryBot';
my $agentString = 'MediaWiki::API/0.52';
my $libVersion  = AmoryBot::CratHighlighter->packageVersion;
my $shortUrl    = 'en-wp.org/wiki/User:';
# These are hardcoded in the library, but see note below about retry
my %opts = (agent => $user,
	    url   => 'https://en.wikipedia.org/w/api.php',
	    retry => 1,
	    delay => 300,
	    get   => 1,
	    error => \&answer
	   );

plan tests => 4 + 4 * (1 + scalar keys %opts);


# Bad object
like(exception {buildMW()},         qr/Missing MW object/,                 'no $mw');
like(exception {buildMW('string')}, qr/Wrong class, not 'MediaWiki::API'/, 'wrong class');

my $mw = new_ok('MediaWiki::API');

my $count = 1;
# Should make these more organized FIXME TODO
$mw = buildMW($mw, \%opts);
checkEntries($mw, \%opts);


# E, none of the above.  The retry_delay adjusts depending on $ENV{CRON} to be
# longer or shorter.  count is 2
{
  local $ENV{CRON} = 1;
  $mw = buildMW(MediaWiki::API->new());
  delete @opts{qw(agent error)};
  checkEntries($mw, \%opts);
}

{
  # In case CRON is set, like in the Toolforge testing environment
  delete local $ENV{CRON};

  # Just defaults, retry_delay will be 10.  count is 3
  $opts{delay} = 10;
  $mw = buildMW(MediaWiki::API->new());
  checkEntries($mw, \%opts);

  # Shorter retry_delay when run by hand
  is(buildMW(MediaWiki::API->new())->{config}{retry_delay}, 10, 'Interactive has shorter delay');
}

# Different defaults.  count is 4
$opts{url}   = 'asdasd';
$opts{retry} = '0';
$opts{delay} = 404;
$opts{get}   = '0';
$opts{agent} = 'Amorymeltzer';
$opts{error} = \&answers;
$mw          = buildMW(MediaWiki::API->new(), \%opts);
checkEntries($mw, \%opts);


sub checkEntries {
  my ($mwR, $opts) = @_;

  # Just to check we're still who we think we are
  isa_ok($mwR, 'MediaWiki::API', "\$mw $count");

  my $cfg = $mwR->{config};
  is($cfg->{api_url},      ${$opts}{url},   "api_url $count");
  is($cfg->{retries},      ${$opts}{retry}, "retries $count");

  if ($opts->{delay}) {
    is($cfg->{retry_delay},  ${$opts}{delay}, "retry_delay provided $count");
  } elsif ($ENV{CRON}) {
    is($cfg->{retry_delay},  300, "retry_delay long $count");
  } else {
    is($cfg->{retry_delay},  10, "retry_delay short $count");
  }

  is($cfg->{use_http_get}, ${$opts}{get},   "use_http_get $count");

  if ($opts->{error}) {
    is(&{$cfg->{on_error}}, $count == 1 ? 42 : 43, "on_error $count (42/43)");
  } else {
    # Defaults to dieNice (see 55-dieNice.t)
    $mwR->{error} = {code => 3, details => '42'};
    is(exception {&{$cfg->{on_error}}}, exception {dieNice($mwR)}, "on_error $count (dieNice)");

  }

  # Sigh
  my $agent = " $libVersion (via $agentString)";
  if ($opts{agent}) {
    $agent = "$opts{agent} ($shortUrl$opts{agent})".$agent;
  } else {
    $agent = "(library by $shortUrl".'Amorymeltzer)'.$agent;
  }
  is($mwR->{ua}->agent, $agent, "UA $count");
  note 'User agent: '.$mwR->{ua}->agent;

  $count++;
  return;
}

sub answer {
  return 42;
}

sub answers {
  return 43;
}

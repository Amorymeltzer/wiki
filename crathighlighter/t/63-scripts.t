#!/usr/bin/env perl
# Static checks on the live scripts.  Nothing here runs their main code

use 5.036;

use English;

use AmoryBot::CratHighlighter ();
use Test::More;
use File::Slurper qw(read_text);

plan tests => 5;

# Just do a simple compile check.  Tests and perlcritic should catch major
# things, but still, doesn't hurt.
foreach my $script (qw(cratHighlighterSubpages.pl gitSync.pl proveme.pl)) {
  my $output = `perl -Ilib -c "$script" 2>&1`;
  ok($CHILD_ERROR == 0, "$script compiles") or diag($output);
}

my $code = read_text('cratHighlighterSubpages.pl');
# Tests don't capture whether a library sub that is called is imported, and vice
# versa.  Perl::Critic stuff can--perl-imports does the latter (but is info aka
# low severity), and Perl::Critic::StricterSubs can do the former (but would be
# another dependency and has a lot of other baggage)--so let's try to fine them
# and make sure everything imported is available for import.
my ($list) = $code =~ /^use AmoryBot::CratHighlighter qw\(([^)]+)\);/m;
die 'No library import list found' if !$list;
my @imported = sort split q{ }, $list;
my @called   = grep {$code =~ /(?<!->)\b$_\(/} sort @AmoryBot::CratHighlighter::EXPORT_OK;
is_deeply(\@imported, \@called, 'Imports all exported from library');

# MediaWiki::API only does errors with the legacy bc format, so make sure we're
# not specifying it; see also the POD for apiWarnings.
unlike($code, qr/\berrorformat\b/, 'errorformat not set');

#!/usr/bin/env perl

use 5.036;

use File::Slurper qw(read_text);
use JSON::MaybeXS ();

use AmoryBot::CratHighlighter qw(getPageContent);
use Test::More tests => 14;
use Test::Fatal qw(exception);

# Bad data
like(exception {getPageContent()},   qr/Missing data/,                 'No data');
like(exception {getPageContent({})}, qr/No page data in query result/, 'No pages in query response');
my $missing = {pages => [{ns => 2, title => 'User:Amorymeltzerzzz', missing => 1}]};
like(exception {getPageContent($missing)}, qr/No revision data in page query result/, 'No revisions in page query response');

# Single-page response aka botShutoffs
is(testFile('t/bot_allclear.json'), '42', 'single page');

# Multi-page response aka arbcom content.  The page content is itself JSON so
# we're decoding JSON to get content which needs decoding.
my $multiReturn = JSON::MaybeXS->new->decode(read_text('t/file.json'))->{query};
my @users       = sort keys %{JSON::MaybeXS->new->decode(testFile('t/file.json'))};
is_deeply(\@users, ['Barkeep49', 'Beeblebrox', 'Cabayi', 'CaptainEek', 'Enterprisey', 'GeneralNotability', 'Guerillero', 'Izno', 'L235', 'Moneytrees', 'Primefac', 'SilkTork', 'Wugapodes'], 'first of multiple pages (arbcom)');


# Check there scenario where there is more than one page being queried, so we
# have more than one title in the response.  We can't rely on the order, so we
# must use the title rather than position
my $pageA = makePage('Page A', 'content A');
my $pageB = makePage('Page B', 'content B');
is(getPageContent({pages => [$pageA, $pageB]}, 'Page B'), 'content B', 'By title');
is(getPageContent({pages => [$pageB, $pageA]}, 'Page B'), 'content B', 'By title, swapped');
is(getPageContent({pages => [$pageA, $pageB]}),           'content A', 'No title defaults to first');

# Bad data, by title
like(exception {getPageContent({pages => [$pageA]},                            'Page C')}, qr/No page "Page C" in query result/,     'Title not in response');
like(exception {getPageContent({},                                             'Page A')}, qr/No page "Page A" in query result/,     'Title but no pages exist');
like(exception {getPageContent({pages => [{title => 'Page C', missing => 1}]}, 'Page C')}, qr/Page "Page C" does not exist on-wiki/, 'Title but page is missing');
like(exception {getPageContent({pages => [{title => 'Page C'}]},               'Page C')}, qr/No revision data for page "Page C"/,   'Title but page has no revisions');

# Real data: in t/file.json, AC is first and OS is last
like(getPageContent($multiReturn, 'User:AmoryBot/crathighlighter.js/oversight.json'), qr/Doug Weller/, 'Real data title');
unlike(getPageContent($multiReturn), qr/Doug Weller/, 'Real data no title');


# Minimal page hash, as if returned from the API
sub makePage {
  my ($title, $content) = @_;
  return {title => $title, revisions => [{slots => {main => {content => $content}}}]};
}

# Read in the JSON and process it a la the main script
sub testFile {
  my $fileJSON = read_text(shift);

  my $pageReturn = JSON::MaybeXS->new->decode($fileJSON)->{query};

  return getPageContent($pageReturn);
}

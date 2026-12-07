#!/usr/bin/env perl

use 5.036;

use File::Slurper qw(read_text);
use JSON::MaybeXS ();

use AmoryBot::CratHighlighter qw(getPageContent);
use Test::More tests => 15;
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
my $jsonTemplate = JSON::MaybeXS->new(canonical => 1, indent => 1, space_after => 1);
my $acContent = testFile('t/file.json', 'User:AmoryBot/crathighlighter.js/arbcom.json');
my @users       = keys %{$jsonTemplate->decode($acContent)};
is_deeply([sort @users], ['Barkeep49', 'Beeblebrox', 'Cabayi', 'CaptainEek', 'Enterprisey', 'GeneralNotability', 'Guerillero', 'Izno', 'L235', 'Moneytrees', 'Primefac', 'SilkTork', 'Wugapodes'], 'one of multiple pages (arbcom)');


# Check the scenario where there is more than one page being queried, so we have
# more than one title in the response.  We can't rely on the order, so we must
# use the title rather than position
my $pageA = makePage('Page A', 'content A');
my $pageB = makePage('Page B', 'content B');
is(getPageContent({pages => [$pageA, $pageB]}, 'Page B'), 'content B', 'By title');
is(getPageContent({pages => [$pageB, $pageA]}, 'Page B'), 'content B', 'By title, swapped');
is(getPageContent({pages => [$pageA]}), 'content A', 'No title but only');
like(exception {getPageContent({pages => [$pageA, $pageB]})}, qr/Multiple pages \(2\) in query result, title is required/, 'No title, several pages');

# Bad data by title
like(exception {getPageContent({pages => [$pageA]},                            'Page C')}, qr/No page "Page C" in query result/,     'Title not in response');
like(exception {getPageContent({},                                             'Page A')}, qr/No page "Page A" in query result/,     'Title but no pages exist');
like(exception {getPageContent({pages => [{title => 'Page C', missing => 1}]}, 'Page C')}, qr/Page "Page C" does not exist on-wiki/, 'Title but page is missing');
like(exception {getPageContent({pages => [{title => 'Page C'}]},               'Page C')}, qr/No revision data for page "Page C"/,   'Title but page has no revisions');

# Real data: in t/file.json, AC is first and OS is last
my $multiReturn = $jsonTemplate->decode(read_text('t/file.json'))->{query};
like(getPageContent($multiReturn, 'User:AmoryBot/crathighlighter.js/oversight.json'), qr/Doug Weller/,                          'Real data title');
like(exception {getPageContent($multiReturn)},                                        qr/Multiple pages \(4\) in query result/, 'Real data no title is error when more than one page');


# Minimal page hash, as if returned from the API
sub makePage {
  my ($title, $content) = @_;
  return {title => $title, revisions => [{slots => {main => {content => $content}}}]};
}

# Read in the JSON and process it a la the main script, providing the page title
# if relevant aka there's more than one
sub testFile {
  my ($file, $title) = @_;
  my $fileJSON = read_text($file);

  my $pageReturn = JSON::MaybeXS->new->decode($fileJSON)->{query};

  return getPageContent($pageReturn, $title);
}

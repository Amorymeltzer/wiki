#!/usr/bin/env perl
# Test the check that an edit actually went through

use 5.036;

use File::Slurper qw(read_text);
use JSON::MaybeXS ();

use AmoryBot::CratHighlighter qw(checkEditResponse);
use Test::More tests => 10;
use Test::Fatal qw(exception);

my $title = 'User:AmoryBot/crathighlighter.js/sysop.json';

# Bad data
like(exception {checkEditResponse()},                                qr/Missing data/,                      'No data');
like(exception {checkEditResponse({edit => {result => 'Success'}})}, qr/Missing data/,                      'No title');
like(exception {checkEditResponse(undef, $title)},                   qr/No edit response for "\Q$title\E"/, 'No response');


is(exception {checkEditResponse({edit => {result => 'Success', nochange => 1}}, $title)}, undef, 'Success');
# Try a real one
my $live = JSON::MaybeXS->new->decode(read_text('t/edit_warnings.json'));
# Turns out success doesn't require the title to match, which, I dunno, doesn't
# matter but feels wrong?
is(exception {checkEditResponse($live, 'lol this should matter')}, undef, 'Success file');

# Baddies
my %fails = (
  codeInfo => [{result => 'Failure', code => 'abusefilter-disallowed', info => 'Disallowed by filter'}, 'Failure (abusefilter-disallowed: Disallowed by filter)'],
  infoOnly => [{result => 'Failure', info => 'Just info'},                                              'Failure (Just info)'],
  captcha  => [{result => 'Failure', captcha => {type => 'image'}},                                     'Failure'],
  noResult => [{},                                                                                      'no result']
);
foreach my $name (sort keys %fails) {
  my ($edit, $reason) = $fails{$name}->@*;
  my $expected = qq{Edit of "$title" did not succeed: $reason};
  like(exception {checkEditResponse({edit => $edit}, $title)}, qr/\A\Q$expected\E at /, $name);
}
# Like the last but no edit key
like(exception {checkEditResponse({}, $title)}, qr/Edit of "\Q$title\E" did not succeed: no result /, 'No edit in result');

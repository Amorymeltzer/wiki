#!/usr/bin/env perl
# Test assembly of all the groups

use 5.036;

use AmoryBot::CratHighlighter qw(buildGroups);
use Test::More tests => 12;
use Test::Fatal qw(exception);

my @rights = qw(bureaucrat suppress sysop);
my @local  = (makeUser('Andromeda', qw(bureaucrat sysop)), makeUser('Belladonna', qw(suppress sysop)));
# Looks a little more obvious how these don't match
my $stewRef   = [{name => 'Cassandra'}];
my $acMembers = {Deneb => 1};

# Bad data
like(exception {buildGroups()},                            qr/Missing data/, 'No localRef');
like(exception {buildGroups(\@local)},                     qr/Missing data/, 'No rightsRef');
like(exception {buildGroups(\@local, \@rights)},           qr/Missing data/, 'No stewRef');
like(exception {buildGroups(\@local, \@rights, $stewRef)}, qr/Missing data/, 'No acMembers');

# Empty group?  Die while snitching
like(exception {buildGroups([$local[0]], \@rights, $stewRef, $acMembers)}, qr/No members found for: oversight /,                    'No oversight');
like(exception {buildGroups([$local[1]], \@rights, $stewRef, $acMembers)}, qr/No members found for: bureaucrat /,                   'No crat');
like(exception {buildGroups(\@local,     \@rights, [],       $acMembers)}, qr/No members found for: steward /,                      'No steward');
like(exception {buildGroups(\@local,     \@rights, $stewRef, {})},         qr/No members found for: arbcom /,                       'No arbcom');
like(exception {buildGroups([],          \@rights, $stewRef, $acMembers)}, qr/No members found for: bureaucrat, oversight, sysop /, 'Several missing');


my ($groupsData, $groups) = buildGroups(\@local, \@rights, $stewRef, $acMembers);
is_deeply($groups, [qw(arbcom bureaucrat oversight sysop steward)], 'Groups');
is_deeply(
  $groupsData,
  { arbcom     => {Deneb      => 1},
    bureaucrat => {Andromeda  => 1},
    oversight  => {Belladonna => 1},
    sysop      => {Andromeda  => 1, Belladonna => 1},
    steward    => {Cassandra  => 1}
  },
  'Group members'
);
is_deeply(\@rights, [qw(bureaucrat suppress sysop)], 'Rights left alone');



# Try to make a user as if from the allusers list, with * and user, and whatever
# groups they're supposed to have
sub makeUser {
  my ($name, @groups) = @_;
  return {name => $name, groups => [qw(* user), @groups]};
}

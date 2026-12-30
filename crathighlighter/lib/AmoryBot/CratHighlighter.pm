package AmoryBot::CratHighlighter;

use 5.036;

use English;
use autodie qw(close);
use Carp    qw(carp croak);
use POSIX   qw(strftime);

# Used in buildNote and createEmail
use List::Util qw(uniqstr);
# Used in decodeJSON, encodeJSON, findArbComJSON, and checkEditResponse
use JSON::MaybeXS ();

=head1 NAME

AmoryBot::CratHighlighter

=head1 VERSION

Version 0.8.19

=cut

our $VERSION = '0.8.19';

# Actually allow methods to be exported
use Exporter 'import';
our @EXPORT_SCRIPT = qw(apiWarnings botShutoffs buildEditSummary buildGroups buildMW changeSummary checkEditResponse chooseArbCom cmpJSON configLogging createEmail encodeJSON decodeJSON fetchAllUsers mapGroups processPagesData withTimestamp);
our @EXPORT_DEBUG  = qw(buildNote   dieNice     emptyGroups findArbComJSON findArbComMembers findLocalGroupMembers findStewardMembers getPageContent mwErrorMessage oxfordComma);
our @EXPORT_OK     = (@EXPORT_SCRIPT, @EXPORT_DEBUG);
our %EXPORT_TAGS   = (script => \@EXPORT_SCRIPT, debug => \@EXPORT_DEBUG, all => \@EXPORT_OK);


# Common error messages
my $errData = 'Missing data';
my $errPage = 'No page data in query result';

# Maximum number of Committee members.  Potentially changed any given year as a
# result of the latest [[WP:ACERFC]].  Used in findArbComMembers to warn if we
# get too many because of formatting changes.
my $maxArbs = 15;

# Template for generating JSON, sorted and prettyish.  See note in decodeJSON
# regarding allow_nonref
my $jsonTemplate = JSON::MaybeXS->new(canonical => 1, indent => 1, space_after => 1, allow_nonref => 0);

# MediaWiki truncates edit summaries at 497 to allow for '...'
my $maxSummary = 497;

=head1 EXPORTS

=over 2

=item * L</processPagesData>

=item * L</findStewardMembers>

=item * L</findLocalGroupMembers>

=item * L</buildGroups>

=item * L</findArbComMembers>

=item * L</findArbComJSON>

=item * L</chooseArbCom>

=item * L</cmpJSON>

=item * L</encodeJSON>

=item * L</decodeJSON>

=item * L</changeSummary>

=item * L</buildEditSummary>

=item * L</oxfordComma>

=item * L</mapGroups>

=item * L</buildNote>

=item * L</createEmail>

=item * L</botShutoffs>

=item * L</buildMW>

=item * L</configLogging>

=item * L</withTimestamp>

=item * L</fetchAllUsers>

=item * L</getPageContent>

=item * L</mwErrorMessage>

=item * L</apiWarnings>

=item * L</checkEditResponse>

=item * L</emptyGroups>

=item * L</dieNice>

=back

=head1 SUBROUTINES/METHODS

=head2 findStewardMembers

=cut

# Stewards are "simple" thanks to map and simple (one-group) structure
sub findStewardMembers {
  my $stewardData = shift;
  croak $errData if !$stewardData;

  return map {$_->{name} => 1} $stewardData->@*;
}

=head2 findLocalGroupMembers

=cut

# Loop through each user's data and figure out what groups they've got.  Far
# from perfect; ideally I wouldn't use the @localHashes/$localData, but until I
# stop overwriting data on the continue, then it's a necessary hack.
sub findLocalGroupMembers {
  my ($localData, $rightsRef) = @_;
  croak $errData if (!$localData || !$rightsRef);

  my %dataHash;
  # Limit to the groups in question then add that user to the lookup for each
  my %interestedGroups = map {$_ => 1} @{$rightsRef};
  foreach my $userHash (@{$localData}) {
    # The hash lookup is so fast that the savings of doing an array slice here
    # aren't as much as one might think, but we are going through a half-dozen
    # groups for around a thousand users, so it does shake out to be worth it to
    # remove the two leading and uninteresting groups (* and user).  Previously,
    # I removed the first three uninteresting groups, to include autoconfirmed
    # as well, but that's not 100% reliable.  There used to be an "Edit filter"
    # "user" that existed and had sysop rights without autoconfirmed, meaning it
    # would get removed.  There *are* several bots with sysop rights; those get
    # taken care of, because while they don't have autoconfirmed, they *do* have
    # bot, which gets removed instead.  Still, that's kind of fragile, and one
    # can imagine some annoying future where administrator replaces sysop or
    # some other such thing.  It's faster to do 3 and just add in the "Edit
    # filter" user as I did before, but this feels safer and more widely
    # applicable, and things are fast enough.
    foreach my $group (@{$userHash->{groups}}[2 .. $#{$userHash->{groups}}]) {
      $dataHash{$group}{$userHash->{name}} = 1 if $interestedGroups{$group};
    }
  }

  # Rename suppress to oversight, sigh
  $dataHash{oversight} = delete $dataHash{suppress};

  return %dataHash;
}


=head2 buildGroups

Put together the pieces to create the list of every group's members.  Takes in
local user data (coming in from L</fetchAllUsers>) and the list of rights then
passes them to L</findLocalGroupMembers>; sends steward data through
L</findStewardMembers>; and then just passes along the already-determined
Arbitration Committee members.

Returns a hash reference with the data (basically JSON as hash of hashes) and an
array reference of group names, croaking if any group has no members.

=cut

sub buildGroups {
  my ($localRef, $rightsRef, $stewRef, $acMembers) = @_;
  croak $errData if (!$localRef || !$rightsRef || !$stewRef || !$acMembers);

  # Go through each local group and find the people (technically the other way
  # around)
  my %groupsData = findLocalGroupMembers($localRef, $rightsRef);
  # Stewards easy
  $groupsData{steward} = {findStewardMembers($stewRef)};
  # ArbCom basically already done above
  $groupsData{arbcom} = $acMembers;

  my @rights = ('arbcom', $rightsRef->@*, 'steward');

  # Rename suppress to oversight
  s/suppress/oversight/ for @rights;

  # Make sure nothing is empty, that'd be an error most likely
  my @empty = emptyGroups(\%groupsData, \@rights);
  croak 'No members found for: '.join q{, }, @empty if @empty;

  # Need to return references since we're doing hash and array
  return (\%groupsData, \@rights);
}


=head2 findArbComMembers

Process each line of the specific ArbCom page's content to get the users listed.
Returns a reference to a hash.  Like L</findArbComJSON>, complains if more than
the expected number of members is found, as that's likely a parsing issue; Gotta
check in with [[WP:ACERFC]] now and then, though.

=cut

sub findArbComMembers {
  my $templateText = shift;
  croak $errData if !$templateText;

  # Remove any hidden comments, just in case they hide any trigger words.
  # Unlikely historically, but hey, you never know!
  $templateText =~ s/<!--.*?(?:-->|\z)//gs;

  my %tmpData;
  for (split /^/, $templateText) {
    # The acutal users, generously spaced with an optional leading colon.  The
    # template can also pass the parameter explicitly, via 1= or User=, although
    # to-date this has never happened?
    if (/^:?#\s*\{\{\s*[Uu]ser\s*\|\s*(?:(?:1|[Uu]ser)\s*=\s*)?([^|}]+?)\s*\}\}/) {
      # Ensure we canonicalize the username, replacing underscores with spaces
      # and making sure the first character is uppercased
      $tmpData{ucfirst $1 =~ tr/_/ /r} = 1;
    } elsif (%tmpData && /\b(?:elect(?:ed)?|outgoing|incoming)\b/i) {
      # Avoid listing former Arbs or Arbs-elect, which are occasionally found at
      # the bottom of the list during transitionary periods.  Once we've made it
      # past the first member, any mention of these is (likely) (hopefully!)
      # just the heading for a group that isn't currently sitting.  Optioning on
      # %tmpData skips the intro text, which has/can have a hidden comment that
      # mucks up the text there.  Previously this used markup--something like
      # /(?:\{\{|<)big[\|>]\{\{xtn/-- as the regex, rather than words, but that
      # changed several times in the past, and clerks should feel free to do so
      # as they are wont to.  In theory, we could add another elsif (/^:?#/)to
      # catch and croak for anything that specifically isn't a user template,
      # but maybe that's overkill.
      last;
    }
  }

  # Die if we have too many Arbs, probably a case of styling changes
  my $count = keys %tmpData;
  croak "Found $count ArbCom members, the max is $maxArbs" if $count > $maxArbs;

  return \%tmpData;
}


=head2 findArbComJSON

Process the content of the JSON page listing ArbCom members: an array of
objects, each with a C<user> and a C<status>, counting only members that are
C<active> or C<inactive> as seated, ignoring anyone with the C<elect> status.
Any other status croaks rather than guess, as does anything not shaped as
expected.  Like L</findArbComMembers>, complains if more than the expected
number of members is found, as that's likely a filtering issue; gotta check in
with [[WP:ACERFC]] now and then, though.

=cut

sub findArbComJSON {
  my $jsonText = shift;
  croak $errData if !$jsonText;

  my $entries;
  if (!eval {$entries = $jsonTemplate->decode($jsonText); 1}) {
    chomp(my $err = $EVAL_ERROR);
    croak "Invalid ArbCom members JSON: $err";
  }
  croak 'ArbCom members JSON is not an array' if ref $entries ne 'ARRAY';

  my %tmpData;
  # Only count seated members
  my %arbStatus = (active => 1, inactive => 1, elect => 0);
  # Try to be rather thorough at each possible error
  foreach my $idx (0 .. $#{$entries}) {
    my $entry = $entries->[$idx];
    croak "ArbCom members JSON entry $idx is not an object" if ref $entry ne 'HASH';

    my ($user, $status) = $entry->@{qw(user status)};
    ## no critic (ProhibitRefProtoOrProto).  Close but no cigar!
    croak "ArbCom members JSON entry $idx has no user" if !defined $user || ref $user || $user !~ /\S/;

    # Remove stray whitespace and underscores, ensure uppercased
    $user =~ tr/_/ /;
    $user =~ s/^\s+|\s+$//g;
    $user = ucfirst $user;

    croak "ArbCom members JSON entry $idx ($user) has no status" if !defined $status;
    croak "ArbCom members JSON entry $idx ($user) has unknown status \"$status\"" if !exists $arbStatus{$status};

    # Count if valid status.  Also means there's no issue if someone is listed
    # more than once?
    $tmpData{$user} = 1 if $arbStatus{$status};
  }

  # Die if we have too many Arbs, probably a case of the status filtering
  my $count = keys %tmpData;
  croak "Found $count ArbCom members, the max is $maxArbs" if $count > $maxArbs;

  return \%tmpData;
}


=head2 chooseArbCom

Serve as a bridge between two different methods for determining the makeup of
ArbCom.  Basically, tries to make a call about the seated membership of ArbCom
given both the wikitext JSON members pages.  Parses a single query result with
both L</findArbComMembers> and L</findArbComJSON>, and returns a hashref of
members, along with any warnings worth logging or noting.  Currently uses the
wikitext page as the authoritative version:

=over 2

=item * Both methods work and agree: the members, no warnings.

=item * Both fine but different: the wikitext members, a warning with how the
JSON differs.

=item * One fails: the members from the other, with a warning of why the failure
happened.

=item * Both fail: croaks with both reasons.

=back

Currently uses a private method, C<_tryArbCom>, to try each method in turn and
capture any errors that come in.

=cut

sub chooseArbCom {
  my ($queryRef, $wikiTitle, $jsonTitle) = @_;
  # Literally the whole point is checking everything
  croak $errData if (!$queryRef || !$wikiTitle || !$jsonTitle);

  # Do I have to do this syntax?  I always feel weird passing subroutines.
  # Could just pass the format and have _tryArbCom pick, but do within an eval,
  # which is even more awkward?  This is fine.
  my ($wiki, $wikiErr) = _tryArbCom($queryRef, $wikiTitle, \&findArbComMembers);
  my ($json, $jsonErr) = _tryArbCom($queryRef, $jsonTitle, \&findArbComJSON);

  if ($wiki) {
    return ($wiki, "ArbCom JSON unusable, using wikitext: $jsonErr") if !$json;

    my ($differs, $added, $removed) = cmpJSON($json, $wiki);
    return ($wiki) if !$differs;
    return ($wiki, 'ArbCom pages disagree, using wikitext.  JSON vs wikitext: '.changeSummary($added, $removed));
  }
  return ($json, "ArbCom wikitext unusable, using JSON: $wikiErr") if $json;

  croak "No usable ArbCom members; wikitext: $wikiErr; JSON: $jsonErr";
}

# Helper subroutine to run one method of getting Committee membership, capturing
# errors and returning if things don't work
sub _tryArbCom {
  my ($queryRef, $title, $parser) = @_;

  my $members;
  if (!eval {$members = $parser->(getPageContent($queryRef, $title)); 1}) {
    chomp(my $err = $EVAL_ERROR);
    # Remove the "at file line N." noise, I'm after the other stuff
    $err =~ s/ at \S+ line \d+\.?\z//;
    return (undef, $err);
  }
  return (undef, 'No ArbCom members found') if !scalar keys %{$members};

  return ($members);
}


=head2 processPagesData

=cut

# Build hash of array with per page title, content, and last edited time.
# Requires the query to have been done with formatversion=2
sub processPagesData {
  my $contentRef = shift;
  croak $errData if !$contentRef;

  my $pages = $contentRef->{query}->{pages};
  croak $errPage if !$pages || !scalar @{$pages};

  my %returnData;
  # This monstrosity results in an array where each item is an array of hashes:
  ## title     -> > also used as the hash key
  ## revisions -> array containing one item, which is a hash, which has keys:
  ### timestamp -> time last edited
  ### slots, which is a dumbfuck construct for rvslots, which has:
  #### content   -> full page content
  # With the final result being:
  ## title => [title, content, timestamp]
  # Just awful.  Then again, it could be made even worse!  Worth noting that it
  # should be pretty fast, since it's just reformatting data that's already
  # present, rather than going through each user or anything like that.
  foreach my $pageHash ($pages->@*) {
    # Use full title as the key, since there may be multiple pages, not
    # necessarily tied to the same <group>.json pattern, meaning we can't
    # guarantee getting the group name from each title
    my $title = $pageHash->{title};

    croak "Page \"$title\" does not exist on-wiki" if $pageHash->{missing};
    # Technically possible once we've passed the above?  I think?
    my $revisionsRef = $pageHash->{revisions};
    croak "No revision data for page \"$title\"" if !$revisionsRef;

    my @revisions = $revisionsRef->@*;
    # rvslots is so dumb
    $returnData{$title} = [$title, $revisions[0]->{slots}{main}{content}, $revisions[0]->{timestamp}];
  }

  return %returnData;
}

=head2 cmpJSON

Compare hash from the query with the hash from the file's JSON object, returning
whether they are equal or not, along with arrayRefs of the names added and
removed to and from the JSON object.

=cut

sub cmpJSON {
  my ($queryRef, $objectRef) = @_;
  croak $errData if (!$queryRef || !$objectRef);

  croak 'queryRef not a hashref'  if ref $queryRef ne 'HASH';
  croak 'objectRef not a hashref' if ref $objectRef ne 'HASH';

  # Check who is in one list and not the other.  Only presence matters (not that
  # values are ever anything other than 1), and this way neither hash is
  # modified.  There are some ways to short-circuit things and speed up an
  # initial check, but the downstream processing ends up being slower.
  my @added   = sort grep {!exists $objectRef->{$_}} keys $queryRef->%*;
  my @removed = sort grep {!exists $queryRef->{$_}} keys $objectRef->%*;

  # Perl's own truthiness, so q{} or 1
  return (!!(@added || @removed), \@added, \@removed);
}

=head2 encodeJSON

Encode a hashref as JSON, sorted and prettified as per template: C<canonical>,
C<indent>, C<space_after>; a counterpart to L</decodeJSON>.  Used mainly to
encode group members for on-wiki pages and local files.

Uses C<encode> rather than C<encode_json> from JSON::MaybeXS since File::Slurper
and MediaWiki::API both give and take characters, not UTF-8 bytes.

=cut

sub encodeJSON {
  my $groupRef = shift;
  croak $errData if !$groupRef;
  croak 'groupRef not a hashref' if ref $groupRef ne ref {};

  return $jsonTemplate->encode($groupRef);
}

=head2 decodeJSON

Decode some JSON into a hash reference; a counterpart to L</encodeJSON>.
Requires the second parameter C<$label> to name the file name or page title in
any error or warning (this is maybe overkill?  But helpful!).  If the text is
missing or empty, it will croak unless an optional third parameter is provided,
in which case it will simply act as if the JSON was empty and return an empty
hash; otherwise invalid JSON will croak.

Uses C<decode> rather than C<decode_json> from JSON::MaybeXS since File::Slurper
and MediaWiki::API both give and take characters, not UTF-8 bytes.

=cut

sub decodeJSON {
  my ($text, $label, $init) = @_;
  croak $errData if !defined $label;

  # Missing, empty, or whitespace-only
  if (!defined $text || $text !~ /\S/) {
    croak "$label is missing or empty" if !$init;

    carp "$label is missing or empty, treating as {}";
    return {};
  }

  my $dataRef;

  # Okay, so.  JSON::MaybeXS tries to use Cpanel::JSON::XS, then JSON::XS, then
  # finally JSON::PP.  All of these enable allow_nonref by default--which allows
  # bare scalars like null or true, accepting any valid JSON value, not just
  # Perl references--as of versions: 4.42 (2026-06-27), 4.0 (2018-11-16), and
  # 4.0 (2018-12-07), respectively.  Toolforge Cpanel::JSON::XS is version 4.37
  # (pre-change) but the Kubernetes image jobs run on Cpanel::JSON::XS version
  # 4.83 (post-change).  So there's a difference in how these things get
  # handled.  We default to turning it off, since it's maybe slightly better,
  # but also we don't need this to treat those values as valid.
  eval {$dataRef = $jsonTemplate->decode($text); 1} or croak "$label is not valid JSON: $EVAL_ERROR";
  croak "$label is not a hashRef" if ref $dataRef ne 'HASH';

  return $dataRef;
}

=head2 changeSummary

Write a summary of added/removed users from the provided array references.  Uses
oxfordComma below for proper grammar.  Used as the basis for the on-wiki edit
summary and for the emailed note.  Optional third parameter indicates when a
file has been created, so just report the count, rather than list everybody.
Shouldn't happen outside of testing or major errors.

=cut

sub changeSummary {
  my ($addedRef, $removedRef, $init) = @_;
  # Empty arrays are okay, but missing arrays are not!
  croak $errData if (!$addedRef || !$removedRef);

  # Starting over from nothing means everyone looks new, so just count them
  # rather than report every name.  Hopefully never used!
  if ($init) {
    my $count = scalar $addedRef->@*;
    return "Created with $count user".($count == 1 ? q{} : 's');
  }

  my $change = q{};

  if (scalar $addedRef->@*) {
    $change .= 'Added '.oxfordComma($addedRef->@*);
  }
  if (scalar $removedRef->@*) {
    $change .= '; ' if length $change;
    $change .= 'Removed '.oxfordComma($removedRef->@*);
  }

  return $change;
}

=head2 buildEditSummary

Build up an edit summary for edits on the wiki with a string from
L</changeSummary>, the number of users in the group, and a link to indicate this
is a bot edit.  Tries not to go over the maximum length of 500.

=cut

sub buildEditSummary {
  my ($summary, $count, $botLink) = @_;
  croak "$errData for edit summary" if (!$summary || !$count || !$botLink);

  # Multifaceted and overly-verbose edit summaries are the best!
  my $head = 'Update: ';
  my $tail = " ($count total) ([[$botLink|bot edit]])";

  # Trim the list
  my $room = $maxSummary - length $head.$tail;
  if (length $summary > $room) {
    my $keep = $room - length ', ...';
    $summary =~ s/\A(.{0,$keep})[,;].*/$1, .../s;
  }
  return $head.$summary.$tail;
}

=head2 oxfordComma

=cut

sub oxfordComma {
  my @list = @_;
  if (scalar @list < 3) {
    return join ' and ', @list;
  }
  my $end = pop @list;
  return join(', ', @list).", and $end";
}

=head2 mapGroups

=cut

# The lookup hash, pulled out since it's used repeatedly
my %lookup = (arbcom            => 'AC',
	      bureaucrat        => 'B',
	      oversight         => 'OS',
	      checkuser         => 'CU',
	      'interface-admin' => 'IA',
	      sysop             => 'SYS',
	      steward           => 'SW'
	     );
# Map a marker of the group in question onto an array or string

# Should rework/rewrite this.  Currently it's only being used to append the list
# it returns to a given array.  Could take the array as a third parameter?
# Ugh. But maybe better.  Or just return an array?  Easy to set as array.
# Anyway, should figure something out. FIXME TODO
sub mapGroups {
  my ($group, $usersRef) = @_;
  croak $errData if !$group;

  my $code = $lookup{$group} or croak "Group \"$group\" not found in lookup";

  # String
  return $code if !$usersRef;
  # Array
  return map {"$_ ($code)"} @{$usersRef};
}


=head2 buildNote

=cut

sub buildNote {
  my ($message, $listRef) = @_;
  croak $errData if !$listRef;

  return q{} if !scalar @{$listRef};

  return "\t$message: ".oxfordComma(uniqstr @{$listRef});
}


=head2 createEmail

=cut

# Report final status.  Each item should already be logged above in the main
# loop, this is just to trigger an update on changes when run on the kubernetes
# schedule.  Probably not needed, but I like having the updates.  Could put it
# behind a flag?  Final parameter is just if there's warnings.  A lot of
# parameters here, too many? FIXME TODO
sub createEmail {
  my ($localRef, $wikiRef, $changeRef, $skipPush, $warnRef) = @_;
  croak $errData if (!$localRef || !$wikiRef);

  # The lists only exist if something was put into them, so missing means empty
  my %change = map {$_ => $changeRef->{$_} // []} qw(createdFiles addedFiles removedFiles addedPages removedPages);

  my $updateNote = 'CratHighlighter updates';
  my $short;
  # Include pages changed if pushing and available.  Maybe I should always have
  # *something* here?  Really clutching at straws though, so prob not worth it
  if (!$skipPush && scalar @{$wikiRef}) {
    $short       = join q{ }, map {mapGroups($_)} @{$wikiRef};
    $updateNote .= " ($short)";
  }
  # Maybe remove these if there's nothing else to be added FIXME TODO
  $updateNote .= "\n\n";

  # Show any API warnings ahead of any details, but only once for each
  if ($warnRef && scalar @{$warnRef}) {
    $updateNote .= join("\n", 'Warnings:', map {"\t$_"} uniqstr @{$warnRef})."\n\n";
  }


  # Local changes
  my $local = @{$localRef};
  if ($local) {
    $short = join q{ }, map {mapGroups($_)} @{$localRef};
    # Remove empty items then add to the note
    $updateNote .= join "\n", grep {$_ ne q{}} ("Files: $local updated ($short)", buildNote('Created', $change{createdFiles}), buildNote('Added', $change{addedFiles}), buildNote('Removed', $change{removedFiles}));

  }

  # Notify on pushed changes
  my $wiki = @{$wikiRef};
  if ($wiki) {
    $updateNote .= "\n" if $local;
    $updateNote .= "Pages: $wiki ";
    $short       = join q{ }, map {mapGroups($_)} @{$wikiRef};
    if (!$skipPush) {
      # Remove empty items then add to the note
      $updateNote .= join "\n", grep {$_ ne q{}} ("updated ($short)", buildNote('Added', $change{addedPages}), buildNote('Removed', $change{removedPages}));
    } else {
      $updateNote .= "not updated ($short)";
    }
  }

  return $updateNote;
}


=head2 botShutoffs

=cut

# Make sure the bot behaves nicely.  The actual query is in the main script,
# where MediaWiki::API and Log::Log4perl are available; this is just to process
# the data and to produce errors for proper logging.
sub botShutoffs {
  my $json = shift;
  return 'No data' if !$json;

  my $botCheckReturnQuery = $json->{query};

  # Manual shutoff; confirm bot should actually run.  Quick check that the page
  # exists, otherwise getPageContent croaks, which fine, stops things, but means
  # this won't end up in the log
  my $page = $botCheckReturnQuery->{pages}[0];
  return 'DISABLED on-wiki' if $page->{missing};
  # Okay now check the content
  my $checkContent = getPageContent($botCheckReturnQuery);
  if (!$checkContent || $checkContent ne '42') {
    return 'DISABLED on-wiki';
  }

  # Automatic shutoff: user has talkpage messages.  Unlikely as it redirects to
  # my main talk page, which I *don't* want to be an autoshutoff.
  my $userNotes = $botCheckReturnQuery->{userinfo}->{messages};
  if ($userNotes) {
    return 'User has talkpage message(s)';
  }
  return;
}

=head2 packageVersion

Mostly just to make testing easier, but used below to wrap package name and
version together for the user agent

=cut

sub packageVersion {
  my ($class) = @_;
  # Don't need ref($classOrObj) since no ->new() method (yet?)
  return $class.q{/}.$class->VERSION;
}


=head2 buildMW

Take a MediaWiki::API object, add some things, return it.  Dumb AF way of
getting around importing MediaWiki::API here, which I don't want to do
for... reasons?  Whatever.  Minor testing abilities thanks to this.  The
retry_delay is short when being run interactively to speed things up, but stick
with the longer 5 minute attempt if actually running.

=cut

sub buildMW {
  my ($mw, $opts) = @_;
  croak 'Missing MW object'                   if !$mw;
  croak 'Wrong class, not \'MediaWiki::API\'' if ref $mw ne 'MediaWiki::API';

  my $cfg = $mw->{config};
  $cfg->{api_url}      = ${$opts}{url}   // 'https://en.wikipedia.org/w/api.php';
  $cfg->{retries}      = ${$opts}{retry} // 1;
  $cfg->{use_http_get} = ${$opts}{get}   // 1;

  # This is mostly for coverage
  my $delay = $ENV{CRON} ? 300 : 10;
  $cfg->{retry_delay} = defined ${$opts}{delay} ? ${$opts}{delay} : $delay;

  # Add dieNice as the default on_error handler
  $cfg->{on_error} = $opts->{error} ? \&{$opts->{error}} : sub {dieNice($mw)};

  # Build out basic user agent string as required by WMF policy:
  # <https://foundation.wikimedia.org/wiki/Policy:Wikimedia_Foundation_User-Agent_Policy>
  # Start with a basic string for the libraries
  my $agent = packageVersion(__PACKAGE__).' (via '.$mw->{ua}->agent.qw{)};
  if (${$opts}{agent}) {
    # In theory this shouldn't be enWiki only... FIXME TODO
    $agent = ${$opts}{agent}.' (en-wp.org/wiki/User:'.${$opts}{agent}.") $agent";
  } else {
    # No username, provide a link to me
    $agent = '(library by en-wp.org/wiki/User:Amorymeltzer)'." $agent";
  }
  $mw->{ua}->agent($agent);
  return $mw;
}

=head2 configLogging

Build the shared Log::Log4perl configuration the same way for everyone: INFO
file logger always, and if not run automatically via cron/k8s, TRACE to STDOUT
(basically, when interactive/testing).  The full options are straightforward but
overly verbose, and easy mode (with stealth loggers) is succinct and sufficient.

=cut

sub configLogging {
  my ($logfile, $quiet) = @_;
  croak $errData if !$logfile;

  # easy_init doesn't check the file is actually writable, so do it ourselves.
  # Won't help if the whole filesystem is read-only, but whaddaya gonna do?
  # autodie doesn't cover file checks like -W, but I want the croak/carp anyway.
  # Double quotes around $ERRNO prevents Carp from clobbering.
  if (!-e $logfile) {
    open my $logFH, '>>', $logfile or croak "Log file '$logfile' does not exist and could not be created: $ERRNO";
    close $logFH;
    carp "Log file '$logfile' did not exist; created it";
  }
  -W $logfile or croak "Log file '$logfile' is not writable";

  my $infoLog = {level  => $quiet ? 'OFF' : 'INFO',
		 file   => ">>$logfile",
		 utf8   => 1,
		 # Datetime (level): message
		 layout => '%d{yyyy-MM-dd HH:mm:ss} (%p): %m{indent}%n'
		};
  # Only if not being run automatically, known thanks to CRON=1 in k8s envvars
  my $traceLog = {level  => $quiet ? 'OFF' : 'TRACE',
		  file   => 'STDOUT',
		  # Datetime: message
		  layout => '%d{yyyy-MM-dd HH:mm:ss}: %m{indent}%n'
		 };
  return $ENV{CRON} ? ($infoLog) : ($infoLog, $traceLog);
}


=head2 withTimestamp

=cut

sub withTimestamp {
  my ($message) = @_;
  return strftime('%Y-%m-%d %H:%M:%S', localtime) . ": $message";
}


=head2 fetchAllUsers

Pulled out of `getCurrentGroups` in cratHighlighterSubpages.pl to try to manage
that giant sub, and make things testable.  For now, takes an already-existing
MediaWiki::API response, and follows the continuation until we've exhausted what
we're after, merging everybody into one array.  This will basically happen every
time with sysops.  Should only be run after saving any other data from the query
since items (e.g. stewards) will get overwritten by the continue.

`$return` is the JSON response returned by the API to `$query`; `$key` is the
specific item we need to iterate over, in our case 'allusers'.  Should I just
make this *always* use allusers, aka get rid of $key? FIXME TODO

=cut

sub fetchAllUsers {
  my ($mw, $return, $query, $key) = @_;
  croak $errData if (!$mw || !$return || !$query || !$key);

  # First, store what we've got for now
  my @results = @{$return->{query}{$key}};
  # If there's a continue item, then continue, by God!  Although it looks
  # generic, it's only set up to handle processing sysops afterward.
  while (exists $return->{continue}) { # avoid autovivification
    # Merge in the continue params
    %{$query} = (%{$query}, %{$return->{continue}});

    # Resubmit new query, using old query + new continue, rewriting old data
    $return = $mw->api($query);

    # Fail loudly if we thought we'd continue but didn't.  Seems unlikely
    croak "Expected more '$key' data while continuing but got none" if !$return->{query}{$key};

    push @results, @{$return->{query}{$key}};
  }

  return @results;
}

=head2 getPageContent

Return and parse page content from a MW API response, pulling the content from
the result; the first if there's only one, otherwise uses the second argument,
which is the normalized title of the page to check.  Currently used here by
L</botShutoffs>, as well as getCurrentGroups in cratHighlighterSubpages.pl,
which share the rvslots nonsense.

=cut

sub getPageContent {
  my ($queryRef, $title) = @_;
  croak $errData if !$queryRef;

  my $page;
  my $pages = $queryRef->{pages} // [];
  if (defined $title) {
    # Pick by title
    ($page) = grep {$_->{title} eq $title} @{$pages};
    croak "No page \"$title\" in query result" if !$page;
    croak "Page \"$title\" does not exist on-wiki" if $page->{missing};
  } else {
    croak $errPage if !@{$pages};
    # Only unambiguous if there's more than one
    croak 'Multiple pages ('.scalar @{$pages}.') in query result, title is required' if @{$pages} > 1;
    $page = $pages->[0];
  }

  # Autovivifies if empty, but who cares?
  my $revision = $page->{revisions}[0];
  if (!$revision) {
    croak defined $title ? "No revision data for page \"$title\"" : 'No revision data in page query result';
  }

  return $revision->{slots}->{main}->{content};
}

=head2 mwErrorMessage

Nicer handling of some specific mediawiki errors, can be expanded using:
- L<https://metacpan.org/release/MediaWiki-API/source/lib/MediaWiki/API.pm>
- L<https://www.mediawiki.org/wiki/API:Errors_and_warnings#Standard_error_messages>

=cut

sub mwErrorMessage {
  my ($code, $details) = @_;
  # Right?  FIXME TODO
  croak $errData if !$code;

  # Avoid an elsif ladder.  Could `use experimental qw(switch)` but don't really
  # feel like it; this is probably more legible anyway
  my %codes = (2 => 'HTTP access',
	       3 => 'API access',
	       4 => 'logging in',
	       5 => 'editing the page'
	      );
  my $message = $codes{$code} ? q{: }.$codes{$code} : q{};

  # Don't always have details
  return 'MediaWiki error'.$message.":\n$code: ".($details // 'no details given');
}


=head2 apiWarnings

Detect and pull out any warnings from an API response.  Returns a list of each
module and text pair as strings, or empty if missing, which is the
normal/expected case, hence no croak.  Inherently assumes the
original--bc--errorformat.

=cut

sub apiWarnings {
  my $response = shift;
  croak $errData if !$response;

  # Yay!
  return () if !$response->{warnings};

  # Boo!
  my %warnings = %{$response->{warnings}};
  return map {"$_: $warnings{$_}{warnings}"} sort keys %warnings;
}

=head2 checkEditResponse

Check that an C<action=edit> API response actually reports success, otherwise
croaking with the page title and whatever else is there.  I think MediaWiki::API
itself only dies where there's an C<error> in the response, but an edit that
fails has C<Failure> as its C<result>.

=cut

sub checkEditResponse {
  my ($response, $title) = @_;
  # Don't *need* the title, but it helps to know where we fucked up.  In theory
  # we could (should?) confirm that the title matches the edit->title item.
  croak $errData if !$title;
  croak "No edit response for \"$title\"" if !$response;

  my $edit = $response->{edit} // {};
  # The only good one
  return if ($edit->{result} // q{}) eq 'Success';

  # Just dump the whole failure, since errors, captchas, spam filters, etc. each
  # explain things differently.  Can't reuse $jsonTemplate/encodeJSON 'cause
  # formatting.
  my $detail = JSON::MaybeXS->new(canonical => 1)->encode($edit);
  croak "Edit of \"$title\" did not succeed: $detail";
}


=head2 emptyGroups

Take in a hashRef of group data an arrayRef of groups we expect, return the
any that are missing/empty.  Probably indicative of an error.

=cut

sub emptyGroups {
  my ($groupsRef, $rightsRef) = @_;
  croak $errData if (!$groupsRef || !$rightsRef);

  # Should exist and have some entries
  return grep {!$groupsRef->{$_} || !scalar keys $groupsRef->{$_}->%*} $rightsRef->@*;
}

=head2 dieNice

Handle errors from a MediaWiki::API object better.  C<on_error> is called with
no arguments, which is a drag, so this has to take the object itself explicitly.
L</buildMW> uses this as the default handler.

=cut

sub dieNice {
  my $mw = shift;
  croak $errData if !$mw;

  # Confirm we actually have an on_error, should only happen and be executed
  # when the MediaWiki::API object has an error.
  my $error = $mw->{error};
  croak 'No error in MediaWiki::API object' if !$error || !$error->{code};

  die mwErrorMessage($error->{code}, $error->{details})."\n";
}



=head1 AUTHOR

Amory Meltzer, C<< <Amorymeltzer at gmail.com> >>

=head1 LICENSE AND COPYRIGHT

This software is Copyright (c) 2022 by Amory Meltzer.

This is free software, licensed under:

  The WTFPL


=cut

1;

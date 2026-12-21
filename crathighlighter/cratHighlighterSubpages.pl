#!/usr/bin/env perl
# cratHighlighterSubpages.pl by Amory Meltzer
# Licensed under the WTFPL http://www.wtfpl.net/
# Sync JSON lists for crathighlighter.js
# https://en.wikipedia.org/wiki/User:Amorymeltzer/crathighlighter
# Run regularly on toolforge as User:AmoryBot

use 5.036;
use English;
use autodie qw(binmode);

use Getopt::Long qw(GetOptions);

# Parse commandline options, strictly
my %opts = ();
GetOptions(\%opts, 'P', 'n', 'L', 'help' => sub {usage(0)}) or usage(1);

# Get ready for local lib by finding out where this script is.  Also used
# elsewhere for logs and proper reading/writing of files
my $scriptDir;
use Cwd 'abs_path';
use File::Basename 'dirname';

BEGIN {
  $scriptDir = dirname abs_path __FILE__;
}

# Allow script to be run from elsewhere by prepending the local library to @INC
use lib $scriptDir.'/lib';
use AmoryBot::CratHighlighter qw(apiWarnings botShutoffs buildMW changeSummary checkEditResponse chooseArbCom cmpJSON configLogging createEmail emptyGroups fetchAllUsers findLocalGroupMembers findStewardMembers mapGroups processPagesData withTimestamp);

# Output to terminal in utf-8, Alaa and Torai friendly
binmode STDOUT, ':encoding(UTF-8)';

use Log::Log4perl qw(:easy);
use JSON::MaybeXS ();
use MediaWiki::API ();
use File::Slurper qw(read_text write_text);

## Set up logger
Log::Log4perl->easy_init(configLogging("$scriptDir/log.log", $opts{L}));
# Handler to catch die/croak, so everything ends up logging.  This way
# cron_shim.sh will catch anything, not just explicitly logged stuff.  See
# <https://metacpan.org/dist/Log-Log4perl/view/lib/Log/Log4perl/FAQ.pm#My-program-already-uses-warn()-and-die().-How-can-I-switch-to-Log4perl?>
local $SIG{__DIE__} = sub {
  # $^S: Died in an eval so don't log it, not really real
  return if $EXCEPTIONS_BEING_CAUGHT;

  my $msg = shift;
  chomp $msg;

  local $Log::Log4perl::caller_depth = $Log::Log4perl::caller_depth + 1;

  # Ensure we get the timestamps in the toolforge log auto-created, but we
  # *don't* get a duplicate timestamp in our own log
  FATAL($msg);
  die withTimestamp("$msg\n");
};

### User details
# Define the bot and non-bot users, then check if this is being run on the
# toolforge grid.  It's a little added complexity but makes it easier for me to
# test API things without changing configs, etc.
my ($botUser, $userUser) = qw (AmoryBot Amorymeltzer);
# Kubernetes LOGNAME added manually via toolforge envvars
die 'Unable to determine user' if !$ENV{LOGNAME};
my $user = $ENV{LOGNAME} eq 'tools.amorybot.k8s' ? $botUser : $userUser;
# Get BotPassword for the given user.  It's stored in an environment variable,
# so need to be annoyingly roundabout.
my $envUsername = uc $user.'PW';
die 'Unable to get user login information' if !$ENV{$envUsername};
# Defined here in case things are modified in BotPasswords
my $scriptName = 'cratHighlighterSubpages.pl';
my $username = "$user\@$scriptName";


### Initialize API object, ensure we die nicely, log in, etc.
my $mw = buildMW(MediaWiki::API->new(), {agent => $user});
$mw->login({lgname => $username, lgpassword => $ENV{$envUsername}});

# Used globally to make edit summaries, page titles, etc. easier
my $userPage = 'User:'.$user;

# Keep track of any accumulated, non-fatal warnings we run into throughout our
# various API calls.  Added-to by logWarnings via botQuery and getCurrentGroups,
# then summarized at the end of the whole thing.
my @apiWarnings;

### If this is the bot account, include a few checks for (emergency) shutoff
botQuery($user);

### Get the current group information.  References since we want both a hash and
### an array back.  The @groups/$groups is only really used since I want an
### order to how items are returned to me, otherwise simply taking the keys of
### the hash would work just fine.
my ($groupsStore, $groups) = getCurrentGroups();

### On-wiki pages.  There could be more than one for each group, start with the
### default in User:AmoryBot space.
my %pageTitles = (map {$_ => ["$userPage/crathighlighter.js/$_.json"]} @{$groups});
# Add any extra locations here, e.g.
# push @{$pageTitles{arbcom}}, "$userPage/crathighlighter.js/arbcom-2.json";

### Latest content of each on-wiki page
my %pagesContent = getPageGroups(map {@{$pageTitles{$_}}} @{$groups});


### Main loop for each group
# These conveniently function as indicators as well as counters for number of
# files or pages changed, respectively.
my (@localChange, @wikiChange);
# Hold all changes for later
my %changes;
# Decoder for JSON read from local files; encoding handled by encodeGroupJSON.
# I wonder if it's smarter to have the library export the template, and just use
# that for decoding too?  Maybe stupid but it would mean I could move
# JSON::MaybeXS out of here and it would just be in the library?  FIXME TODO
# Also, should I use decode_json and encode_json instead of encode and decode?
# Gets annoying, and means using Encode to handle non-ascii script, I think?
# https://metacpan.org/pod/JSON::MaybeXS TODO FIXME
my $jsonDecoder = JSON::MaybeXS->new;
foreach my $group (@{$groups}) {
  my %queryHash = %{${$groupsStore}{$group}};    # Just the specific rights hash we want
  my $queryJSON;                                 # JSON will only be built from the query if there are any updates

  # Check if local records have changed.  Would be good to check this early,
  # just in case something is wrong.  Would be even better to just create the
  # damn file if need be.  Remind me why I care about the local files? TODO
  my $file = $group.'.json';

  # read_text and write_text don't need the die since they throw their own
  # exceptions (<https://rt.cpan.org/Public/Bug/Display.html?id=114341>) so I
  # should maybe test them? FIXME TODO An empty/missing file will fail in
  # cmpJSON in the next line.
  my $fileJSON = read_text("$scriptDir/$file");
  my ($fileState, $fileAdded, $fileRemoved) = cmpJSON(\%queryHash, $jsonDecoder->decode($fileJSON));

  my $note;
  if ($fileState) {
    push @localChange, $group;
    $note = "$file changed: ".changeSummary($fileAdded, $fileRemoved)."\n";

    # Build JSON from the received query now that we need it
    $queryJSON = encodeGroupJSON(\%queryHash);
    # Write changes, handles it's own errors, see above note for read_text
    write_text("$scriptDir/$file", $queryJSON);

    push @{$changes{addedFiles}},   mapGroups($group, \@{$fileAdded});
    push @{$changes{removedFiles}}, mapGroups($group, \@{$fileRemoved});
  }


  # Check if each on-wiki record for this group has changed.  Each one
  # checked/compared/pushed on its own merit, so if the group in question has
  # more than one page, one out-of-date page won't affect or depend on
  # another. Optional push.
  my @wikiNotes;
  foreach my $title (@{$pageTitles{$group}}) {
    my $wikiJSON = $pagesContent{$title}[1];
    my ($wikiState, $wikiAdded, $wikiRemoved) = cmpJSON(\%queryHash, $jsonDecoder->decode($wikiJSON));
    next if !$wikiState;

    my $summary  = changeSummary($wikiAdded, $wikiRemoved);
    my $wikiNote = "$file needs updating on-wiki at $title: $summary";

    push @{$changes{addedPages}},   mapGroups($group, \@{$wikiAdded});
    push @{$changes{removedPages}}, mapGroups($group, \@{$wikiRemoved});

    if (!$opts{P}) {
      # Multifaceted and overly-verbose edit summaries are the best!
      my $editSummary = 'Update: '.$summary;
      # Include the count of the specific group
      my $count = scalar keys %queryHash;
      $editSummary .= " ($count total) ([[$userPage/crathighlighter|bot edit]])";

      # Build JSON if not already done so above; only likely if the wiki is out
      # of date but the local files aren't for some reason
      $queryJSON ||= encodeGroupJSON(\%queryHash);
      my $editResponse =
	$mw->edit({action        => 'edit',
		   assert        => 'user',
		   title         => $title,
		   basetimestamp => $pagesContent{$title}[2],    # Avoid edit conflicts
		   text          => $queryJSON,
		   summary       => $editSummary,
		   formatversion => 2
		  });
      checkEditResponse($editResponse, $title);
      logWarnings($editResponse);
      $wikiNote .= ".  Pushing now... $mw->{response}->{_msg}";
    } else {
      $wikiNote .= '.  Skipping push.';
    }
    # One entry per changed page, so report pages rather than groups
    push @wikiChange, $group;
    push @wikiNotes, "$wikiNote\n";
  }

  # Each location gets its own line after the file line (if any)
  $note .= join q{}, @wikiNotes;
  if (!@wikiNotes && $fileState) {
    $note .= "\tbut wiki already up-to-date\n";
  }

  # Log fully constructed message
  INFO($note) if $note;
}

# Clean up
$mw->logout();

# This final log is also used for confirming the prior run was successful.  This
# *could* be part of createNote, but currently all Log::Log4perl stuff is in
# this main file and not in the library.  That could (and perhaps will!) be
# changed, but for now this remains separate.
if (scalar @localChange + scalar @wikiChange + scalar @apiWarnings) {
  INFO('No further updates needed');

  # Report final status.  Each item should already be logged above in the main
  # loop, this is just to trigger an update on changes when run on the
  # kubernetes schedule.  Probably not needed, but I like having the updates.
  # Could put it behind a flag? TODO
  my $emailContent = createEmail(\@localChange, \@wikiChange, \%changes, $opts{P}, \@apiWarnings);
  say withTimestamp($emailContent);
} else {
  INFO('No updates needed');
}

# Useful if used when running after a failure, to ensure success on follow-up
if ($opts{n}) {
  say withTimestamp('Run completed');
}


######## SUBROUTINES ########

# Handle and log any non-fatal warnings and track 'em for the final summary.
sub logWarnings {
  my @warn = apiWarnings(shift);
  WARN("$_\n") for @warn;
  push @apiWarnings, @warn;
  return;
}

# Make sure the bot behaves nicely.  Both checks (disable page and user talk
# messages) are combined into one query since both will typically be checked, so
# might as well save a query!  The processing is handled by botShutoffs.
sub botQuery {
  # Only run the checks if it's a bot being a bot
  return if $botUser ne shift;

  my $botCheckQuery = {action  => 'query',
		       prop    => 'revisions',
		       rvprop  => 'content',              # Don't care about much else
		       titles  => $userPage.'/disable',
		       rvslots => 'main',                 # rvslots is so dumb

		       # Get user talk messages status
		       meta          => 'userinfo',
		       uiprop        => 'hasmsg',
		       format        => 'json',
		       formatversion => 2
		      };
  my $botCheckReturn = $mw->api($botCheckQuery);
  logWarnings($botCheckReturn);
  my $botCheck = botShutoffs($botCheckReturn);
  die $botCheck if $botCheck;
  return;
}


# Bulk query for getting the current list of rights holders, plus an ad hoc
# check of the active/inactive list for ArbCom members.  Big subroutine that can
# probably be split up, although admittedly it all fits together here.
sub getCurrentGroups {
  # @rights doesn't include arbcom or steward at the moment since it's first
  # being used to build the query for determining local usergroups.  Steward
  # belongs to a different, global list (agu rather than au) and arbcom isn't
  # real.  They'll both be added in due course.  suppress is used instead of
  # oversight since that's the actual group name now (ugh), but the page title
  # is still at oversight.json, so I replace that here and in
  # findLocalGroupMembers.
  my @rights = qw (bureaucrat suppress checkuser interface-admin sysop);
  # Will store hash of editors for each group.  Basically JSON as hash of hashes.
  my %groupsData;

  # Get ArbCom.  Not ideal to rely upon the member list being updated, but the
  # Clerks are proficient and timely, and ArbCom membership is high-profile
  # enough that this is updated quickly.  Previously, relied upon parsing
  # [[Template:Arbitration_committee_chart/recent]] but that had annoying edge
  # cases around December 30th and 31st, and is occasionally not updated as
  # timely as the "official" members list, which is enshrined in AC/C/P.
  my $acTemplate = 'Wikipedia:Arbitration Committee/Members';
  # Potential new source of authority: a JSON list, with active/inactive/elect
  # statuses.  Connected to a module, which generates the visible list for
  # on-wiki.  See ongoing discussion: [[Special:Permalink/1389613981#ArbCom
  # Members list formatting more forgiving]].  Both sources get fetched and
  # checked against each other by chooseArbCom, with the wikitext currently
  # still the accepted answer.
  my $acJSON = $acTemplate.'.json';

  ## List of each group (actually a list of users in any of the chosen groups
  ## with all of their respective groups).  $mw->list doesn't work with multiple
  ## lists, which is a drag, but we're getting the ArbCom template and JSON
  ## revisions at the same time, so it's no real loss.
  my $groupsQuery = {action        => 'query',
		     list          => 'allusers|globalallusers',
		     augroup       => (join q{|}, @rights),
		     auprop        => 'groups',
		     aulimit       => 'max',
		     agugroup      => 'steward',
		     agulimit      => 'max',
		     prop          => 'revisions',
		     rvprop        => 'content',
		     titles        => (join q{|}, $acTemplate, $acJSON),
		     rvslots       => 'main',                      # rvslots is so dumb
		     format        => 'json',
		     formatversion => 2,
		     utf8          => '1'                          # Alaa and Torai friendly
		    };
  # JSON, technically a reference to a hash
  my $groupsResponse = $mw->api($groupsQuery);
  # Check if warnings
  logWarnings($groupsResponse);

  # Hash containing each list as a key, with the results as an array of hashes,
  # each hash containing the userid, user name, and (if requested) user groups
  my %groupsResponseData = %{${$groupsResponse}{query}};

  # Need to store stewards for later since they get overwritten by the continue,
  # and it's faster/nicer to only process the (large) set of local groups once,
  # since it's by user, not by group.  Stewards are easy anyway.
  my $stewRef = $groupsResponseData{globalallusers};

  # Sort out the ArbCom data head of time.  Let chooseArbCom do the work, and
  # put any warnings it spits out into the log.
  my ($acMembers, @acWarn) = chooseArbCom(\%groupsResponseData, $acTemplate, $acJSON);
  WARN("$_\n") for @acWarn;

  # Local groups need a loop for processing who goes where, but there are a lot
  # of sysops, so we need to either get the bot flag or iterate over everyone
  # every time; fetchAllUsers handles all that
  my @localHashes = fetchAllUsers($mw, $groupsResponse, $groupsQuery, 'allusers');

  ## Now that we've got all the data stored properly, it's pretty
  ## straightforward to just go through 'em all!
  # Go through each local group and find the people (technically the other way
  # around)
  %groupsData = findLocalGroupMembers(\@localHashes, \@rights);
  # Stewards easy
  %{$groupsData{steward}} = findStewardMembers($stewRef);
  push @rights, qw (steward);
  # ArbCom basically already done above
  $groupsData{arbcom} = $acMembers;
  unshift @rights, qw (arbcom);

  # Rename suppress to oversight
  s/suppress/oversight/ for @rights;

  # Make sure nothing is empty, that'd be an error most likely
  my @empty = emptyGroups(\%groupsData, \@rights);
  die 'No members found for: '.join q{, }, @empty if @empty;

  # Need to return references since we're doing hash and array
  return (\%groupsData, \@rights);
}


# Get the current content of each on-wiki page, so we can compare to see if
# there are any updates needed.  Takes in full titles of the pages to fetch.
sub getPageGroups {
  my @titles = @_;

  # formatversion=2 makes things so nice to iterate over
  my $contentQuery = {action        => 'query',
		      prop          => 'revisions',
		      rvprop        => 'content|timestamp',
		      titles        => (join q{|}, @titles),
		      rvslots       => 'main',                 # rvslots is so dumb
		      format        => 'json',
		      formatversion => 2
		     };
  # JSON, technically a reference to a hash
  my $contentReturn = $mw->api($contentQuery);
  logWarnings($contentReturn);
  return processPagesData($contentReturn);
}


#### Usage statement ####
# Use POD or whatever?
# Escapes not necessary but ensure pretty colors
# Final line must be unindented?
sub usage {
  my $code = shift;
  # Treat a bad code from GetOptions as an error, so fail and go to STDERR
  my $fh = $code ? \*STDERR : \*STDOUT;
  print {$fh} <<"USAGE";
Usage: $PROGRAM_NAME [-P] [-n] [-L] [-h]
      -P Don't push live to the wiki
      -n Send a message to STDOUT upon completion of a successful run.  Useful for notifying after a prior failure.
      -L Turn off all logging
      -h Show this message
USAGE
  exit $code;
}

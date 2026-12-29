#!/usr/bin/env perl
# updateModernjs.pl by Amory Meltzer
# For security reasons, I only import specific revisions of user scripts into
# my modern.js, but if those scripts are subsequently updated it can be a pain
# to 1. know about it (beyond Special:WLH) and 2. update them.  This script
# checks each import, presents a diff for me to visually inspect, and prompts
# for confirmation for each item.  With some comments, can also detect
# upstream changes as well as skip items marked with `/* --skipUpdate-- */`

use 5.036;

use English;
use utf8;

use autodie qw(system);

use Term::ANSIColor qw(colored);
use Config::General qw(ParseConfig);
use MediaWiki::API  ();
use File::Slurper   qw(write_text);

# Default to modern.js but also accept any other .js file in this directory,
# as of this writing only pedit.js has any such imports in them (my version of
# userhist.js has one getScript not detected by this).
my @jsFiles = ();
if (!@ARGV) {
  push @jsFiles, 'modern.js';
} else {
  foreach (@ARGV) {
    if (!-e) {
      print colored ['red'], "$_ is not a valid file!\n";
      exit 1;
    }
    push @jsFiles, $_;
  }
}

my %conf;
my $config_file = '.updatemodernrc';
%conf = ParseConfig($config_file) if -e -r $config_file;
# Config checks
if (!exists $conf{username} || !exists $conf{password}) {
  print colored ['red'], "Username or password not found, quitting\n";
  exit 1;
}
foreach my $key (sort keys %conf) {
  if (ref($conf{$key}) eq 'ARRAY') {
    print colored ['red'], "Duplicate config found for $key, quitting\n";
    exit 1;
  }
}

## Everything checks out
foreach my $import (@jsFiles) {
  # Make sure we have stuff to process
  # Find all instances of mw.loader.load that target a specific revision
  # Intentionally dumb, the project will be matched later
  my @loaders = `grep -io "mw.loader.load('//.*/w/index.*&oldid=.*&action=.*" $import`;

  if (!@loaders) {
    print colored ['yellow'], "No mw.loader.load lines to process in $import\n";
    next;
  }

  # Build lookup hash for each project.  Overkill since I've only got like two
  # or three things that qualify, but makes this more useful.
  my %lookup;
  foreach (@loaders) {
    chomp;
    my $project = s/mw\.loader\.load\('\/\/(.*)\/w\/index.*/$1/r;
    if ($lookup{$project}) {
      push @{$lookup{$project}}, $_;
    } else {
      @{$lookup{$project}} = ($_);
    }
  }


  ## Start processing
  # Items that need updating
  my %replacings;
  my %pagelookup;
  my %extraInfo;
  foreach my $project (sort keys %lookup) {
    # Generic basis for each API query, will get reused for individual pages
    my %query = (
      action        => 'query',
      prop          => 'revisions',
      rvprop        => 'ids',
      format        => 'json',
      formatversion => '2'
    );
    # Initialize with empty array, easier than handling it below
    @{$query{titles}} = ();

    # Prepare titles for bulk query
    foreach my $url (@{$lookup{$project}}) {
      # Pull out title
      my $title = $url =~ s/.*\?title=(.*)&oldid=.*/$1/r;
      # Normalize underscores to spaces, output uses spaces
      $title =~ s/_/ /g;
      # Add onto query, will be combined in a single query
      push @{$query{titles}}, $title;
      # Enable oldid lookup after the fact
      $pagelookup{$title} = [$url =~ s/.*&oldid=(.*)&action=.*/$1/r, 0];
      # If we're skipping, store that, and feel free to skip placeholder
      # status since we'll never need it
      ${$extraInfo{$title}}[0] = $url =~ /\/\* --skipUpdate-- \*\//;
      next if ${$extraInfo{$title}}[0];
      # Store placeholder status
      ${$extraInfo{$title}}[1] = $url =~ /\/\/ placeholder/;
    }

    $query{titles} = join q{|}, @{$query{titles}};

    # Open API and log in to each project
    my $mw = MediaWiki::API->new({api_url => "https://$project/w/api.php"});
    $mw->{ua}->agent('Amorymeltzer/updateModernjs.pl (en-wp.org/wiki/User:Amorymeltzer) (via '.$mw->{ua}->agent.')');
    $mw->login({lgname => $conf{username}, lgpassword => $conf{password}});

    # skip_encoding prevents reencoding of UTF8 titles
    my $response = $mw->api(\%query, {skip_encoding => 1}) or die $mw->{error}->{code}.': '.$mw->{error}->{details};

    # Check each page
    my @revids;
    my %importedAs;    # oldid => title as imported
    foreach my $page (@{$response->{query}->{pages}}) {
      my $title = ${$page}{title};

      # Guard against no found revisions
      if (${$page}{missing}) {
        print "No content revs found for $title, maybe the page was moved or deleted?  Skipping...\n";
        next;
      }

      # Skip items marked as such
      if (${$extraInfo{$title}}[0]) {
        print colored ['cyan'], "Skipping updates for $title\n";
        next;
      }

      # This always feels like it should be easier to understand visually than
      # json/xml, but it never is.
      my @revisions = @{${$page}{revisions}};
      my $newID     = ${$revisions[0]}{revid};
      my $oldID     = ${$pagelookup{$title}}[0];

      # Skip if no differences
      next if !$oldID || !$newID || $oldID == $newID;

      # Add to query
      push @revids, $oldID, $newID;
      $importedAs{$oldID} = $title;
      print "$title\n";
    }

    # There are new differences, so let's diff 'em!
    if (scalar @revids) {
      # Prepare new bulk query
      delete $query{titles};
      $query{rvslots}  = 'main';                              # rvslots is so dumb
      $query{rvprop}  .= '|user|comment|timestamp|content';

      $query{revids} = join q{|}, @revids;

      # Parse and organize response data
      my $contentResponse = $mw->api(\%query) or die $mw->{error}->{code}.': '.$mw->{error}->{details};

      # An imported oldid but under a different title means the page was moved.
      # Check every page first, since the redirect could be listed before.
      foreach my $page (@{$contentResponse->{query}->{pages}}) {
        foreach my $rev (@{$page->{revisions}}) {
          my $title = $importedAs{$rev->{revid}};
          die "$title was moved to $page->{title}, update the import in $import\n" if defined $title && $title ne $page->{title};
        }
      }
      foreach my $page (@{$contentResponse->{query}->{pages}}) {
        my @revs = @{$page->{revisions}};
        if (@revs != 2) {

          my @got  = map {$_->{revid}} @revs;
          my @bad  = sort keys %{$contentResponse->{query}{badrevids} // {}};
          my $cont = $contentResponse->{continue} ? 'yes' : 'no';
          die "$page->{title}: expected 2 revisions, got (@got); badrevids (@bad); truncated: $cont\n";
        }

        # IDs are unique, just use 'em
        my $oldID = $revs[0]->{revid};
        my $newID = $revs[1]->{revid};
        # rvslots is so dumb
        $pagelookup{$oldID} = $revs[0]->{slots}{main}{content};
        $pagelookup{$newID} = $revs[1]->{slots}{main}{content};

        # Store for later in hash of arrays, along with user, edit summary, timestamp
        @{$replacings{$page->{title}}} = ($oldID, $newID, $project, ${$revs[1]}{user}, ${$revs[1]}{comment}, ${$revs[1]}{timestamp});


        # Getting bash to work from inside perl - whether by backticks,
        # system, or IPC::Open3 - is one thing, but getting icdiff to work on
        # strings of indeterminate length that each contain several special
        # characters aka code is entirely different.  Writing to files is
        # slower but easier.
        write_text($oldID, $pagelookup{$oldID});
        write_text($newID, $pagelookup{$newID});
      }
    }
  }

  if (keys %replacings) {
    print "\n";
    # Confirm diffs, replace in place
    foreach my $title (keys %replacings) {
      print "\n";
      my ($old, $new, $project, $user, $comment, $timestamp) = @{$replacings{$title}};

      print colored ['blue'],  "$project/wiki/";
      print colored ['green'], "$title: ";
      # Note placeholders
      if (${$extraInfo{$title}}[1]) {
        print colored ['blue'], 'PLACEHOLDER NOTE: UPSTREAM updated';
      } else {
        print colored ['green'], 'updating';
      }
      print colored ['green'], " $old to $new by $user ($timestamp): $comment\n";

      # icdiff, like diff, exits 1 when the files differ
      system [0, 1], 'icdiff', $old, $new;

      print colored ['magenta'], "Update $title to revision $new by $user (Y or N)\n";
      my $confirm = <STDIN>;
      chomp $confirm;
      if (lc $confirm eq 'n') {
        print "Skipping $title\n";
      } elsif (lc $confirm eq 'y') {
        system "perl -i -p -e 's/$old/$new/g' $import";
      } elsif (lc $confirm eq 'q') {
        last;
      }
    }

    # Clean up
    foreach my $title (keys %replacings) {
      unlink $replacings{$title}[0] or warn "Could not unlink $replacings{$title}[0]: $ERRNO";
      unlink $replacings{$title}[1] or warn "Could not unlink $replacings{$title}[1]: $ERRNO";
    }
  } else {
    print colored ['blue'], "No scripts from $import need updating!\n";
  }
}

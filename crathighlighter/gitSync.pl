#!/usr/bin/env perl
# gitSync by Amory Meltzer
# Licensed under the WTFPL http://www.wtfpl.net/
# Pull the latest from git repo

use 5.036;

use English;

use Getopt::Long qw(GetOptions);

# Parse commandline options, strictly
my %opts = ();
GetOptions(\%opts, 'L', 'help' => sub {usage(0)}) or usage(1);
# Any mistyped option also triggers usage, not used
usage(1) if @ARGV;

# Get ready for local lib by finding out where this script is.  Also used
# elsewhere for logs and proper reading/writing of files
my $scriptDir;
use Cwd qw(abs_path);
use File::Basename qw(dirname);

BEGIN {
  $scriptDir = dirname abs_path __FILE__;
}

# Allow script to be run from elsewhere by prepending the local library to @INC
use lib $scriptDir.'/lib';
use AmoryBot::CratHighlighter qw(configLogging);
use AmoryBot::CratHighlighter::GitUtils qw(gitIsDirty gitOnMain gitSHA);

use Log::Log4perl qw(:easy);


## Set up logger
Log::Log4perl->easy_init(configLogging("$scriptDir/log.log", $opts{L}));


### Check and update repo before doing anything unsupervised
# Initiate git from the right place
my $repo = Git::Repository->new(work_tree => $scriptDir);

if (gitIsDirty($repo)) {
  LOGDIE('Repository is not clean');
} elsif (!gitOnMain($repo)) {
  LOGDIE('Not on main branch');
}

# Check for any upstream updates using fetch-then-merge, not pull
# https://longair.net/blog/2009/04/16/git-fetch-and-merge/
my $fetch  = $repo->command('fetch' => '--quiet', 'origin', 'main');
my @fetchE = $fetch->stderr->getlines();
$fetch->close();
if ($fetch->exit) {
  chomp @fetchE;
  # A failed fetch is an error.  Fetch is annoyingly unporcelain
  LOGDIE('git fetch failed: '.join q{ }, @fetchE);
}
# There's nothing upstream that we don't already have
exit if !$repo->run('rev-list' => '--count', 'HEAD..origin/main');

# Now that we've fetched the updates, we can go ahead and merge them in
my $oldSHA = gitSHA($repo);
my $merge  = $repo->command('merge' => '--quiet', '--ff-only', 'origin/main');
my @mergeE = $merge->stderr->getlines();
$merge->close();
# Ensure that only the exit status leads to failure: it seems like slow
# checkouts can lead to printing progress updates to STDERR?
if ($merge->exit) {
  chomp @mergeE;
  LOGDIE('git merge failed: '.join q{ }, @mergeE);
} elsif (gitIsDirty($repo) || !gitOnMain($repo)) {    # Just to be safe
  LOGDIE('Repository dirty after pull');
}

# All good, log that new commits were pulled
my $newSHA = gitSHA($repo);
if ($oldSHA ne $newSHA) {
  INFO("Updated repo from $oldSHA to $newSHA");
  exit;
}

# Don't entirely know what gets us here, but it seems if there's an issue with
# GitHub itself staying up, it's possible to end up here.  Don't know that
# there's anything else to check or look for...
LOGDIE("Fetched and merged but SHAs are the same: $newSHA");



#### Usage statement ####
# Use POD or whatever?
# Escapes not necessary but ensure pretty colors
# Final line must be unindented?
sub usage {
  my $code = shift;
  # Treat a bad code from GetOptions as an error, so fail and go to STDERR
  my $fh = $code ? \*STDERR : \*STDOUT;
  print {$fh} <<"USAGE";
Usage: $PROGRAM_NAME [-L] [-h]
      -L Turn off all logging
      -h Show this message
USAGE
  exit $code;
}

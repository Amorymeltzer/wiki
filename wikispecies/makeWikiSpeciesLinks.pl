#!/usr/bin/env perl
# makeWikiSpeciesLinks.pl by Amory Meltzer
# Licensed under the WTFPL http://www.wtfpl.net/
# Make a list of links to various Wikispecies pages

use 5.036;
use autodie;

if (@ARGV != 1) {
  print "Usage: makeWikiSpeciesLinks.pl <species_list.txt>\n";
  exit;
}

open my $list, '<', "$ARGV[0]";

while (my $line = <$list>) {
  chomp $line;
  print "https://species.wikimedia.org/wiki/$line\n";
}

close $list;

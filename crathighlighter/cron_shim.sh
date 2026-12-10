#!/usr/bin/env bash
# cron_shim.sh by Amory Meltzer
# Little shim to grep a file and exit if not found.  Basically, to rerun a
# command quickly if the last one failed

file=$1
search=$2
extra=$3

# Basic usage.  Stupid?  This is not designed to be run interactively, but it
# won't hurt and might remind me a bit now and then.
if [[ -z $file || -z $search ]]; then
    echo "Usage: ${0##*/} FILE PATTERN [EXTRA_PATTERN]" >&2
    exit 2
elif [[ ! -r $file ]]; then
    echo "Cannot read '$file'" >&2
    exit 2
fi

# Second EXTRA_PATTERN is optional, so only use it if it was provided
patterns=(-e "$search")
if [[ -n $extra ]]; then
    patterns+=(-e "$extra")
fi

if ! tail -n 1 "$file" | grep -q "${patterns[@]}"; then
    exit 1
fi

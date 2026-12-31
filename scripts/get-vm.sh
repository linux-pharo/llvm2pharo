#!/bin/sh
# Download the Pharo VM named in scripts/pharo-version for this machine (Linux, x86_64
# or aarch64) into build/vm. The scripts then use build/vm/pharo unless PHARO_VM is set.
set -eu
. "$(dirname "$0")/env.sh"

machine=$(uname -m)
case "$machine" in
	x86_64) archive=$PHARO_VM_x86_64 ;;
	aarch64 | arm64) machine=aarch64; archive=$PHARO_VM_aarch64 ;;
	*) echo "no Pharo VM is named for $machine in scripts/pharo-version" >&2; exit 1 ;;
esac
directory="$ROOT/build/vm"
url="https://files.pharo.org/vm/pharo-spur64-headless/Linux-$machine/$archive"

rm -rf "$directory"
mkdir -p "$directory"
curl --fail --silent --show-error --location -o "$directory/$archive" "$url"
(cd "$directory" && unzip -q "$archive" && rm "$archive")
echo "$archive is in $directory"

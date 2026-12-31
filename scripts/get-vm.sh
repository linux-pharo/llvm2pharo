#!/bin/sh
# Download the Pharo VM release named in scripts/pharo-version for this machine (Linux, x86_64
# or aarch64) into build/vm. The scripts then use build/vm/pharo unless PHARO_VM is set.
set -eu
. "$(dirname "$0")/env.sh"

machine=$(uname -m)
case "$machine" in
	x86_64) ;;
	aarch64 | arm64) machine=aarch64 ;;
	*) echo "no Pharo VM is published for $machine by this project" >&2; exit 1 ;;
esac
archive="pharo-vm-linux-$machine.tar.gz"
directory="$ROOT/build/vm"
url="https://github.com/linux-pharo/pharo-vm/releases/download/$PHARO_VM_RELEASE/$archive"

rm -rf "$directory"
mkdir -p "$directory"
curl --fail --silent --show-error --location -o "$directory/$archive" "$url"
curl --fail --silent --show-error --location -o "$directory/$archive.sha256" "$url.sha256"
(cd "$directory" && sha256sum --check --quiet "$archive.sha256" && tar -xzf "$archive" && rm "$archive" "$archive.sha256")
# The scripts expect the launcher at build/vm/pharo, wherever the archive put it.
if [ ! -x "$directory/pharo" ]; then
	launcher=$(find "$directory" -type f -name pharo -perm -u+x | head -1)
	[ -n "$launcher" ] || { echo "no pharo launcher in $archive" >&2; exit 1; }
	ln -s "${launcher#"$directory"/}" "$directory/pharo"
fi
echo "$PHARO_VM_RELEASE ($machine) is in $directory"

#!/bin/sh
# Download the Pharo image named in scripts/pharo-version into build/image.
# The scripts then find it as build/image/Pharo.image. The VM is not downloaded:
# point PHARO_VM at one (see the README).
set -eu
. "$(dirname "$0")/env.sh"

directory="$ROOT/build/image"
archive="Pharo$PHARO_VERSION-SNAPSHOT.build.$PHARO_BUILD.sha.$PHARO_SHA.arch.64bit.zip"
url="https://files.pharo.org/image/$(echo "$PHARO_VERSION" | tr -d .)/$archive"

rm -rf "$directory"
mkdir -p "$directory"
curl --fail --silent --show-error --location -o "$directory/$archive" "$url"
(cd "$directory" && unzip -q "$archive" && rm "$archive")
mv "$directory"/*.image "$directory/Pharo.image"
mv "$directory"/*.changes "$directory/Pharo.changes"
echo "Pharo $PHARO_VERSION build $PHARO_BUILD ($PHARO_SHA) is in $directory"

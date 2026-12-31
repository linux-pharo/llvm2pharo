#!/bin/sh
# Download the minimal Pharo image of the build named in scripts/pharo-version into
# build/minimal-image. It is the image that only runs translated programs: it has no
# FFI and nothing of LLVM. scripts/method-file-image.sh starts from it.
set -eu
. "$(dirname "$0")/env.sh"

directory="$ROOT/build/minimal-image"
archive="Pharo$PHARO_VERSION-SNAPSHOT-metacello.build.$PHARO_BUILD.sha.$PHARO_SHA.arch.64bit.zip"
url="https://files.pharo.org/image/$(echo "$PHARO_VERSION" | tr -d .)/$archive"

rm -rf "$directory"
mkdir -p "$directory"
curl --fail --silent --show-error --location -o "$directory/$archive" "$url"
(cd "$directory" && unzip -q "$archive" && rm "$archive")
mv "$directory"/*.image "$directory/Pharo.image"
mv "$directory"/*.changes "$directory/Pharo.changes"
echo "The minimal image of Pharo $PHARO_VERSION build $PHARO_BUILD ($PHARO_SHA) is in $directory"

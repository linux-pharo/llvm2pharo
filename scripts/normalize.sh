#!/bin/sh
# Rewrite src/ the way Pharo itself writes Tonel (method order, layout), so that
# files edited by hand and files saved from an image do not differ.
# Loads src/ into the image, writes it back to build/export, and copies it over src/.
set -eu
. "$(dirname "$0")/env.sh"

LLVM2PHARO_EXPORT="$ROOT/build/export" run_pharo "$ROOT/scripts/load.st" "$ROOT/scripts/export.st" | grep -v '^MetacelloNotification' || true
for package in "$ROOT"/build/export/*/; do
	name=$(basename "$package")
	rm -rf "$ROOT/src/$name"
	cp -R "$package" "$ROOT/src/$name"
done
git -C "$ROOT" status --short src

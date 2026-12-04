#!/bin/sh
# Installs Oracle Instant Client (Basic + SQL*Plus) for Apple Silicon into
# ~/.local/opt/instantclient_23_3, where plugins/dadbod.lua looks for sqlplus.
# Homebrew's InstantClientTap can't mount these images (hdiutil fails with
# "Device not configured" under brew), so this does what its formulas would.
set -eu

dest="$HOME/.local/opt/instantclient_23_3"
base="https://download.oracle.com/otn_software/mac/instantclient/233023"
images="
instantclient-basic-macos.arm64-23.3.0.23.09-1.dmg 1bcddb583870f70c232d579edb8a32fd58497028a4eff1ad28ece0397ba8d7fe
instantclient-sqlplus-macos.arm64-23.3.0.23.09.dmg 9213a399a13101bdebcd613027fa385ef44c42bba2330f9480b16db0e1a7d676
"

if [ -x "$dest/sqlplus" ]; then
  echo "Already installed: $("$dest/sqlplus" -V | grep Version)"
  exit 0
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$dest"

echo "$images" | while read -r name sum; do
  [ -n "$name" ] || continue
  echo "Downloading $name"
  curl -fsSL -o "$tmp/$name" "$base/$name"
  echo "$sum  $tmp/$name" | shasum -a 256 -c - >/dev/null
  mount="$tmp/mount"
  mkdir -p "$mount"
  hdiutil attach -quiet -nobrowse -readonly -mountpoint "$mount" "$tmp/$name"
  cp -R "$mount"/. "$dest"/
  hdiutil detach -quiet "$mount"
  chmod -R u+w "$dest"
done

rm -f "$dest/install_ic.sh"
"$dest/sqlplus" -V | grep Version

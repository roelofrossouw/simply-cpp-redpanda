#!/bin/bash
#~~~~~~~~~~
# Pins a Redpanda release: reads Redpanda's apt index, checks its signature against the key in this
# folder (fingerprint below) and the index's checksum against the signed Release, then writes
# VERSION.txt, REVISION.txt and SHA256.txt for redpanda, redpanda-rpk and redpanda-tuner.
# Nothing is installed and Redpanda's apt source is never added anywhere.
#
# Usage: scripts/pin.sh [<version>-<revision>]   (default: lists the newest versions and stops)
#        scripts/pin.sh 26.2.7-1

set -euo pipefail

cd "$(dirname "$0")/.."
base_url="https://linux.pkg.redpanda.com/apt"
suite="redpanda-apt"
fingerprint="35BAA0B33E9EB396F59CA838C0BA5CE6DC6315A3"
packages=(redpanda redpanda-rpk redpanda-tuner)

sha256() { if command -v sha256sum >/dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1; }

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export GNUPGHOME="$work/gnupg"
mkdir -m 700 "$GNUPGHOME"
gpg -q --import redpanda-signing-key.asc 2>/dev/null
gpg --with-colons --fingerprint 2>/dev/null | grep -q "^fpr:::::::::$fingerprint:" \
    || { echo "redpanda-signing-key.asc isn't key $fingerprint" >&2; exit 1; }

curl -fsSL "$base_url/dists/$suite/Release" -o "$work/Release"
curl -fsSL "$base_url/dists/$suite/Release.gpg" -o "$work/Release.gpg"
gpg --status-fd 1 --verify "$work/Release.gpg" "$work/Release" 2>/dev/null | grep -q "^\[GNUPG:\] VALIDSIG $fingerprint " \
    || { echo "Redpanda's Release isn't signed by $fingerprint" >&2; exit 1; }
curl -fsSL "$base_url/dists/$suite/main/binary-amd64/Packages" -o "$work/Packages"
expected=$(awk '/^SHA256:/{s=1; next} /^[^ ]/{s=0} s && $3 == "main/binary-amd64/Packages" {print $1}' "$work/Release")
[ -n "$expected" ] && [ "$(sha256 "$work/Packages")" = "$expected" ] \
    || { echo "Packages doesn't match the signed Release" >&2; exit 1; }

if [ $# -eq 0 ]; then
    echo "Newest redpanda versions (stable channel):"
    awk '/^Package: redpanda$/{x=1; next} /^Package:/{x=0} x && /^Version:/{print $2}' "$work/Packages" | sort -V | tail -6
    exit 0
fi

want="$1"
[[ "$want" =~ ^[0-9]+\.[0-9]+\.[0-9]+-[0-9]+$ ]] || { echo "usage: $0 <version>-<revision>, e.g. 26.2.7-1" >&2; exit 2; }
lines=()
for name in "${packages[@]}"; do
    line=$(awk -v P="$name" -v V="$want" 'BEGIN{RS=""; FS="\n"}
        { p=""; v=""; f=""; s="";
          for (i = 1; i <= NF; i++) {
              if ($i ~ /^Package: /) p = substr($i, 10)
              if ($i ~ /^Version: /) v = substr($i, 10)
              if ($i ~ /^Filename: /) f = substr($i, 11)
              if ($i ~ /^SHA256: /) s = substr($i, 9)
          }
          if (p == P && v == V) print s "  " f }' "$work/Packages")
    [ -n "$line" ] || { echo "$name $want isn't in Redpanda's index" >&2; exit 1; }
    lines+=("$line")
done
printf '%s\n' "${lines[@]}" > SHA256.txt
echo "${want%-*}" > VERSION.txt
echo "${want##*-}" > REVISION.txt
echo "Pinned $want:"
cat SHA256.txt

#!/bin/bash
#~~~~~~~~~~
# Downloads the pinned Redpanda release's official Debian packages (redpanda, redpanda-rpk,
# redpanda-tuner) from Redpanda's apt repository, checks each against SHA256.txt and republishes
# them UNMODIFIED into the apt repo for every distribution. The packages bring their own libraries
# and loader (/opt/redpanda/lib), so the same .debs serve noble and resolute alike - run this on any
# one build server (deploy.sh defaults to build-resolute).
#
# Run this in the directory deploy.sh synced it to (/var/www/build/sc-redpanda).
# SC_NO_PUBLISH=1 stops after the download and checks, before reprepro (a dry run).

set -euo pipefail

version=$(tr -d ' \t\n' < VERSION.txt)
# Upstream's Debian revision: the packages are republished as built, so their version is upstream's
# (26.2.7-1), and REVISION.txt must say the same revision.
revision=$(tr -d ' \t\n' < REVISION.txt)
package_version="${version}-${revision}"
base_url="https://linux.pkg.redpanda.com/apt"
packages=(redpanda-rpk redpanda-tuner redpanda)

mkdir -p work
debs=()
while read -r checksum path; do
    [ -n "$checksum" ] || continue
    name=$(basename "$path")
    # Upstream's pool names carry a content hash (redpanda_26.2.7-1_amd64_<md5>.deb); the repo gets
    # the usual <package>_<version>_<arch>.deb.
    deb="work/$(sed -E 's/_[0-9a-f]{32}\.deb$/.deb/' <<< "$name")"
    case "$deb" in
        *_"${package_version}"_amd64.deb) ;;
        *) echo "SHA256.txt names $name, not version $package_version: fix VERSION.txt/REVISION.txt/SHA256.txt" >&2; exit 1 ;;
    esac
    if [ ! -f "$deb" ]; then
        echo "Downloading $base_url/$path"
        wget -q -O "$deb.part" "$base_url/$path"
        mv "$deb.part" "$deb"
    fi
    # The release as published, or nothing: SHA256.txt holds the checksums from Redpanda's signed
    # index (scripts/pin.sh), checked when the version was set.
    if ! echo "$checksum  $deb" | sha256sum -c --quiet -; then
        echo "$deb doesn't match SHA256.txt: not published" >&2
        rm -f "$deb"
        exit 1
    fi
    debs+=("$deb")
done < SHA256.txt

if [ ${#debs[@]} -ne ${#packages[@]} ]; then
    echo "SHA256.txt lists ${#debs[@]} packages, expected ${#packages[@]} (${packages[*]})" >&2
    exit 1
fi

# Each one is the package and version it claims, and the licence travels with it (the BSL and the
# Redpanda Community License ask for a copy with every redistribution; the packages carry them in
# /usr/share/doc/redpanda/licenses).
for deb in "${debs[@]}"; do
    name=$(dpkg-deb -f "$deb" Package)
    [ "$(dpkg-deb -f "$deb" Version)" = "$package_version" ] || { echo "$deb isn't version $package_version" >&2; exit 1; }
    [[ " ${packages[*]} " == *" $name "* ]] || { echo "$deb is package $name, not one of ${packages[*]}" >&2; exit 1; }
done
contents=$(dpkg-deb -c work/redpanda_"${package_version}"_amd64.deb)  # whole listing: grep -q would cut the pipe
grep -q '/usr/share/doc/redpanda/licenses/bsl.md' <<< "$contents" \
    || { echo "redpanda $package_version doesn't ship its licences: not published" >&2; exit 1; }

if [ "${SC_NO_PUBLISH:-}" = 1 ]; then
    echo "SC_NO_PUBLISH=1: checked ${debs[*]}, not published."
    exit 0
fi

pushd /var/www/build/repo >/dev/null
export GNUPGHOME=/var/www/build/signing
# noble deprecated 2026-12-17 (Roelof): resolute only by default; SC_DISTS="noble resolute" publishes there on demand.
for dist in ${SC_DISTS:-resolute}; do
    for name in "${packages[@]}"; do
        if reprepro list "$dist" | grep -q "^$dist|main|amd64: $name $package_version\$"; then
            echo "$dist: $name $package_version already published"
        else
            echo "$dist: publishing $name $package_version"
            reprepro remove "$dist" "$name" || true
            reprepro includedeb "$dist" "/var/www/build/sc-redpanda/work/${name}_${package_version}_amd64.deb"
        fi
    done
done
popd >/dev/null

echo "Done."

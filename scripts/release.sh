#!/usr/bin/env bash
# Maintainer script: build the release tarball for a tag and print the
# Homebrew formula that installs it.
#
#   scripts/release.sh v0.1.0
#
# Writes dist/jitbox-<version>.tar.gz (git archive of the tag, so it holds
# exactly what the tag holds) and dist/jitbox.rb. Upload the tarball to the
# GitHub release of that tag, then copy jitbox.rb to Formula/jitbox.rb in the
# tap repository. The sha256 is of the file you upload, so it never changes.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
tag="${1:-}"
if [[ ! "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "usage: $0 vMAJOR.MINOR.PATCH" >&2
  exit 64
fi
version="${tag#v}"
cd "$root"
git rev-parse -q --verify "refs/tags/$tag" > /dev/null || {
  echo "tag $tag does not exist" >&2
  exit 1
}
in_tag="$(git show "$tag:bin/jitbox" | sed -nE "s/^JITBOX_VERSION='(.*)'$/\1/p")"
if [[ "$in_tag" != "$version" ]]; then
  echo "bin/jitbox in $tag says version «${in_tag}», not $version" >&2
  exit 1
fi

mkdir -p dist
tarball="dist/jitbox-$version.tar.gz"
git archive --format=tar --prefix="jitbox-$version/" "$tag" | gzip -n -9 > "$tarball"
sha="$(shasum -a 256 "$tarball" | cut -d ' ' -f 1)"
sed -e "s/@VERSION@/$version/g" -e "s/@SHA256@/$sha/g" packaging/homebrew/jitbox.rb.in > dist/jitbox.rb
echo "$tarball  sha256 $sha"
echo "dist/jitbox.rb ready for the tap."

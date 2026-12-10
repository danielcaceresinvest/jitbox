#!/usr/bin/env bash
# Maintainer script: pin image/Dockerfile to the latest actions-runner release.
#
#   scripts/bump-runner.sh --check   exit 0 if pinned to the latest release,
#                                    1 if a newer one exists, 2 if unknown
#   scripts/bump-runner.sh           rewrite the ARG RUNNER_IMAGE line with the
#                                    latest version and the digest of its
#                                    multi-architecture index, then build the
#                                    image and check it (needs Docker)
#
# The digest comes from ghcr.io's registry API with an anonymous pull token;
# the index must carry linux/arm64 and linux/amd64. No commit is made.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
dockerfile="$root/image/Dockerfile"
upstream='ghcr.io/actions/actions-runner'
test_image='jitbox-runner:bump'

case "${1:-}" in
  --check) mode=check ;;
  '') mode=update ;;
  *)
    echo "usage: $0 [--check]" >&2
    exit 2
    ;;
esac

line="$(grep -E "^ARG RUNNER_IMAGE=${upstream}:[0-9]+\.[0-9]+\.[0-9]+@sha256:[0-9a-f]{64}$" "$dockerfile" || :)"
if [[ -z "$line" ]]; then
  echo "no ARG RUNNER_IMAGE=${upstream}:<version>@sha256:<digest> line in $dockerfile" >&2
  exit 2
fi
current="${line#"ARG RUNNER_IMAGE=${upstream}:"}"
current="${current%%@*}"

if ! tag="$(curl -fsS https://api.github.com/repos/actions/runner/releases/latest | jq -r .tag_name)"; then
  echo 'cannot ask GitHub for the latest actions/runner release' >&2
  exit 2
fi
if [[ ! "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "unexpected latest release: «${tag}»" >&2
  exit 2
fi
latest="${tag#v}"

if [[ "$current" == "$latest" ]]; then
  echo "actions-runner $current is the latest release."
  exit 0
fi
if [[ "$mode" == check ]]; then
  echo "actions-runner $current is behind $latest. Run scripts/bump-runner.sh to update."
  exit 1
fi

token="$(curl -fsS "https://ghcr.io/token?scope=repository:actions/actions-runner:pull" | jq -r .token)"
accept='application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json'
url="https://ghcr.io/v2/actions/actions-runner/manifests/$latest"
digest="$(curl -fsSI -H "Authorization: Bearer $token" -H "Accept: $accept" "$url" |
  tr -d '\r' | awk 'tolower($1) == "docker-content-digest:" { print $2 }')"
if [[ ! "$digest" =~ ^sha256:[0-9a-f]{64}$ ]]; then
  echo "ghcr.io returned no valid digest for ${upstream}:${latest}: «${digest}»" >&2
  exit 2
fi
index="$(curl -fsS -H "Authorization: Bearer $token" -H "Accept: $accept" "$url")"
for arch in arm64 amd64; do
  if ! jq -e --arg a "$arch" '[.manifests[]?.platform | select(.os == "linux" and .architecture == $a)] | length > 0' <<< "$index" > /dev/null; then
    echo "${upstream}:${latest} has no linux/$arch image; nothing changed" >&2
    exit 2
  fi
done

new="ARG RUNNER_IMAGE=${upstream}:${latest}@${digest}"
tmp="$(mktemp "$root/image/.Dockerfile.XXXXXX")"
trap 'rm -f "$tmp"' EXIT
awk -v old="$line" -v new="$new" '$0 == old { print new; next } { print }' "$dockerfile" > "$tmp"
chmod 644 "$tmp"
mv "$tmp" "$dockerfile"
echo "image/Dockerfile: $new"

docker build --pull -t "$test_image" "$root/image"
inside="$(docker run --rm --user runner --entrypoint /home/runner/config.sh "$test_image" --version 2> /dev/null |
  grep -xE '[0-9]+\.[0-9]+\.[0-9]+' || :)"
if [[ "$inside" != "$latest" ]]; then
  echo "the test image carries actions-runner «${inside}», not $latest" >&2
  exit 1
fi
docker run --rm --privileged "$test_image" docker info --format 'dockerd inside: {{.ServerVersion}}'
docker image rm "$test_image" > /dev/null
echo "Done. Commit «image: actions-runner ${latest}», note it in CHANGELOG.md and release."

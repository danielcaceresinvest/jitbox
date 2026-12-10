#!/usr/bin/env bash
# Example: decide whether a pull request or a push runs on GitHub-hosted
# runners or on your jitbox runners. Copy it to .github/jitbox-route.sh and
# adapt it; examples/route/README.md explains the rules.
#
# Input, through environment variables:
# - EVENT_NAME: pull_request or push.
# - For a pull request: PR_BASE_SHA and PR_HEAD_SHA; SAME_REPO, "true" when
#   the branch lives in this repository and not in a fork; HOSTED_LABEL,
#   "true" when the pull request carries the label that forces hosted runners.
# - For a push: PUSH_BEFORE_SHA and PUSH_SHA (github.event.before, github.sha).
# - HOSTED_AVAILABLE: "false" when GitHub-hosted minutes ran out, so
#   everything goes to jitbox. Empty or "true": hosted runners are available.
# - DEFAULT_RUNNER: "self-hosted" (default) or "hosted", for changes no rule
#   sends anywhere in particular.
# - HOSTED_PATHS_FILE: glob patterns, one per line, for paths that always run
#   on hosted runners while they are available (default:
#   .github/jitbox-hosted-paths). In a pattern, * also matches /.
# Output: "runner=hosted" or "runner=self-hosted", for $GITHUB_OUTPUT. The
# reason goes to standard error.
#
# This is a cost and confidence router, NOT a security boundary: on
# pull_request, GitHub runs the workflow file and this script from the pull
# request itself, so a fork could ask for your runner directly. Keep "Run
# workflows from fork pull requests" off in the repository settings.
set -euo pipefail

say() {
  echo "route: $*" >&2
}

event="${EVENT_NAME:-}"
case "$event" in
  pull_request) base="${PR_BASE_SHA:-}" head="${PR_HEAD_SHA:-}" ;;
  push) base="${PUSH_BEFORE_SHA:-}" head="${PUSH_SHA:-}" ;;
  *)
    say "event «${event}» is neither pull_request nor push"
    exit 1
    ;;
esac
for sha in "$base" "$head"; do
  if [[ ! "$sha" =~ ^[0-9a-f]{40}$ ]]; then
    say "«${sha}» is not a commit SHA"
    exit 1
  fi
done

case "${HOSTED_AVAILABLE:-}" in
  true | '') hosted_available=true ;;
  false) hosted_available=false ;;
  *)
    say "HOSTED_AVAILABLE is «${HOSTED_AVAILABLE}»; it can only be true or false"
    exit 1
    ;;
esac
case "${DEFAULT_RUNNER:-}" in
  self-hosted | '') default_runner=self-hosted ;;
  hosted) default_runner=hosted ;;
  *)
    say "DEFAULT_RUNNER is «${DEFAULT_RUNNER}»; it can only be self-hosted or hosted"
    exit 1
    ;;
esac

patterns=()
patterns_file="${HOSTED_PATHS_FILE:-.github/jitbox-hosted-paths}"
if [[ -f "$patterns_file" ]]; then
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%%#*}"
    line="${line#"${line%%[![:space:]]*}"}"
    line="${line%"${line##*[![:space:]]}"}"
    [[ -z "$line" ]] || patterns+=("$line")
  done < "$patterns_file"
fi

# Prints the first pattern that matches path $1, if any.
hosted_pattern() {
  local pattern
  for pattern in ${patterns[@]+"${patterns[@]}"}; do
    # shellcheck disable=SC2053 # the pattern is a glob on purpose
    if [[ "$1" == $pattern ]]; then
      echo "$pattern"
      return 0
    fi
  done
  return 1
}

no_range=''
if [[ "$event" == push && "$base" =~ ^0+$ ]]; then
  no_range='the push has no "before" commit (new branch or force push)'
elif ! git cat-file -e "$base^{commit}" 2> /dev/null; then
  no_range="commit $base is not in the clone (force push, or a shallow checkout)"
elif ! git cat-file -e "$head^{commit}" 2> /dev/null; then
  no_range="commit $head is not in the clone"
fi

hit=''
if [[ -z "$no_range" ]]; then
  if [[ "$event" == pull_request ]]; then
    range="$base...$head"
  else
    range="$base..$head"
  fi
  changed="$(mktemp)"
  trap 'rm -f "$changed"' EXIT
  # If git cannot list the changes (no merge base, for example), the hosted
  # paths cannot be checked: treat it like a missing range.
  if ! git diff --name-only -z --no-renames "$range" > "$changed" 2> /dev/null; then
    no_range="git cannot compare $range"
  else
    while IFS= read -r -d '' path; do
      if pattern="$(hosted_pattern "$path")"; then
        hit="$path (matches $pattern)"
        break
      fi
    done < "$changed"
  fi
fi

if [[ "$event" == pull_request && "${SAME_REPO:-}" != true ]]; then
  runner=hosted
  why='the branch comes from a fork (keep fork workflows off in the repository settings too)'
elif [[ "$hosted_available" != true ]]; then
  runner=self-hosted
  why='hosted runners are not available (HOSTED_AVAILABLE=false)'
elif [[ -n "$no_range" ]]; then
  runner=hosted
  why="$no_range"
elif [[ -n "$hit" ]]; then
  runner=hosted
  why="it changes $hit"
elif [[ "$event" == pull_request && "${HOSTED_LABEL:-}" == true ]]; then
  runner=hosted
  why='the pull request carries the hosted label'
else
  runner="$default_runner"
  why="default runner"
fi

say "$runner: $why"
echo "runner=$runner"

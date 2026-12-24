#!/usr/bin/env bash
# Writes the runner environment to the job log: OS, architecture, CPUs,
# memory, locale, time zone, user, file system and tool versions. When a job
# behaves differently on GitHub-hosted and self-hosted runners, comparing
# these lines in the two logs answers the first question: what differs?
#
# Only fails (exit 1) on the requirements you turn on:
# - JITBOX_REQUIRE_LOCALE: LANG and LC_ALL must equal it (e.g. C.UTF-8).
# - JITBOX_REQUIRE_TIMEZONE: TZ must equal it (e.g. UTC).
#   Both check the variables themselves, which ubuntu-latest and jitbox
#   leave unset (LC_ALL, TZ): set them in the env of the job.
# - JITBOX_REQUIRE_CASE_SENSITIVE=true: the checkout's file system must tell
#   a from A, as ext4 on GitHub and the overlay of a jitbox container do.
#   (macOS APFS does not: an import with the wrong case passes there.)
# Reads GITHUB_WORKSPACE (the checkout; the current folder if unset).
# Written for Linux runners.
set -uo pipefail

workspace="${GITHUB_WORKSPACE:-$PWD}"
failed=0

show() {
  printf '%-20s %s\n' "$1:" "$2"
}

# The first line of a tool's version, or «missing».
version_of() {
  local out
  if ! command -v "$1" > /dev/null 2>&1; then
    echo 'missing'
    return
  fi
  out="$("$@" 2>&1 | head -n 1)"
  echo "${out:-no version}"
}

# Records a failure if $2 (the value of $1) is not $3.
require() {
  if [[ -z "$2" ]]; then
    printf 'env-report: %s is unset, expected «%s» (set it in the env of the job)\n' "$1" "$3" >&2
    failed=1
  elif [[ "$2" != "$3" ]]; then
    printf 'env-report: %s is «%s», expected «%s»\n' "$1" "$2" "$3" >&2
    failed=1
  fi
}

# shellcheck source=/dev/null
os_name="$(. /etc/os-release 2> /dev/null && echo "$PRETTY_NAME")"
show 'os' "${os_name:-unknown} (ImageOS ${ImageOS:-unset}, ImageVersion ${ImageVersion:-unset})"
show 'runner' "${RUNNER_ENVIRONMENT:-?} ${RUNNER_OS:-?}/${RUNNER_ARCH:-?}, CI=${CI:-unset}"
show 'arch and kernel' "$(uname -m), $(uname -r)"
show 'cpus' "$(nproc 2> /dev/null || echo '?') (visible to the job)"
limit="$(cat /sys/fs/cgroup/memory.max 2> /dev/null || echo max)"
total="$(awk '/^MemTotal/ {printf "%.1f GB", $2 / 1048576}' /proc/meminfo 2> /dev/null)"
show 'memory' "${total:-?} on the machine; cgroup limit: $limit"
show 'free disk' "$(df -h "$workspace" 2> /dev/null | awk 'NR == 2 {print $4 " of " $2}')"
show '/dev/shm' "$(df -h /dev/shm 2> /dev/null | awk 'NR == 2 {print $2}')"
show 'open files' "$(ulimit -n)"
show 'locale' "LANG=${LANG:-unset} LC_ALL=${LC_ALL:-unset}"
show 'time zone' "TZ=${TZ:-unset}, now $(date '+%Z %z')"
show 'user' "$(id -un) (uid $(id -u), groups $(id -Gn | tr ' ' ','))"
show 'HOME' "${HOME:-unset}"
fs_type="$(df -T "$workspace" 2> /dev/null | awk 'NR == 2 {print $2}')"
if probe="$(mktemp -d "$workspace/.env-report-XXXXXX" 2> /dev/null)" && [[ -d "$probe" ]]; then
  touch "$probe/a" "$probe/A"
  files="$(find "$probe" -type f | wc -l | tr -d ' ')"
  rm -rf "$probe"
  if [[ "$files" == 2 ]]; then case_sensitive=true; else case_sensitive=false; fi
else
  case_sensitive="unknown (cannot write to $workspace)"
fi
show 'file system' "${fs_type:-?}; case-sensitive: $case_sensitive"
show 'localhost' "$(getent hosts localhost 2> /dev/null | awk '{print $1}' | paste -s -d ' ' -)"
show 'bash' "${BASH_VERSION}"
show 'git' "$(version_of git --version)"
show 'curl' "$(version_of curl --version)"
show 'jq' "$(version_of jq --version)"
show 'openssl' "$(version_of openssl version)"
show 'docker' "$(docker version --format 'client {{.Client.Version}}, server {{.Server.Version}}' 2> /dev/null || echo 'not answering')"
show 'zstd' "$(version_of zstd --version)"
show 'xz' "$(version_of xz --version)"
show 'python3' "$(version_of python3 --version)"
show 'java' "$(version_of java -version)"

if [[ -n "${JITBOX_REQUIRE_LOCALE:-}" ]]; then
  require LANG "${LANG:-}" "$JITBOX_REQUIRE_LOCALE"
  require LC_ALL "${LC_ALL:-}" "$JITBOX_REQUIRE_LOCALE"
fi
if [[ -n "${JITBOX_REQUIRE_TIMEZONE:-}" ]]; then
  require TZ "${TZ:-}" "$JITBOX_REQUIRE_TIMEZONE"
fi
if [[ "${JITBOX_REQUIRE_CASE_SENSITIVE:-false}" == true ]]; then
  require 'case sensitivity of the checkout' "$case_sensitive" true
fi
exit "$failed"

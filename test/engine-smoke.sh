#!/usr/bin/env bash
# Smoke test with the real Docker and a fake gh: builds the image, starts one
# instance in the foreground, waits until dockerd answers inside the runner
# container, stops it and checks that nothing is left. Registers nothing on
# GitHub (the JIT configuration is fake, so the runner itself never connects).
#
#   test/engine-smoke.sh
#
# Needs 2 CPUs and 2 GB in Docker. CI runs it on Linux with Docker Engine.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
jitbox="$here/../bin/jitbox"
FAKE="$(mktemp -d "${TMPDIR:-/tmp}/jitbox-smoke.XXXXXX")"
export FAKE
mkdir "$FAKE/bin" "$FAKE/state"
cp "$here/fakes/gh" "$FAKE/bin/"
: > "$FAKE/runners"
export PATH="$FAKE/bin:$PATH"
export JITBOX_CONFIG="$FAKE/config" JITBOX_STATE="$FAKE/state"
export JITBOX_NAME="smoke-$$" JITBOX_REPO=octo/app JITBOX_IMAGE=jitbox-runner:smoke
export JITBOX_INSTANCES=1 JITBOX_MEMORY=2g

# The container's log says so once dockerd answers inside it.
dockerd_ready() {
  grep -hs 'ready inside the container' "$FAKE/state/jitbox-$JITBOX_NAME-1-"*.log
}

fail() {
  echo "FAIL: $*" >&2
  tail -n 40 "$FAKE/out" "$FAKE"/state/*.log >&2 2> /dev/null || :
  exit 1
}

finish() {
  "$jitbox" stop > /dev/null 2>&1 || :
  docker image rm "$JITBOX_IMAGE" > /dev/null 2>&1 || :
  rm -rf "$FAKE"
}
trap finish EXIT

uname -a
docker info --format 'Docker {{.ServerVersion}} on {{.OperatingSystem}}, {{.Architecture}}, {{.NCPU}} CPUs, cgroup v{{.CgroupVersion}}'
"$jitbox" run > "$FAKE/out" 2>&1 &
pid=$!

for _ in $(seq 300); do
  if dockerd_ready > /dev/null; then break; fi
  kill -0 "$pid" 2> /dev/null || fail 'jitbox run ended on its own'
  sleep 1
done
dockerd_ready || fail 'dockerd did not start inside the container within 300 s'

kill -TERM "$pid"
status=0
wait "$pid" || status=$?
[[ "$status" -eq 0 ]] || fail "jitbox run exited with $status after TERM"
left="$(docker ps -a --filter "name=^jitbox-$JITBOX_NAME-" --format '{{.Names}}')"
[[ -z "$left" ]] || fail "containers left behind: $left"
if pgrep -f "jitbox _loop 1 $JITBOX_NAME\$" > /dev/null; then fail 'a supervisor is still running'; fi
echo 'OK: started, dockerd answered inside, stopped, nothing left behind'

# Assertions written as [[ ... ]] end in "|| false": bash 3.2 does not stop
# a test on a failing [[ ]] that is not the test's last command.
#
# Shared setup: a fake docker and gh first in PATH, a state folder and a
# config path of their own, and the host name fixed to "box".
JITBOX="$BATS_TEST_DIRNAME/../bin/jitbox"

setup_fakes() {
  FAKE="$(mktemp -d "${BATS_TMPDIR:-/tmp}/jitbox-test.XXXXXX")"
  export FAKE
  mkdir -p "$FAKE/bin" "$FAKE/state"
  cp "$BATS_TEST_DIRNAME/fakes/docker" "$BATS_TEST_DIRNAME/fakes/gh" "$FAKE/bin/"
  # nohup only where a test asks for it: start would launch a real supervisor.
  cp "$BATS_TEST_DIRNAME/fakes/nohup" "$FAKE/"
  # JITBOX_TEST_BASH=/bin/bash runs jitbox with that bash (3.2 on macOS).
  if [[ -n "${JITBOX_TEST_BASH:-}" ]]; then
    ln -s "$JITBOX_TEST_BASH" "$FAKE/bin/bash"
  fi
  : > "$FAKE/containers"
  : > "$FAKE/runners"
  export PATH="$FAKE/bin:$PATH"
  export HOME="$FAKE"
  export JITBOX_STATE="$FAKE/state"
  export JITBOX_CONFIG="$FAKE/config"
  export JITBOX_NAME=box
  export JITBOX_REPO=octo/app
  unset JITBOX_INSTANCES JITBOX_CPUS_PER_INSTANCE JITBOX_MEMORY JITBOX_LABELS \
    JITBOX_RESERVED_PORTS JITBOX_RUNNER_IMAGE JITBOX_EXTRA_PACKAGES JITBOX_PIDS \
    JITBOX_RUNNER_GROUP_ID JITBOX_IMAGE JITBOX_SHM_SIZE JITBOX_RECHECK_POLLS GH_TOKEN
}

teardown_fakes() {
  # Kill any supervisor a test left behind (the tests' name is "box").
  pkill -f 'jitbox _loop [0-9]+ box$' 2> /dev/null || :
  pkill -f 'sleep 600' 2> /dev/null || :
  rm -rf "$FAKE"
}

# Waits up to 5 s for file $FAKE/$1.
wait_for() {
  for _ in $(seq 100); do
    [[ -f "$FAKE/$1" ]] && return 0
    sleep 0.05
  done
  return 1
}

# The lines of a file the fakes write, or nothing.
lines() {
  [[ -f "$FAKE/$1" ]] && cat "$FAKE/$1" || :
}

# The argument after $2 in file $1 (one argument per line).
arg_after() {
  awk -v flag="$2" 'take { print; exit } $0 == flag { take = 1 }' "$FAKE/$1"
}

# Runs one round of the supervisor of instance $1 and stops it with TERM, as
# `jitbox stop` does. Sets ROUND_STATUS.
# shellcheck disable=SC2034 # ROUND_STATUS is read by the tests
one_round() {
  # 3>&- : bats waits for every holder of its fd 3 before it moves on.
  "$JITBOX" _loop "$1" box > "$FAKE/loop.out" 2>&1 3>&- &
  local pid=$!
  wait_for run.pid
  kill -TERM "$pid"
  ROUND_STATUS=0
  wait "$pid" || ROUND_STATUS=$?
}

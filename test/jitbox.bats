#!/usr/bin/env bats
# The supervisor, run for real with a fake docker and gh in PATH. `start` is
# only ever run on paths that refuse before launching a supervisor.

bats_require_minimum_version 1.5.0

load helpers

setup() {
  setup_fakes
  cat > "$FAKE/containers" << 'EOF'
jitbox-box-1-20261120-010101
jitbox-box-2-20261120-010102
jitbox-box-3-20261120-010103
jitbox-box-1-test
jitbox-other-1-20261120-010104
jitbox-box-10-20261120-010105
EOF
  cat > "$FAKE/runners" << 'EOF'
1 jitbox-box-1-20261120-010101 false
2 jitbox-box-2-20261120-010102 false
3 jitbox-box-2-20261120-020202 true
4 jitbox-box-3-20261120-010103 false
5 jitbox-box-1-20261120-020202 true
6 jitbox-other-1-20261120-010104 false
EOF
}

teardown() {
  teardown_fakes
}

@test "version and help need no configuration" {
  unset JITBOX_REPO
  run "$JITBOX" version
  [ "$status" -eq 0 ]
  [[ "$output" =~ ^jitbox\ [0-9]+\.[0-9]+\.[0-9]+$ ]] || false
  run "$JITBOX" help
  [ "$status" -eq 0 ]
  [[ "$output" == *"jitbox start"* ]] || false
}

@test "an unknown command exits 64" {
  run "$JITBOX" frobnicate
  [ "$status" -eq 64 ]
}

@test "commands that talk to GitHub need JITBOX_REPO" {
  unset JITBOX_REPO
  run "$JITBOX" status
  [ "$status" -eq 78 ]
  [[ "$output" == *"JITBOX_REPO"* ]] || false
}

@test "a malformed JITBOX_REPO is refused" {
  JITBOX_REPO='octo/app; rm -rf /' run "$JITBOX" status
  [ "$status" -eq 78 ]
}

@test "stop 2 removes only the containers and idle runners of instance 2" {
  run "$JITBOX" stop 2
  [ "$status" -eq 0 ]
  [ "$(lines removed)" = "jitbox-box-2-20261120-010102" ]
  [ "$(lines deleted)" = "2" ]
}

@test "stop removes what every instance left, never busy runners or other names" {
  run "$JITBOX" stop
  [ "$status" -eq 0 ]
  [ "$(lines removed | sort | paste -s -d ' ' -)" = "jitbox-box-1-20261120-010101 jitbox-box-2-20261120-010102 jitbox-box-3-20261120-010103" ]
  [ "$(lines deleted | sort | paste -s -d ' ' -)" = "1 2 4" ]
}

@test "another host's runners are never touched" {
  JITBOX_NAME=other run "$JITBOX" stop
  [ "$(lines removed)" = "jitbox-other-1-20261120-010104" ]
  [ "$(lines deleted)" = "6" ]
}

@test "an instance number out of range exits 64 and touches nothing" {
  run "$JITBOX" stop 9
  [ "$status" -eq 64 ]
  run "$JITBOX" stop x
  [ "$status" -eq 64 ]
  [ -z "$(lines removed)" ]
  [ -z "$(lines deleted)" ]
}

@test "start refuses a public repository before building anything" {
  FAKE_VISIBILITY=public run "$JITBOX" start
  [ "$status" -eq 78 ]
  [[ "$output" == *"public"* ]] || false
  [ ! -f "$FAKE/build-args" ]
  [ -z "$(lines nohup-calls)" ]
}

@test "start refuses CPUs that Docker does not have, and starts no instance" {
  cp "$FAKE/nohup" "$FAKE/bin/"
  FAKE_NCPU=4 JITBOX_INSTANCES=3 run "$JITBOX" start
  [ "$status" -eq 1 ]
  [[ "$output" == *"CPUs 4-5"* ]] || false
  [ -z "$(lines nohup-calls)" ]
  [ ! -f "$FAKE/build-args" ]
}

@test "start checks the highest CPU of a set, not the last" {
  cp "$FAKE/nohup" "$FAKE/bin/"
  FAKE_NCPU=4 JITBOX_CPUS_1=5,2 run "$JITBOX" start 1
  [ "$status" -eq 1 ]
  [[ "$output" == *"CPUs 5,2"* ]] || false
}

@test "start: builds the image, locks down the state folder, launches the supervisor" {
  cp "$FAKE/nohup" "$FAKE/bin/"
  JITBOX_EXTRA_PACKAGES='jq postgresql-client-16' JITBOX_RUNNER_IMAGE=ghcr.io/actions/actions-runner:9.9.9 \
    JITBOX_INSTANCES=2 run "$JITBOX" start
  [ "$status" -eq 0 ]
  grep -qx 'EXTRA_PACKAGES=jq postgresql-client-16' "$FAKE/build-args"
  grep -qx 'RUNNER_IMAGE=ghcr.io/actions/actions-runner:9.9.9' "$FAKE/build-args"
  # shellcheck disable=SC2012 # one known folder
  [ "$(ls -ld "$FAKE/state" | cut -c 1-10)" = "drwx------" ]
  # nohup also launches caffeinate on macOS, in the background: no fixed order.
  grep -qE '/bin/jitbox _loop 1 box$' "$FAKE/nohup-calls"
  grep -qE '/bin/jitbox _loop 2 box$' "$FAKE/nohup-calls"
  [[ "$output" == *"Instance 2 running"*"CPUs 2-3"* ]] || false
}

@test "start says so when Docker is down" {
  FAKE_DOCKER_DOWN=1 run "$JITBOX" start
  [ "$status" -eq 69 ]
  [[ "$output" == *"Docker"* ]] || false
}

@test "one round: pinned CPUs, memory, process cap and no host socket" {
  one_round 2
  [ "$ROUND_STATUS" -eq 0 ]
  [ "$(arg_after run-args --cpuset-cpus)" = "2-3" ]
  [ "$(arg_after run-args --memory)" = "6g" ]
  [ "$(arg_after run-args --memory-swap)" = "6g" ]
  [ "$(arg_after run-args --pids-limit)" = "32768" ]
  [[ "$(arg_after run-args --name)" =~ ^jitbox-box-2-[0-9]{8}-[0-9]{6}$ ]] || false
  grep -qx -- --privileged "$FAKE/run-args"
  run ! grep -q -- --sysctl "$FAKE/run-args"
  run ! grep -q docker.sock "$FAKE/run-args"
}

@test "one round: the JIT configuration goes through standard input only" {
  one_round 1
  [ "$(cat "$FAKE/run-stdin")" = "U0VDUkVUSklU" ]
  run ! grep -q U0VDUkVUSklU "$FAKE/run-args"
  run ! grep -rq U0VDUkVUSklU "$FAKE/state"
  run ! grep -q U0VDUkVUSklU "$FAKE/loop.out"
}

@test "one round: labels, runner group and name in the JIT request" {
  JITBOX_RUNNER_GROUP_ID=3 one_round 1
  grep -qx 'labels\[\]=self-hosted' "$FAKE/jit-args"
  grep -qx 'labels\[\]=linux' "$FAKE/jit-args"
  grep -qx 'labels\[\]=jitbox' "$FAKE/jit-args"
  grep -qx 'labels\[\]=jitbox-box' "$FAKE/jit-args"
  grep -qx 'runner_group_id=3' "$FAKE/jit-args"
  grep -qE '^name=jitbox-box-1-[0-9]{8}-[0-9]{6}$' "$FAKE/jit-args"
  grep -qx 'repos/octo/app/actions/runners/generate-jitconfig' "$FAKE/jit-args"
}

@test "one round: TERM stops the container and forgets its runner" {
  one_round 1
  grep -q '^docker stop -t 30 jitbox-box-1-' "$FAKE/calls"
  grep -qx 77 "$FAKE/deleted"
}

@test "one round: reserved ports and custom sizes" {
  JITBOX_RESERVED_PORTS=54320-54329 JITBOX_MEMORY=4g JITBOX_CPUS_1=0,2 JITBOX_PIDS=1000 one_round 1
  [ "$(arg_after run-args --sysctl)" = "net.ipv4.ip_local_reserved_ports=54320-54329" ]
  [ "$(arg_after run-args --memory)" = "4g" ]
  [ "$(arg_after run-args --cpuset-cpus)" = "0,2" ]
  [ "$(arg_after run-args --pids-limit)" = "1000" ]
}

@test "the supervisor stops, without registering, if the repository is public" {
  FAKE_VISIBILITY=public run "$JITBOX" _loop 1 box
  [ "$status" -eq 78 ]
  [[ "$output" == *"public"* ]] || false
  [ ! -f "$FAKE/jit-args" ]
  [ ! -f "$FAKE/run-args" ]
}

@test "an unknown visibility is refused too (fail closed)" {
  FAKE_VISIBILITY=null run "$JITBOX" _loop 1 box
  [ "$status" -eq 78 ]
  [ ! -f "$FAKE/jit-args" ]
  cp "$FAKE/nohup" "$FAKE/bin/"
  FAKE_VISIBILITY=null run "$JITBOX" start
  [ "$status" -eq 78 ]
  FAKE_VISIBILITY=null run "$JITBOX" doctor
  [ "$status" -eq 1 ]
  FAKE_VISIBILITY=internal run "$JITBOX" doctor
  [ "$status" -eq 0 ]
}

@test "a waiting runner is removed when the repository turns public" {
  JITBOX_RECHECK_POLLS=1 "$JITBOX" _loop 1 box > "$FAKE/loop.out" 2>&1 3>&- &
  pid=$!
  wait_for run.pid
  echo public > "$FAKE/visibility"
  status=0
  wait "$pid" || status=$?
  [ "$status" -eq 78 ]
  grep -q "$(cat "$FAKE/run-name")" "$FAKE/removed"
  grep -qx 77 "$FAKE/deleted"
}

@test "a second supervisor for the same name and instance exits and removes nothing" {
  "$JITBOX" _loop 1 box > "$FAKE/loop.out" 2>&1 3>&- &
  first=$!
  wait_for run.pid
  running="$(cat "$FAKE/run-name")"
  # In the background with a deadline: a broken guard would loop forever.
  "$JITBOX" _loop 1 box > "$FAKE/second.out" 2>&1 3>&- &
  second=$!
  for _ in $(seq 100); do
    kill -0 "$second" 2> /dev/null || break
    sleep 0.05
  done
  if kill -0 "$second" 2> /dev/null; then
    kill -KILL "$second"
    echo "the second supervisor did not exit" >&2
    return 1
  fi
  status=0
  wait "$second" || status=$?
  [ "$status" -eq 75 ]
  grep -q "already running (PID $first)" "$FAKE/second.out"
  [ "$(cat "$FAKE/.jitbox/locks/box-1/pid")" = "$first" ]
  run ! grep -qx "$running" "$FAKE/removed"
  kill -TERM "$first"
  wait "$first" || :
}

@test "of two supervisors started at the same moment, exactly one runs" {
  "$JITBOX" _loop 1 box > "$FAKE/a.out" 2>&1 3>&- &
  a=$!
  "$JITBOX" _loop 1 box > "$FAKE/b.out" 2>&1 3>&- &
  b=$!
  wait_for run.pid
  sleep 1
  alive=0
  kill -0 "$a" 2> /dev/null && alive=$((alive + 1))
  kill -0 "$b" 2> /dev/null && alive=$((alive + 1))
  [ "$alive" -eq 1 ]
  kill -TERM "$a" "$b" 2> /dev/null || :
  wait "$a" "$b" || :
}

@test "a lock left by a killed supervisor is taken over" {
  mkdir -p "$FAKE/.jitbox/locks/box-1"
  echo 999999 > "$FAKE/.jitbox/locks/box-1/pid"
  one_round 1
  [ "$ROUND_STATUS" -eq 0 ]
  [ -f "$FAKE/run-args" ]
  [ ! -d "$FAKE/.jitbox/locks/box-1" ]
}

@test "stop kills a stuck supervisor, its subshells included, then cleans up" {
  cat > "$FAKE/bin/gh-hang" << 'EOF'
#!/usr/bin/env bash
# Hangs on the visibility check once a runner waits, like a stuck network call.
if [[ -f "$FAKE/run.pid" && "${*: -1}" == .visibility ]]; then exec sleep 600; fi
exec "$FAKE/bin/gh-real" "$@"
EOF
  mv "$FAKE/bin/gh" "$FAKE/bin/gh-real"
  mv "$FAKE/bin/gh-hang" "$FAKE/bin/gh"
  chmod +x "$FAKE/bin/gh"
  # A supervisor that ignores TERM while stuck: TERM is trapped, and the
  # trap waits for the hung call to return.
  JITBOX_RECHECK_POLLS=1 "$JITBOX" _loop 1 box > "$FAKE/loop.out" 2>&1 3>&- &
  first=$!
  wait_for run.pid
  sleep 6
  # Shorten stop's 45 s wait for the test.
  sed 's/seq 45/seq 2/' "$JITBOX" > "$FAKE/jitbox-fast"
  mkdir -p "$FAKE/fast/bin"
  cp "$FAKE/jitbox-fast" "$FAKE/fast/bin/jitbox"
  chmod +x "$FAKE/fast/bin/jitbox"
  run "$FAKE/fast/bin/jitbox" stop 1
  [[ "$output" == *"was killed"* ]] || false
  [[ "$output" != *"still has a supervisor"* ]] || false
  [ "$status" -eq 0 ]
  run ! kill -0 "$first"
  [ -z "$(pgrep -f 'jitbox _loop 1 box$' || :)" ]
  grep -q "$(cat "$FAKE/run-name")" "$FAKE/removed"
}

@test "stop finds a live supervisor by its command line and stops it" {
  "$JITBOX" _loop 1 box > "$FAKE/loop.out" 2>&1 3>&- &
  first=$!
  wait_for run.pid
  run "$JITBOX" stop 1
  [ "$status" -eq 0 ]
  [[ "$output" == *"Instance 1 stopped (PID $first)"* ]] || false
  run ! kill -0 "$first"
  grep -qx 77 "$FAKE/deleted"
}

@test "a GitHub error while listing runners deletes nothing" {
  FAKE_GH_LIST_ERROR=1 run "$JITBOX" stop
  [ "$status" -eq 0 ]
  [ -z "$(lines deleted)" ]
  [[ "$output" != *"removing idle runner"* ]] || false
}

@test "instance numbers with leading zeros are refused" {
  JITBOX_INSTANCES=010 run "$JITBOX" config
  [ "$status" -eq 78 ]
  run "$JITBOX" stop 01
  [ "$status" -eq 64 ]
}

@test "a ~/ state folder is expanded, a relative one refused" {
  # shellcheck disable=SC2088 # jitbox expands it, not the shell
  JITBOX_STATE='~/jb' run "$JITBOX" config
  [ "$status" -eq 0 ]
  [[ "$output" == *"state:            $FAKE/jb"* ]] || false
  JITBOX_STATE=relative/dir run "$JITBOX" config
  [ "$status" -eq 78 ]
}

@test "the architecture label comes from Docker" {
  run "$JITBOX" config
  [[ "$output" == *"labels:           self-hosted linux arm64 jitbox jitbox-box"* ]] || false
}

@test "shm size goes to docker run when set" {
  JITBOX_SHM_SIZE=2g one_round 1
  [ "$(arg_after run-args --shm-size)" = "2g" ]
}

@test "config file: parsed, never executed, and the environment wins" {
  cat > "$FAKE/config" << EOF
# a comment
JITBOX_MEMORY=4g
JITBOX_INSTANCES="2"
export JITBOX_PIDS='500'
JITBOX_STATE=/x/\$(touch $FAKE/pwned)
PATH=/nowhere
EOF
  unset JITBOX_STATE
  JITBOX_INSTANCES=3 run "$JITBOX" config
  [ ! -e "$FAKE/pwned" ]
  [[ "$output" == *"memory:           4g per container"* ]] || false
  [[ "$output" == *"instances:        3"* ]] || false
  [[ "$output" == *"pids:             500 per container"* ]] || false
  # shellcheck disable=SC2016 # the literal text is the point
  [[ "$output" == *'state:            /x/$(touch'* ]] || false
  [[ "$output" == *"PATH=/nowhere"* || "$output" == *"line"*"ignored"* ]] || false
}

@test "config file: a value that fails validation is refused" {
  # shellcheck disable=SC2016 # written unexpanded on purpose
  echo 'JITBOX_LABELS=$(touch /tmp/x)' > "$FAKE/config"
  run "$JITBOX" config
  [ "$status" -eq 78 ]
  [[ "$output" == *"JITBOX_LABELS"* ]] || false
}

@test "invalid sizes are refused" {
  JITBOX_MEMORY=lots run "$JITBOX" config
  [ "$status" -eq 78 ]
  JITBOX_INSTANCES=0 run "$JITBOX" config
  [ "$status" -eq 78 ]
  JITBOX_NAME=Bad_Name run "$JITBOX" config
  [ "$status" -eq 78 ]
  JITBOX_RESERVED_PORTS='1;2' run "$JITBOX" config
  [ "$status" -eq 78 ]
  JITBOX_EXTRA_PACKAGES='jq; curl evil' run "$JITBOX" config
  [ "$status" -eq 78 ]
  JITBOX_EXTRA_PACKAGES='jq -oDpkg::Pre-Invoke::=x' run "$JITBOX" config
  [ "$status" -eq 78 ]
  JITBOX_REPO=octo/.. run "$JITBOX" config
  [ "$status" -eq 0 ]
  JITBOX_REPO=octo/.. run "$JITBOX" status
  [ "$status" -eq 78 ]
}

@test "a long host name is cut with a hash, so near-identical names differ" {
  mkdir -p "$FAKE/hn"
  # shellcheck disable=SC2016 # expanded by the fake, not here
  printf '#!/bin/sh\necho "$FAKE_HOST"\n' > "$FAKE/hn/hostname"
  printf '#!/bin/sh\nexit 1\n' > "$FAKE/hn/scutil"
  chmod +x "$FAKE/hn/hostname" "$FAKE/hn/scutil"
  unset JITBOX_NAME
  FAKE_HOST=Daniels-MacBook-Pro PATH="$FAKE/hn:$PATH" run "$JITBOX" config
  [[ "$output" == *"name:             daniels-macbook-pro"$'\n'* ]] || false
  a="$(FAKE_HOST=Daniels-MacBook-Pro-Max-2 PATH="$FAKE/hn:$PATH" "$JITBOX" config | sed -nE 's/^name: +//p')"
  b="$(FAKE_HOST=Daniels-MacBook-Pro-Max-3 PATH="$FAKE/hn:$PATH" "$JITBOX" config | sed -nE 's/^name: +//p')"
  [ "$a" != "$b" ]
  [[ "$a" =~ ^[a-z0-9]([a-z0-9-]{0,18}[a-z0-9])?$ ]] || false
}

@test "the default name comes from the host name, made safe" {
  unset JITBOX_NAME
  run "$JITBOX" config
  [ "$status" -eq 0 ]
  name="$(sed -nE 's/^name: +//p' <<< "$output")"
  [[ "$name" =~ ^[a-z0-9]([a-z0-9-]{0,18}[a-z0-9])?$ ]] || false
}

@test "check-update: 0 when current, 1 when behind" {
  FAKE_LATEST=v2.339.0 JITBOX_RUNNER_IMAGE=ghcr.io/actions/actions-runner:2.339.0 run "$JITBOX" check-update
  [ "$status" -eq 0 ]
  FAKE_LATEST=v2.340.0 JITBOX_RUNNER_IMAGE=ghcr.io/actions/actions-runner:2.339.0 run "$JITBOX" check-update
  [ "$status" -eq 1 ]
  [[ "$output" == *"2.340.0"* ]] || false
}

@test "check-update reads the version pinned in the Dockerfile" {
  pinned="$(sed -nE 's/^ARG RUNNER_IMAGE=ghcr.io\/actions\/actions-runner:([0-9.]+)@sha256:[0-9a-f]{64}$/\1/p' "$BATS_TEST_DIRNAME/../image/Dockerfile")"
  [ -n "$pinned" ]
  FAKE_LATEST="v$pinned" run "$JITBOX" check-update
  [ "$status" -eq 0 ]
}

@test "check-update: 2 when the version cannot be read" {
  JITBOX_RUNNER_IMAGE=my/runner:latest run "$JITBOX" check-update
  [ "$status" -eq 2 ]
}

@test "doctor fails on a public repository and on a session that is not admin" {
  FAKE_VISIBILITY=public run "$JITBOX" doctor
  [ "$status" -eq 1 ]
  [[ "$output" == *"FAIL"*"public"* ]] || false
  FAKE_ADMIN=false run "$JITBOX" doctor
  [ "$status" -eq 1 ]
  [[ "$output" == *"not admin"* ]] || false
}

@test "doctor passes on a sane setup" {
  run "$JITBOX" doctor
  [ "$status" -eq 0 ]
  [[ "$output" != *"FAIL"* ]] || false
}

@test "doctor fails when instances need more CPUs than Docker has" {
  FAKE_NCPU=4 JITBOX_INSTANCES=3 run "$JITBOX" doctor
  [ "$status" -eq 1 ]
  [[ "$output" == *"need 6 CPUs"* ]] || false
}

@test "a symlinked jitbox still finds its image folder" {
  ln -s "$JITBOX" "$FAKE/bin/jitbox-link"
  run "$FAKE/bin/jitbox-link" config
  [ "$status" -eq 0 ]
  [[ "$output" == *"runner image:     ghcr.io/actions/actions-runner:"* ]] || false
}

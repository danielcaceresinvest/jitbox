#!/usr/bin/env bats
# jitbox run (the foreground mode) and what changes per platform, with a fake
# docker, gh and uname in PATH.

bats_require_minimum_version 1.5.0

load helpers

WSL2=6.6.87.2-microsoft-standard-WSL2
WSL1=4.4.0-19041-Microsoft

setup() {
  setup_fakes
}

teardown() {
  teardown_fakes
}

# Puts the fake uname in PATH, with $1 as the kernel release.
on_kernel() {
  cp "$BATS_TEST_DIRNAME/fakes/uname" "$FAKE/bin/"
  export FAKE_KERNEL="$1"
}

# Starts `jitbox run` in the background and waits for its runner.
start_run() {
  "$JITBOX" run > "$FAKE/run.out" 2>&1 3>&- &
  RUN_PID=$!
  wait_for run.pid
}

@test "run stays in the foreground, shows the log, and TERM stops everything" {
  start_run
  sleep 1
  kill -0 "$RUN_PID"
  kill -TERM "$RUN_PID"
  status=0
  wait "$RUN_PID" || status=$?
  [ "$status" -eq 0 ]
  grep -q 'waiting for a job' "$FAKE/run.out"
  grep -q 'Instance 1 stopped' "$FAKE/run.out"
  grep -qx 77 "$FAKE/deleted"
  [ -z "$(pgrep -f 'jitbox _loop [0-9]+ box$' || :)" ]
}

@test "run stops its supervisors when the terminal closes" {
  start_run
  kill -HUP "$RUN_PID"
  status=0
  wait "$RUN_PID" || status=$?
  [ "$status" -eq 0 ]
  grep -qx 77 "$FAKE/deleted"
  [ -z "$(pgrep -f 'jitbox _loop [0-9]+ box$' || :)" ]
}

@test "run refuses an instance that is already running, and leaves it alone" {
  "$JITBOX" _loop 1 box > "$FAKE/loop.out" 2>&1 3>&- &
  first=$!
  wait_for run.pid
  run "$JITBOX" run
  [ "$status" -eq 75 ]
  [[ "$output" == *"already running"* ]] || false
  kill -0 "$first"
  kill -TERM "$first"
  wait "$first" || :
}

@test "run ends with an error when its supervisor stops by itself" {
  JITBOX_RECHECK_POLLS=1 start_run
  echo public > "$FAKE/visibility"
  status=0
  wait "$RUN_PID" || status=$?
  [ "$status" -eq 1 ]
  grep -q 'every supervisor has stopped' "$FAKE/run.out"
}

@test "start on WSL 2 recommends run; elsewhere it does not" {
  cp "$FAKE/nohup" "$FAKE/bin/"
  on_kernel "$WSL2"
  run "$JITBOX" start
  [ "$status" -eq 0 ]
  [[ "$output" == *"use jitbox run"* ]] || false
  on_kernel 6.8.0-49-generic
  run "$JITBOX" start
  [ "$status" -eq 0 ]
  [[ "$output" != *"use jitbox run"* ]] || false
}

@test "doctor: WSL 2 passes as experimental, WSL 1 fails" {
  on_kernel "$WSL2"
  run "$JITBOX" doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"WSL 2"*"experimental"* ]] || false
  on_kernel "$WSL1"
  run "$JITBOX" doctor
  [ "$status" -eq 1 ]
  [[ "$output" == *"FAIL"*"WSL 1"* ]] || false
}

@test "doctor on Linux warns that there is no VM around Docker" {
  on_kernel 6.8.0-49-generic
  run "$JITBOX" doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"no VM in between"* ]] || false
}

@test "the hint when Docker is down fits the platform" {
  on_kernel "$WSL2"
  FAKE_DOCKER_DOWN=1 run "$JITBOX" start
  [ "$status" -eq 69 ]
  [[ "$output" == *"WSL integration"* ]] || false
  on_kernel 6.8.0-49-generic
  FAKE_DOCKER_DOWN=1 run "$JITBOX" start
  [ "$status" -eq 69 ]
  [[ "$output" == *"Docker service"* ]] || false
}

@test "run waits for Docker to answer, then starts the supervisor" {
  : > "$FAKE/docker-down"
  "$JITBOX" run > "$FAKE/run.out" 2>&1 3>&- &
  RUN_PID=$!
  for _ in $(seq 100); do
    grep -q 'waiting for Docker' "$FAKE/run.out" 2> /dev/null && break
    sleep 0.05
  done
  grep -q 'waiting for Docker' "$FAKE/run.out"
  rm -f "$FAKE/docker-down"
  for _ in $(seq 200); do
    [[ -f "$FAKE/run.pid" ]] && break
    sleep 0.05
  done
  [ -f "$FAKE/run.pid" ]
  kill -TERM "$RUN_PID"
  status=0
  wait "$RUN_PID" || status=$?
  [ "$status" -eq 0 ]
  grep -qx 77 "$FAKE/deleted"
}

@test "run stops cleanly on TERM while waiting for Docker" {
  : > "$FAKE/docker-down"
  "$JITBOX" run > "$FAKE/run.out" 2>&1 3>&- &
  RUN_PID=$!
  for _ in $(seq 100); do
    grep -q 'waiting for Docker' "$FAKE/run.out" 2> /dev/null && break
    sleep 0.05
  done
  grep -q 'waiting for Docker' "$FAKE/run.out"
  kill -TERM "$RUN_PID"
  status=0
  wait "$RUN_PID" || status=$?
  [ "$status" -eq 0 ]
  [ ! -f "$FAKE/run.pid" ]
}

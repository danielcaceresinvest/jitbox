#!/usr/bin/env bats
# The routing example, on a throwaway git repository.

bats_require_minimum_version 1.5.0

ROUTE="$BATS_TEST_DIRNAME/../examples/route/route.sh"

setup() {
  REPO_DIR="$(mktemp -d "${BATS_TMPDIR:-/tmp}/jitbox-route.XXXXXX")"
  cd "$REPO_DIR" || return 1
  git init -q -b main
  git config user.email test@example.invalid
  git config user.name test
  mkdir -p .github src/auth docs
  printf '.github/*\nsrc/auth/*   # sign-in code\n\n# comment\n' > .github/jitbox-hosted-paths
  echo one > docs/readme.md
  git add -A
  git commit -qm base
  BASE="$(git rev-parse HEAD)"
  unset HOSTED_AVAILABLE DEFAULT_RUNNER HOSTED_LABEL HOSTED_PATHS_FILE
  export EVENT_NAME=pull_request SAME_REPO=true PR_BASE_SHA="$BASE"
}

teardown() {
  rm -rf "$REPO_DIR"
}

# Commits a change to path $1 and sets PR_HEAD_SHA and PUSH_SHA.
change() {
  mkdir -p "$(dirname "$1")"
  echo "$RANDOM" >> "$1"
  git add -A
  git commit -qm "change $1"
  export PR_HEAD_SHA PUSH_SHA
  PR_HEAD_SHA="$(git rev-parse HEAD)"
  PUSH_SHA="$PR_HEAD_SHA"
}

@test "an ordinary change goes to the default runner, self-hosted" {
  change docs/readme.md
  run --separate-stderr bash "$ROUTE"
  [ "$status" -eq 0 ]
  [ "$output" = "runner=self-hosted" ]
}

@test "DEFAULT_RUNNER=hosted sends ordinary changes to GitHub" {
  change docs/readme.md
  DEFAULT_RUNNER=hosted run --separate-stderr bash "$ROUTE"
  [ "$output" = "runner=hosted" ]
}

@test "a hosted path goes to GitHub, nested folders included" {
  change src/auth/deep/session.ts
  run --separate-stderr bash "$ROUTE"
  [ "$output" = "runner=hosted" ]
  [[ "$stderr" == *"src/auth/*"* ]] || false
}

@test "a fork never runs on your machine, even without hosted minutes" {
  change docs/readme.md
  SAME_REPO=false HOSTED_AVAILABLE=false run --separate-stderr bash "$ROUTE"
  [ "$output" = "runner=hosted" ]
}

@test "without hosted minutes, everything else goes to jitbox" {
  change .github/workflows/ci.yml
  HOSTED_AVAILABLE=false run --separate-stderr bash "$ROUTE"
  [ "$output" = "runner=self-hosted" ]
}

@test "the hosted label sends a pull request to GitHub" {
  change docs/readme.md
  HOSTED_LABEL=true run --separate-stderr bash "$ROUTE"
  [ "$output" = "runner=hosted" ]
}

@test "a push with no before commit goes to GitHub" {
  change docs/readme.md
  EVENT_NAME=push PUSH_BEFORE_SHA=0000000000000000000000000000000000000000 run --separate-stderr bash "$ROUTE"
  [ "$output" = "runner=hosted" ]
}

@test "a push compares before and after" {
  change docs/readme.md
  EVENT_NAME=push PUSH_BEFORE_SHA="$BASE" run --separate-stderr bash "$ROUTE"
  [ "$output" = "runner=self-hosted" ]
  change src/auth/login.ts
  EVENT_NAME=push PUSH_BEFORE_SHA="$BASE" run --separate-stderr bash "$ROUTE"
  [ "$output" = "runner=hosted" ]
}

@test "a head commit missing from the clone goes to GitHub" {
  change docs/readme.md
  PR_HEAD_SHA=1111111111111111111111111111111111111111 run --separate-stderr bash "$ROUTE"
  [ "$status" -eq 0 ]
  [ "$output" = "runner=hosted" ]
}

@test "unrelated histories (no merge base) go to GitHub" {
  git checkout -q --orphan other
  git rm -rqf .
  echo x > lonely
  git add lonely
  git commit -qm lonely
  export PR_HEAD_SHA
  PR_HEAD_SHA="$(git rev-parse HEAD)"
  run --separate-stderr bash "$ROUTE"
  [ "$output" = "runner=hosted" ]
  [[ "$stderr" == *"cannot compare"* ]] || false
}

@test "bad input fails" {
  change docs/readme.md
  EVENT_NAME=schedule run bash "$ROUTE"
  [ "$status" -eq 1 ]
  PR_HEAD_SHA=nope run bash "$ROUTE"
  [ "$status" -eq 1 ]
  HOSTED_AVAILABLE=maybe run bash "$ROUTE"
  [ "$status" -eq 1 ]
}

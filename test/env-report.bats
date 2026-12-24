#!/usr/bin/env bats
# The env-report action script: it always prints, and only fails on the
# requirements that are turned on.

REPORT="$BATS_TEST_DIRNAME/../env-report/env-report.sh"

setup() {
  WORK="$(mktemp -d "${BATS_TMPDIR:-/tmp}/jitbox-env.XXXXXX")"
  export GITHUB_WORKSPACE="$WORK"
  unset JITBOX_REQUIRE_LOCALE JITBOX_REQUIRE_TIMEZONE JITBOX_REQUIRE_CASE_SENSITIVE
}

teardown() {
  rm -rf "$WORK"
}

@test "with no requirements it prints and passes" {
  run bash "$REPORT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"time zone:"* ]] || false
  [[ "$output" == *"case-sensitive:"* ]] || false
  [ -z "$(ls -A "$WORK")" ]
}

@test "a time zone requirement fails on another time zone" {
  TZ=Europe/Madrid JITBOX_REQUIRE_TIMEZONE=UTC run bash "$REPORT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"TZ is «Europe/Madrid», expected «UTC»"* ]] || false
  TZ=UTC JITBOX_REQUIRE_TIMEZONE=UTC run bash "$REPORT"
  [ "$status" -eq 0 ]
}

@test "a format string in a requirement is printed, not interpreted" {
  TZ=UTC JITBOX_REQUIRE_TIMEZONE='%s%n' run bash "$REPORT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"expected «%s%n»"* ]] || false
}

@test "an unwritable workspace makes case sensitivity unknown, never true" {
  GITHUB_WORKSPACE=/nonexistent/dir JITBOX_REQUIRE_CASE_SENSITIVE=true run bash "$REPORT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"unknown"* ]] || false
}

@test "an unset required variable says so and how to fix it" {
  unset LC_ALL TZ
  LANG=C.UTF-8 JITBOX_REQUIRE_LOCALE=C.UTF-8 JITBOX_REQUIRE_TIMEZONE=UTC run bash "$REPORT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"LC_ALL is unset, expected «C.UTF-8» (set it in the env of the job)"* ]] || false
  [[ "$output" == *"TZ is unset, expected «UTC»"* ]] || false
  [[ "$output" != *"LANG is"* ]] || false
}

@test "a locale requirement checks LANG and LC_ALL" {
  LANG=C.UTF-8 LC_ALL=POSIX JITBOX_REQUIRE_LOCALE=C.UTF-8 run bash "$REPORT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"LC_ALL is «POSIX»"* ]] || false
}

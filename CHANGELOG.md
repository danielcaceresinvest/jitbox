# Changelog

## 0.1.0 (unreleased)

First public version.

- `jitbox start | stop | status | logs | doctor | check-update | config`.
- Ephemeral just-in-time runners, one job per container, with Docker inside the container.
- Several instances with pinned CPUs, memory and process caps. Each instance only removes containers and idle runners with its own name and number, and a second supervisor with the same name and instance refuses to start.
- Recovers from sleep: discards the interrupted container and registers a new runner.
- Serves only private and internal repositories: checked at start, before every runner and every 5 minutes while a runner waits.
- `JITBOX_SHM_SIZE` for `/dev/shm`.
- Runner image: `ghcr.io/actions/actions-runner:2.339.1`, pinned by digest, plus `iptables`, `libatomic1`, `zstd`, `xz`, `C.UTF-8` and 65536 open files.
- `env-report` composite action to log and check the runner environment. Its checks read `LANG`, `LC_ALL` and `TZ` as the job sets them.
- Routing example between GitHub-hosted runners and jitbox.

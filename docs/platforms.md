# Platforms

| Platform | Status |
|---|---|
| macOS with Docker Desktop | Supported. Real jobs have run on Apple silicon. |
| Linux with Docker Engine | **Experimental.** The tests and a start-stop smoke test pass on Linux. No real job has run yet. |
| Windows with WSL 2 and Docker Desktop | **Experimental.** Written for it, never run on a real Windows PC. |

It is the same `jitbox` script everywhere, and the jobs are always Linux jobs. If you try an experimental platform, please report what you see in an issue, also when everything works. [CONTRIBUTING.md](../CONTRIBUTING.md) explains how.

Read [security.md](security.md) first: what a job can reach depends on the platform.

## Linux

1. Install [Docker Engine](https://docs.docker.com/engine/install/) and [GitHub CLI](https://cli.github.com), and run `gh auth login`.
2. Check that your user can run `docker info` without `sudo`.
3. Install jitbox from source and follow the quick start in the [README](../README.md).

`jitbox start` works as on a Mac. `jitbox run` does the same in the foreground and stops everything on Ctrl-C or TERM, which suits a service manager.

Known gaps:

- Nothing keeps the machine awake while a job runs. On a Mac, jitbox uses `caffeinate`.
- jitbox does not start on its own after a reboot.

## Windows

jitbox runs inside a WSL 2 distro, such as Ubuntu, and uses Docker Desktop.

1. In PowerShell, run `wsl --install -d Ubuntu` if you have no distro yet, and `wsl --update`. `wsl -l -v` must show version 2 for the distro.
2. Install [Docker Desktop](https://docs.docker.com/desktop/features/wsl/) with the WSL 2 engine. In Settings → Resources → WSL Integration, turn on your distro.
3. Open the distro. Install [GitHub CLI](https://github.com/cli/cli/blob/trunk/docs/install_linux.md) in it and run `gh auth login`.
4. Clone jitbox **inside the distro** (for example in `~`), not under `/mnt/c`.
5. Configure it as in the quick start of the [README](../README.md) and run `jitbox doctor`.
6. Start it with `jitbox run` and keep that window open.

Why `jitbox run` and not `jitbox start`: by default, WSL shuts a distro down after about 15 seconds idle (`instanceIdleTimeout` in [`.wslconfig`](https://learn.microsoft.com/en-us/windows/wsl/wsl-config)), and background processes may not count as activity.

Known gaps:

- **Sleep.** jitbox notices that the machine slept because the clock jumps. The clock of WSL can stay behind after Windows wakes up, so jitbox may not notice. If a runner looks stuck after sleep, press Ctrl-C and run `jitbox run` again.
- Nothing keeps Windows awake while a job runs.
- jitbox does not start on its own with Windows.
- There are no Windows jobs: `runs-on: windows-latest` stays on GitHub.

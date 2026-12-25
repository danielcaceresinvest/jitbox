# Platforms

| Platform | Status |
|---|---|
| macOS with Docker Desktop | Supported. Real jobs have run on Apple silicon. |
| Linux with Docker Engine | **Experimental.** The tests and a start-stop smoke test pass on Linux. No real job has run yet. |
| Windows with WSL 2 and Docker Desktop | **Experimental.** Real jobs have run on one Windows 11 PC ([report](https://github.com/danielcaceresinvest/jitbox/issues/1)). |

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

1. In PowerShell **as administrator**, run `wsl --install -d Ubuntu` if you have no distro yet, and `wsl --update`. If Windows rejects the first command because WSL itself is missing, run `wsl --install` before it. `wsl -l -v` must show version 2 for the distro.
2. Install [Docker Desktop](https://docs.docker.com/desktop/features/wsl/) with the WSL 2 engine. In Settings → Resources → WSL Integration, turn on your distro.
3. Open the distro. Install [GitHub CLI](https://github.com/cli/cli/blob/trunk/docs/install_linux.md) in it and run `gh auth login`.
4. Clone jitbox **inside the distro** (for example in `~`), not under `/mnt/c`.
5. Configure it as in the quick start of the [README](../README.md) and run `jitbox doctor`. By default WSL 2 gets half of the memory of Windows, so on a 16 GB PC `doctor` warns that the default `JITBOX_MEMORY=6g` leaves under 2 GB to other containers. If you run others, set `JITBOX_MEMORY=4g`, or raise `memory=` in `.wslconfig`.
6. Start it with `jitbox run` and keep that window open.

Why `jitbox run` and not `jitbox start`: by default, WSL shuts a distro down after about 15 seconds idle (`instanceIdleTimeout` in [`.wslconfig`](https://learn.microsoft.com/en-us/windows/wsl/wsl-config)), and background processes may not count as activity. In the one test so far, `jitbox start` was still alive after 5 minutes with every window closed, probably because Docker Desktop keeps a process open in the distro. Do not count on it: it may depend on your setup.

### Starting with Windows

To start jitbox automatically when you sign in to Windows, register a Task Scheduler task in PowerShell (administrator privileges are not required). `jitbox run` waits until Docker Desktop is ready before starting the supervisor.

```powershell
$distro = 'Ubuntu'
$jitbox = '/home/<user>/jitbox/bin/jitbox'

$action   = New-ScheduledTaskAction -Execute 'wsl.exe' -Argument "-d $distro -- /bin/bash -lc `"$jitbox run`""
$trigger  = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
$settings = New-ScheduledTaskSettingsSet `
  -AllowStartIfOnBatteries `
  -DontStopIfGoingOnBatteries `
  -ExecutionTimeLimit ([TimeSpan]::Zero) `
  -StartWhenAvailable

Register-ScheduledTask -TaskName 'jitbox' -Action $action -Trigger $trigger -Settings $settings `
  -Description 'Run jitbox ephemeral GitHub Actions runner in WSL 2'
```

The task opens a Windows Terminal or console window at logon. Closing that window stops jitbox.

To remove it:

```powershell
Stop-ScheduledTask -TaskName 'jitbox' -ErrorAction SilentlyContinue
Unregister-ScheduledTask -TaskName 'jitbox' -Confirm:$false
```

Known gaps:

- **Closing the window during a job.** jitbox stops the container and removes the runner, but WSL may shut the distro down before a busy job has stopped. The next `jitbox run` removes a container left behind. Press Ctrl-C and wait for it to finish instead.
- **Sleep.** jitbox notices that the machine slept because the clock jumps. The clock of WSL can stay behind after Windows wakes up, so jitbox may not notice. If a runner looks stuck after sleep, press Ctrl-C and run `jitbox run` again.
- Nothing keeps Windows awake while a job runs.
- There are no Windows jobs: `runs-on: windows-latest` stays on GitHub.

# jitbox

Ephemeral, just-in-time GitHub Actions runners in Docker on your Mac. Linux and Windows (WSL 2) are experimental.

jitbox turns a Mac with Docker Desktop into a pool of clean, single-use GitHub Actions runners for your **private** repositories. Every job gets a fresh container with its own Docker daemon inside, and the container is deleted when the job ends, just like a GitHub-hosted runner.

[Español](README.es.md)

> [!WARNING]
> A self-hosted runner executes the code of your workflows on your machine, in a **privileged** container. Use jitbox only with private repositories whose code you trust. jitbox refuses public repositories. Read [docs/security.md](docs/security.md) before you start.

## Why

- **Your GitHub-hosted minutes ran out**, or your test suite takes longer to run on 2 shared CPUs than it does on your laptop.
- **You want hosted-runner hygiene on your own hardware.** Every job gets a new container. Nothing leaks from one job to the next: no caches, no Docker images, no stray processes.
- **Your jobs use Docker.** `docker compose up`, `supabase start` or Testcontainers work as on `ubuntu-latest`, because `dockerd` runs inside the job's container. Ports land on the runner's own `127.0.0.1`. Jobs never see your Mac's Docker socket, so they cannot touch your local containers.

## How it works

```
 jitbox start ──► supervisor (one per instance, runs in the background)
                    │
                    │  1. POST /repos/{repo}/actions/runners/generate-jitconfig
                    │     (one-time runner credential, kept in memory only)
                    │  2. docker run --privileged … jitbox-runner
                    │     credential piped through stdin, never on disk or argv
                    ▼
              ┌───────────────────────────────┐
              │ container (one job)           │
              │  dockerd  ◄── your job's      │
              │  runner        docker calls   │
              └───────────────────────────────┘
                    │  3. job done: runner exits, container and volume removed
                    └─► back to 1
```

- **Just-in-time runners.** Each runner is registered for exactly one job through GitHub's [JIT API](https://docs.github.com/en/rest/actions/self-hosted-runners#create-configuration-for-a-just-in-time-runner-for-a-repository). There is no long-lived registration token to store.
- **Docker inside the container.** It works like `docker:dind`, but in the runner itself, so the job's containers share its network.
- **Sleep-aware.** If the Mac sleeps in the middle of a job, the supervisor discards that container when the Mac wakes up, removes the stale runner from GitHub and registers a new one. While a supervisor runs, `caffeinate` keeps the Mac from idle sleep.
- **Several instances.** Each instance is its own supervisor with pinned CPUs (`--cpuset-cpus`), a memory cap and a process cap. An instance only removes containers and idle runners that carry its own name (`JITBOX_NAME`) and instance number, and never a busy runner. jitbox refuses to run two supervisors with the same name and instance on one Mac. Give every machine, and every config that serves another repository, its own `JITBOX_NAME`.

## Requirements

- macOS with [Docker Desktop](https://www.docker.com/products/docker-desktop/) (Apple silicon or Intel). Linux with Docker Engine and Windows with WSL 2 are **experimental**: see [docs/platforms.md](docs/platforms.md) for the setup and the known gaps, and [CONTRIBUTING.md](CONTRIBUTING.md) to help test them.
- [GitHub CLI](https://cli.github.com) (`gh`) with a session that is **admin** on the repository. GitHub requires admin to register runners. A fine-grained token with *Administration: Read and write* on that one repository, exported as `GH_TOKEN`, is enough.
- bash 3.2 or newer (the one in macOS is fine).

## Install

With Homebrew:

```sh
brew install danielcaceresinvest/tap/jitbox
```

From source:

```sh
git clone https://github.com/danielcaceresinvest/jitbox.git
ln -s "$PWD/jitbox/bin/jitbox" /usr/local/bin/jitbox   # or anywhere on your PATH
```

## Quick start

```sh
mkdir -p ~/.config/jitbox
echo 'JITBOX_REPO=your-org/your-private-repo' >> ~/.config/jitbox/config
jitbox doctor     # checks Docker, gh, the repository and the sizing
jitbox start      # builds the image and starts the supervisor
jitbox status
```

Then target the runners in a workflow:

```yaml
jobs:
  test:
    runs-on: [self-hosted, linux, jitbox]
    steps:
      - uses: actions/checkout@v7
      - run: docker compose up -d && npm test
```

Every jitbox runner carries the labels `self-hosted`, `linux`, its architecture (`arm64` on Apple silicon, `x64` on Intel), `jitbox` and `jitbox-<name>`, where `<name>` identifies the machine. Change the first four with `JITBOX_LABELS`.

## Commands

| Command | What it does |
|---|---|
| `jitbox start [N]` | Builds the image and starts instance N, or all `JITBOX_INSTANCES`. |
| `jitbox run [N]` | The same as `start`, but in the foreground: shows the logs, and stops everything on Ctrl-C or when the terminal closes. Use it on Windows. |
| `jitbox stop [N]` | Stops instance N, or all of them. Removes their containers and idle runners. A job that is running fails, and you re-run it from GitHub. |
| `jitbox status` | Lists supervisors, containers and this machine's runners on GitHub. |
| `jitbox logs [N]` | Follows the supervisor logs. Each container also leaves a log in `~/.jitbox/`, and the last 30 per instance are kept. |
| `jitbox doctor` | Checks Docker, `gh`, repository visibility, admin rights, CPU and memory sizing, and the runner version. |
| `jitbox check-update` | Exit 0 if the runner image is the latest `actions/runner` release, 1 if a newer one exists, 2 if unknown. |
| `jitbox config` | Prints the settings in effect. |

After a reboot, run `jitbox start` again. Supervisors do not start on their own.

## Configuration

Settings come from environment variables or from `~/.config/jitbox/config` (`$XDG_CONFIG_HOME/jitbox/config` if you set that), as `KEY=value` lines. The environment wins. The file is parsed, never executed. `JITBOX_CONFIG` points to another file. Run `jitbox stop` before you change `JITBOX_NAME` or `JITBOX_STATE`: `stop` finds supervisors by their name.

| Variable | Default | Meaning |
|---|---|---|
| `JITBOX_REPO` | (required) | `owner/repo`. Must be private or internal. |
| `JITBOX_INSTANCES` | `1` | Instances that `start` starts. Each takes one job at a time. At most 8. |
| `JITBOX_CPUS_PER_INSTANCE` | `2` | CPUs pinned per instance: instance 1 gets 0-1, instance 2 gets 2-3, and so on. |
| `JITBOX_CPUS_<N>` | | Explicit CPU set for instance N, such as `4-5` or `0,2`. |
| `JITBOX_MEMORY` | `6g` | Memory cap per container, including the containers the job starts inside. No swap. |
| `JITBOX_PIDS` | `32768` | Process cap per container, so a runaway job cannot exhaust the Docker VM. |
| `JITBOX_RESERVED_PORTS` | | Ports to keep out of the container's ephemeral range, such as `54320-54329` for Supabase. |
| `JITBOX_SHM_SIZE` | Docker's 64m | Size of `/dev/shm`, such as `2g` for browser tests. |
| `JITBOX_LABELS` | `self-hosted linux <arch> jitbox` | Runner labels. `jitbox-<name>` is always added. |
| `JITBOX_NAME` | `LocalHostName` on macOS, else the short host name | Identifies this machine in container and runner names (lowercase, digits, dashes, up to 20 characters; a longer host name is cut and gets a short hash). Must be unique per machine and per repository on one machine. |
| `JITBOX_RUNNER_GROUP_ID` | `1` | Runner group (1 is the default group). |
| `JITBOX_EXTRA_PACKAGES` | | Extra apt packages for the image, such as `postgresql-client-16`. |
| `JITBOX_RUNNER_IMAGE` | pinned in `image/Dockerfile` | Base image override, such as `ghcr.io/actions/actions-runner:2.340.0`. |
| `JITBOX_IMAGE` | `jitbox-runner:local` | Tag of the image jitbox builds. |
| `JITBOX_STATE` | `~/.jitbox` | Logs. An absolute path, or one starting with `~/`. |

## Sizing

The defaults (2 CPUs and 6 GB per instance) are close to `ubuntu-latest` in a private repository (2 CPUs and 8 GB). With them, a Jest suite runs in a single worker, as on GitHub. Two instances fit on a 10-core Mac with Docker Desktop set to 14 GB or more. With them, two full pipelines run at the same time and the Mac keeps 6 CPUs for itself.

On a 10-core Apple silicon Mac, a full pipeline (TypeScript tests plus a local Postgres stack started inside the job) took **6 minutes with 4 CPUs, against 11 on `ubuntu-latest`**. The numbers behind the defaults, including why not 3 or 6 CPUs, are in [docs/sizing.md](docs/sizing.md).

If a test passes on GitHub but times out on jitbox, look at your Mac's load first (`uptime`). Agents, simulators, Gradle or other containers compete for the same cores. Do not raise test timeouts to hide the problem.

## Keeping the runner up to date

GitHub stops sending jobs to a runner that stays more than 63 days behind the latest `actions/runner` release, or fewer days after a critical security release. Runners registered through the JIT API come with automatic updates turned off: the configuration GitHub generates carries `DisableUpdate` (seen in `/home/runner/.runner` with runner 2.338). That suits single-use containers, which would otherwise download every update and throw it away. Each jitbox release pins the latest runner image by digest. `jitbox check-update` (also part of `jitbox doctor`) tells you when to upgrade:

```sh
brew upgrade jitbox && jitbox stop && jitbox start
```

## Matching `ubuntu-latest`

The image adds what `ubuntu-latest` provides and the official runner image lacks: `iptables` for Docker networking, `libatomic1` for arm64 Node, `zstd` (so `actions/cache` compresses the same way), `xz`, the `C.UTF-8` locale and a limit of 65536 open files. What still differs, mainly the CPU architecture and the Ubuntu version, is in [docs/parity.md](docs/parity.md).

To compare environments when a job behaves differently on GitHub and on jitbox, add the `env-report` action as the first step. It logs OS, CPUs, memory, locale, time zone, file system and tool versions, and it can fail on mismatches. The checks read the variables themselves, and both `ubuntu-latest` and jitbox leave `LC_ALL` and `TZ` unset, so set them in the job:

```yaml
jobs:
  test:
    runs-on: [self-hosted, jitbox]
    # env-report checks these variables; it does not set them.
    env:
      LANG: C.UTF-8
      LC_ALL: C.UTF-8
      TZ: UTC
    steps:
      - uses: danielcaceresinvest/jitbox/env-report@v0.1.0
        with:
          require-locale: C.UTF-8
          require-timezone: UTC
          require-case-sensitive: 'true'
```

## Routing between GitHub-hosted runners and jitbox

[examples/route](examples/route) shows one way to send each pull request to the right runner. Sensitive paths and pull requests with a label go to GitHub-hosted runners. Everything goes to jitbox when your hosted minutes run out (one repository variable). It routes for cost and confidence, not for security: keep fork pull requests off your runners with the repository settings ([docs/security.md](docs/security.md)).

## Limitations

- **One repository per installation.** Organization-level runners are not supported yet.
- **The architecture differs.** On Apple silicon, jobs run on linux/arm64, while `ubuntu-latest` is x86-64. Docker Desktop's emulation runs static x86-64 binaries, but not dynamic ones. Android native builds, for example, need x86-64 SDK tools.
- **No macOS jobs.** jitbox runs Linux containers. For macOS jobs, look at VM-based tools such as [Tart](https://tart.run).
- **A job that is running when the Mac sleeps is lost.** GitHub marks it as failed, and you re-run it. With the lid closed, the Mac sleeps unless it has external power and a display.

## Related projects

- [myoung34/docker-github-actions-runner](https://github.com/myoung34/docker-github-actions-runner) is a popular runner image. Its typical setup mounts the host's Docker socket, while jitbox runs Docker inside each container.
- [actions-runner-controller](https://github.com/actions/actions-runner-controller) is GitHub's autoscaler for Kubernetes.
- [Tart](https://tart.run) runs macOS and Linux VMs on Apple silicon.

jitbox is for one machine, without Kubernetes and without VMs to manage.

## License

[MIT](LICENSE) © 2026 Daniel Cáceres Martínez

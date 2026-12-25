# jitbox

**Clean, single-use GitHub Actions runners on your own machine.** One command, one fresh Docker container per job, nothing left behind.

[![ci](https://github.com/danielcaceresinvest/jitbox/actions/workflows/ci.yml/badge.svg)](https://github.com/danielcaceresinvest/jitbox/actions/workflows/ci.yml)
[![license: MIT-NC](https://img.shields.io/badge/license-MIT--NC-blue.svg)](LICENSE)
![macOS: supported](https://img.shields.io/badge/macOS-supported-brightgreen.svg)
![Linux: experimental](https://img.shields.io/badge/Linux-experimental-orange.svg)
![Windows (WSL 2): experimental](https://img.shields.io/badge/Windows%20%28WSL%202%29-experimental-orange.svg)

[Español](README.es.md) · [Platforms](docs/platforms.md) · [Security](docs/security.md) · [Contributing](CONTRIBUTING.md)

jitbox turns a Mac with Docker Desktop into a pool of runners for your **private** repositories. Every job gets a new container with its own Docker daemon inside. When the job ends, the container is deleted, as on a GitHub-hosted runner.

> [!WARNING]
> A self-hosted runner executes the code of your workflows on your machine, in a **privileged** container. Use jitbox only with private repositories whose code you trust. jitbox refuses public repositories. Read [docs/security.md](docs/security.md) before you start.

## Why jitbox

- **Your GitHub-hosted minutes ran out**, or your tests run faster on your laptop than on 2 shared CPUs. One full pipeline took [6 minutes instead of 11](docs/sizing.md).
- **You want a clean machine for every job.** No caches, Docker images or stray processes pass from one job to the next.
- **Your jobs use Docker.** `docker compose up`, `supabase start` and Testcontainers work as on `ubuntu-latest`.

| | GitHub-hosted | Classic self-hosted runner | jitbox |
|---|---|---|---|
| Runs on | GitHub's VM | Your machine | Your machine |
| Clean for every job | Yes | No, unless you build it | Yes |
| Docker in the job | The VM's own | Your machine's | Its own daemon, inside the container |
| Runner credential | GitHub's concern | Stays on disk | Valid for one job, deleted with the container |
| Public repositories | Yes | GitHub advises against it | Refused |

## Quick start

You need:

- macOS with [Docker Desktop](https://www.docker.com/products/docker-desktop/), running. For Linux and Windows, see [Platforms](#platforms).
- [GitHub CLI](https://cli.github.com) (`gh`), logged in as an **admin** of the repository. GitHub requires admin to register runners. A fine-grained token with *Administration: Read and write* on that one repository, exported as `GH_TOKEN`, is enough.

**1. Install**

```sh
brew install danielcaceresinvest/tap/jitbox
```

Or from source:

```sh
git clone https://github.com/danielcaceresinvest/jitbox.git
ln -s "$PWD/jitbox/bin/jitbox" /usr/local/bin/jitbox   # or anywhere on your PATH
```

**2. Point it at a private repository and check the setup**

```sh
mkdir -p ~/.config/jitbox
echo 'JITBOX_REPO=you/your-private-repo' >> ~/.config/jitbox/config
jitbox doctor
```

```console
$ jitbox doctor
jitbox 0.1.1 (config file: /Users/you/.config/jitbox/config)
  ok    macOS
  ok    Docker answers: 10 CPUs, 13 GB, aarch64
  ok    CPUs: 4 of 10 for jitbox
  ok    memory: 2 x 3g
  ok    gh has a session
  ok    you/your-private-repo is private
  ok    your gh session is admin on the repository (needed to register runners)
  ok    actions-runner 2.339.1 is the latest release.
```

**3. Start it**

```sh
jitbox start      # builds the image and starts the supervisor
jitbox status     # supervisors, containers and runners on GitHub
```

**4. Use it in a workflow**

```yaml
jobs:
  test:
    runs-on: [self-hosted, linux, jitbox]
    steps:
      - uses: actions/checkout@v7
      - run: docker compose up -d && npm test
```

To stop it, run `jitbox stop`. To try a new machine with a ready-made workflow, copy [examples/smoke/e2e.yml](examples/smoke/e2e.yml).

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

## Platforms

| Platform | Status | How to start it |
|---|---|---|
| macOS with Docker Desktop | Supported, tested with real jobs on Apple silicon | `jitbox start` |
| Linux with Docker Engine | Experimental, no real job yet | `jitbox start` |
| Windows with WSL 2 and Docker Desktop | Experimental, real jobs on one Windows 11 PC | `jitbox run` |

Jobs are always Linux jobs. [docs/platforms.md](docs/platforms.md) has the setup and the known gaps. **Do you have a Linux or Windows machine? [Help test it](CONTRIBUTING.md).**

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

Every jitbox runner carries the labels `self-hosted`, `linux`, its architecture (`arm64` on Apple silicon, `x64` on Intel), `jitbox` and `jitbox-<name>`, where `<name>` identifies the machine. Change the first four with `JITBOX_LABELS`.

Settings come from environment variables or from `~/.config/jitbox/config` (`$XDG_CONFIG_HOME/jitbox/config` if you set that), as `KEY=value` lines. The environment wins. The file is parsed, never executed. `JITBOX_CONFIG` points to another file. Run `jitbox stop` before you change `JITBOX_NAME` or `JITBOX_STATE`: `stop` finds supervisors by their name.

| Variable | Default | Meaning |
|---|---|---|
| `JITBOX_REPO` | (required) | `owner/repo`. Must be private or internal. |
| `JITBOX_INSTANCES` | `1` | Instances that `start` starts. Each takes one job at a time. At most 8. |
| `JITBOX_CPUS_PER_INSTANCE` | `2` | CPUs pinned per instance: instance 1 gets 0-1, instance 2 gets 2-3, and so on. |
| `JITBOX_MEMORY` | `6g` | Memory cap per container, including the containers the job starts inside. No swap. |
| `JITBOX_EXTRA_PACKAGES` | | Extra apt packages for the image, such as `postgresql-client-16`. |

<details>
<summary>All other settings</summary>

| Variable | Default | Meaning |
|---|---|---|
| `JITBOX_CPUS_<N>` | | Explicit CPU set for instance N, such as `4-5` or `0,2`. |
| `JITBOX_PIDS` | `32768` | Process cap per container, so a runaway job cannot exhaust the Docker VM. |
| `JITBOX_RESERVED_PORTS` | | Ports to keep out of the container's ephemeral range, such as `54320-54329` for Supabase. |
| `JITBOX_SHM_SIZE` | Docker's 64m | Size of `/dev/shm`, such as `2g` for browser tests. |
| `JITBOX_LABELS` | `self-hosted linux <arch> jitbox` | Runner labels. `jitbox-<name>` is always added. |
| `JITBOX_NAME` | `LocalHostName` on macOS, else the short host name | Identifies this machine in container and runner names (lowercase, digits, dashes, up to 20 characters; a longer host name is cut and gets a short hash). Must be unique per machine and per repository on one machine. |
| `JITBOX_RUNNER_GROUP_ID` | `1` | Runner group (1 is the default group). |
| `JITBOX_RUNNER_IMAGE` | pinned in `image/Dockerfile` | Base image override, such as `ghcr.io/actions/actions-runner:2.340.0`. |
| `JITBOX_IMAGE` | `jitbox-runner:local` | Tag of the image jitbox builds. |
| `JITBOX_STATE` | `~/.jitbox` | Logs. An absolute path, or one starting with `~/`. |

</details>

## Sizing

The defaults (2 CPUs and 6 GB per instance) are close to `ubuntu-latest` in a private repository (2 CPUs and 8 GB). With them, a Jest suite runs in a single worker, as on GitHub. Two instances fit on a 10-core Mac with Docker Desktop set to 14 GB or more. With them, two full pipelines run at the same time and the Mac keeps 6 CPUs for itself.

On a 10-core Apple silicon Mac, a full pipeline (TypeScript tests plus a local Postgres stack started inside the job) took **6 minutes with 4 CPUs, against 11 on `ubuntu-latest`**. The numbers behind the defaults, including why not 3 or 6 CPUs, are in [docs/sizing.md](docs/sizing.md).

If a test passes on GitHub but times out on jitbox, look at your Mac's load first (`uptime`). Agents, simulators, Gradle or other containers compete for the same cores. Do not raise test timeouts to hide the problem.

## Keeping the runner up to date

GitHub stops sending jobs to a runner that stays more than 63 days behind the latest `actions/runner` release, or fewer days after a critical security release. Runners registered through the JIT API come with automatic updates turned off: the configuration GitHub generates carries `DisableUpdate` (seen in `/home/runner/.runner` with runner 2.338). That suits single-use containers, which would otherwise download every update and throw it away. Each jitbox release pins the latest runner image by digest. `jitbox check-update` (also part of `jitbox doctor`) tells you when to upgrade:

```sh
brew upgrade jitbox     # from source: git -C path/to/jitbox pull
jitbox stop && jitbox start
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
      - uses: danielcaceresinvest/jitbox/env-report@v0.1.1
        with:
          require-locale: C.UTF-8
          require-timezone: UTC
          require-case-sensitive: 'true'
```

## Routing between GitHub-hosted runners and jitbox

[examples/route](examples/route) shows one way to send each pull request to the right runner. Sensitive paths and pull requests with a label go to GitHub-hosted runners. Everything goes to jitbox when your hosted minutes run out (one repository variable). It routes for cost and confidence, not for security: keep fork pull requests off your runners with the repository settings ([docs/security.md](docs/security.md)).

## Troubleshooting

Start with `jitbox doctor`. It checks Docker, `gh`, the repository and the sizing.

| Symptom | What to look at |
|---|---|
| The job stays queued | `jitbox status` must show a runner on GitHub that is `online` and not `busy`. It must carry **every** label in `runs-on`, and serve that repository. |
| `GitHub did not return a JIT configuration` | Your `gh` session is not admin on the repository. |
| `start` refuses the repository | It is public. jitbox serves only private and internal ones. |
| The job failed after the machine slept | The job is lost. Re-run it from GitHub. |
| A test times out only on jitbox | Your machine is probably busy. See [Sizing](#sizing). |

## Limitations

- **One repository per installation.** Organization-level runners are not supported yet.
- **The architecture differs.** On Apple silicon, jobs run on linux/arm64, while `ubuntu-latest` is x86-64. Docker Desktop's emulation runs static x86-64 binaries, but not dynamic ones. Android native builds, for example, need x86-64 SDK tools.
- **No macOS jobs.** jitbox runs Linux containers. For macOS jobs, look at VM-based tools such as [Tart](https://tart.run).
- **A job that is running when the Mac sleeps is lost.** GitHub marks it as failed, and you re-run it. With the lid closed, the Mac sleeps unless it has external power and a display.

## Contributing

Bug reports, platform tests and pull requests are welcome. [CONTRIBUTING.md](CONTRIBUTING.md) explains how to test a machine and how to run the tests, and the [open issues](https://github.com/danielcaceresinvest/jitbox/issues) say what is needed. Report security problems [privately](SECURITY.md).

## Related projects

- [myoung34/docker-github-actions-runner](https://github.com/myoung34/docker-github-actions-runner) is a popular runner image. Its typical setup mounts the host's Docker socket, while jitbox runs Docker inside each container.
- [actions-runner-controller](https://github.com/actions/actions-runner-controller) is GitHub's autoscaler for Kubernetes.
- [Tart](https://tart.run) runs macOS and Linux VMs on Apple silicon.

jitbox is for one machine, without Kubernetes and without VMs to manage.

## License

[MIT-NC](LICENSE) © 2026 Daniel Cáceres Martínez

Free for non-commercial use: personal projects, study, teaching, research and testing. Commercial use, including the CI of a company or of a paying client, needs written permission. To ask for it, open an issue.

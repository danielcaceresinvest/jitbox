# Security

A self-hosted runner runs your workflows' code on your machine. With jitbox that code runs in a **privileged** container, because Docker has to run inside it. Read this page before you start a runner.

## What a job can reach

These are the results of tests from inside a jitbox container on Docker Desktop for Mac, with the same image and options as jitbox, unregistered and without the host's Docker socket:

- **The Docker Desktop VM.** The container has `CAP_SYS_ADMIN`, `SYS_MODULE` and `SYS_RAWIO`. It sees the VM's disk, which holds the volumes of **every** container on your Mac. It can write kernel parameters such as `core_pattern`, a known path to root on the VM. `sudo` is no barrier: the `runner` user has it without a password, as on GitHub, and through the `docker` group it can start another privileged container.
- **Folders that Docker Desktop shares from macOS.** As root on the VM, a job can reach the folders listed in Docker Desktop → Settings → Resources → File sharing. By default that list includes `/Users`, which is your home folder.
- **Your network.** Through `host.docker.internal`, a job reaches every port your Mac publishes (local databases, dev servers), and it reaches your LAN, router included.

What a job cannot reach: the macOS Keychain, where `gh` keeps its token, and processes outside the Docker VM.

### On Linux and Windows

Both are experimental ([platforms.md](platforms.md)), and nobody has repeated the tests above on them.

- **Linux with Docker Engine has no VM in between.** The privileged container shares the kernel of your machine. Treat a job as root on that machine: it can reach every file and every other container. Use a machine or a VM that holds nothing else of value.
- **On Windows with WSL 2, the Docker Desktop VM mounts your Windows drive** (`/mnt/host/c`), with the permissions of your Windows user. [Published research](https://www.trendaisecurity.com/es-es/resources-insights/research/cracking-the-isolation-novel-docker-desktop-vm-escape-techniques-under-wsl2) (March 2026) goes from that VM to running code on Windows. Treat a job as a program that you run with your own Windows user.

### Compared with running it yourself

The same code already runs on your Mac, with more access, every time you run `npm install` or the tests locally. The difference is that a runner runs it **on its own, on every push**, including code you have not read yet.

## Rules

1. **Private repositories only.** A public repository lets anyone open a pull request from a fork, and its workflows could then run on your Mac. jitbox serves only repositories that GitHub reports as `private` or `internal`, and treats any other answer as a refusal. It checks at `start`, before registering each runner, and every 5 minutes while a runner waits. If the repository is no longer private, the supervisor removes the waiting runner and stops.
2. **Keep forks out with the repository settings.** Disable forking, or keep *Run workflows from fork pull requests* off (Settings → Actions → General). This is the only control that works. A routing script such as [examples/route](../examples/route) cannot protect you: on `pull_request`, GitHub runs the workflow as the pull request wrote it, and a fork can simply ask for `runs-on: [self-hosted, jitbox]`.
3. **Decide who can push.** Anyone who can push a branch can run code on your Mac. That includes bots: a Dependabot pull request runs the install scripts of the new dependency version.
4. **Trim Docker Desktop's file sharing.** Remove `/Users` from Settings → Resources → File sharing if your local containers do not need it, or share only the project folders they need.
5. **Consider a separate macOS user or machine** if the Mac holds things a compromised dependency must never see.

## Credentials

- **Registering runners requires admin on the repository.** jitbox uses whatever `gh` is logged in as, or `GH_TOKEN`. The narrowest option is a fine-grained personal access token limited to that one repository, with *Administration: Read and write*. jitbox never stores the token.
- **The JIT configuration is a one-job credential.** The supervisor keeps it in a variable and pipes it to the container's standard input. It never appears in logs, on disk or in the process list. Inside the container, the job's steps can read it, as they can read the credentials the runner writes to `/home/runner`. The same holds for any self-hosted runner. The credential is valid for one job, and the container and its volume are deleted afterwards.
- **jitbox's own state** (`~/.jitbox`, mode 700) holds PID files and logs, never credentials.

## Reporting a vulnerability

See [SECURITY.md](../SECURITY.md).

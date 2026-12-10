# Parity with `ubuntu-latest`

A job should behave the same on jitbox and on `ubuntu-latest`. This table compares them as of November 2026 (`ubuntu-latest` image `ubuntu26/20261111`). The `env-report` action writes the same rows to every job's log, so two logs can be compared line by line.

| What | `ubuntu-latest` | jitbox | Status |
|---|---|---|---|
| Machine | Azure VM, x86-64, Ubuntu 26.04 | Docker Desktop container, arm64 on Apple silicon, Ubuntu 24.04 (official `actions-runner` image) | **Differs**: architecture and Ubuntu version |
| Runner | Latest `actions/runner` | Latest at each jitbox release, pinned by digest | Same, if you keep jitbox up to date |
| Docker | Docker Engine on the VM | `dockerd` inside the container | Same for jobs: ports land on `127.0.0.1` |
| bash, curl, jq, OpenSSL, coreutils | Ubuntu 26.04 versions | Ubuntu 24.04 versions | **Differs** slightly |
| zstd, xz | Yes | Yes (added) | Same: `actions/cache` compresses alike |
| Java, Android SDK, compilers | JDKs, SDK, NDK, gcc, clang | None | **Differs**: install what you need in the job, or use `JITBOX_EXTRA_PACKAGES` |
| `CI`, `GITHUB_ACTIONS` | `true` | `true` | Same |
| Locale | `C.UTF-8` | `C.UTF-8` (added) | Same. Set `LANG` and `LC_ALL` in the workflow to be sure |
| Time zone | UTC | UTC | Same |
| User, `HOME` | `runner`, uid 1001, `/home/runner` | `runner`, uid 1001, `/home/runner` | Same |
| Resources | 2 CPUs, 8 GB in private repositories | 2 pinned CPUs, 6 GB by default | Close: Jest uses 1 worker on both |
| File system | ext4, case-sensitive | overlay on ext4, case-sensitive | Same. macOS (APFS) is not case-sensitive, and both CIs catch that |
| Open files | 65536 | 65536 for `runner` (added) | Same |
| `/dev/shm` | Several GB | 64 MB, Docker's default | **Differs**: raise it with `JITBOX_SHM_SIZE` if your browser tests need more |
| Checkout and caches | Fresh VM; GitHub's cache service | Fresh container; the same cache service. Keys include the architecture | Same: nothing crosses jobs outside the cache |
| Network | Direct internet; `localhost` is also `::1` | Docker Desktop NAT; `localhost` is also `::1` | Same for jobs. The container also reaches your Mac's ports ([security.md](security.md)) |
| x86-64 binaries | Native | Docker Desktop's emulation runs static binaries; dynamic ones fail because the x86-64 loader is missing | **Differs** |

## What cannot match, and why

- **The architecture.** On Apple silicon, the container is arm64. Node, Deno and most CLIs ship arm64 builds, and `actions/setup-*` downloads them. Tools that only ship dynamic x86-64 Linux binaries do not start. Today that includes the Android SDK's build tools and the NDK, so Android native builds do not run on jitbox. Static x86-64 binaries, such as Hermes's compiler, run under emulation. GitHub's `ubuntu-24.04-arm` runners are the closest hosted match.
- **The Ubuntu version.** jitbox builds on the official `actions-runner` image, which GitHub maintains. Matching Ubuntu 26.04 would mean building the runner image by hand. Jobs rarely depend on the system's own tools, since Node, Deno and the rest bring their own versions.

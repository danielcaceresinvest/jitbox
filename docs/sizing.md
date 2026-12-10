# Sizing

These measurements are behind the defaults: 2 pinned CPUs and 6 GB per instance, and 2 instances on a 10-core Mac. They come from one machine and one project (November 2026). Treat them as a method, and measure your own suite.

**Setup.** A 10-core Apple silicon Mac (4 performance cores and 6 efficiency cores), Docker Desktop with 10 CPUs and 14.6 GB. The project is a private TypeScript app with about 5,300 Jest tests (5-second timeout each), a local Postgres stack started inside the job with about 1,800 database tests, and a bundler step. Loads are the Mac's 1-minute load average.

## jitbox compared with `ubuntu-latest`

The same commits, which GitHub had already judged (one green, one red), gave the same result test by test on both. The full pipeline on the green commit:

| Step | `ubuntu-latest` (2 CPUs, 8 GB) | jitbox (4 CPUs, 8 GB) |
|---|---|---|
| Jest | 303 s | 129 s |
| Start the local stack (images pulled every time) | 107 s | 50 s |
| Database tests | 85 s | 40 s |
| Whole pipeline | 11 min | 6 min |

## How many CPUs per instance

Jest with coverage, one instance with 8 GB. "Slowest" is the slowest single test, against its 5-second limit.

| CPUs (Jest workers) | Jest | Slowest test | Tests over 4 s | Timeouts | Peak memory |
|---|---|---|---|---|---|
| 2 (1) | 146-167 s | 1.9-2.2 s | 0 | 0 | 2.2 GB |
| 3 (2) | 101-130 s | 2.3-3.2 s | 0 | 0 | 4.5-4.7 GB |
| 4 (3) | 83-113 s | 2.8-4.9 s | 0-2 | 0 | 5.3-5.9 GB |
| 6 (5) | 104-127 s | 10.9-23.8 s | 6-10 | 2-11 | 8 GB (the cap) |

- **6 CPUs failed on memory, not on load.** Five workers hit the 8 GB cap, and tests timed out even on a quiet Mac.
- **4 CPUs came close to the limit.** In 2 of 5 runs a test reached 4.3 s and 4.9 s. With the Mac at load 11, one test went over 5 s.
- **Jest starts one worker fewer than the CPUs it sees.** With 2 CPUs it runs in a single process, as on `ubuntu-latest` in a private repository.

## One or two instances

Measured late at night (Mac load 2-6), on containers with jitbox's options:

| Run | Containers | Jest | Slowest test | Peak memory per container | Free memory in the Docker VM |
|---|---|---|---|---|---|
| Jest alone | 1 × 3 CPUs | 95 s | 2.2 s | 5.1 GB | 6.6 GB |
| Two Jest runs at once | 2 × 3 CPUs | 188-192 s | 4.4 s (3 tests over 4 s) | 4.0-4.1 GB | 2.9 GB |
| Jest alone | 1 × 2 CPUs | 133 s | 1.6 s | 2.9 GB | 8.0 GB |
| Two Jest runs at once | 2 × 2 CPUs | 174-180 s | 1.8 s | 2.8 GB | 5.7 GB |
| Two full pipelines at once, Mac at load 15-23 | 2 × 2 CPUs, 6 GB | 255-257 s | 1 test over 5 s in each | 2.6-2.9 GB | 5.5 GB |

- **Two instances of 3 CPUs: no.** They fit in memory, but the two Jest runs slow each other down. Each one takes twice as long, and a test reached 4.4 s of its 5. Six busy CPUs probably no longer fit on the 4 performance cores.
- **Two instances of 2 CPUs: yes.** Each test has a core to itself. The slowest stayed at 1.8 s, and the Mac kept 6 of its 10 CPUs.
- **6 GB per container** is twice what Jest used with 2 CPUs, and above the local stack (2.4 GB) and the bundler (2.8 GB). Remember that the cap also covers the containers the job starts inside.
- **On a busy Mac, timeouts come back.** With other heavy work running (load 15-23), each pipeline had one test over 5 s. CPU, not memory, is the limit.
- **An idle runner costs almost nothing:** 90-145 MB and under 1% of a CPU.

## Pinned CPUs, not quotas

jitbox uses `--cpuset-cpus`, not `--cpus`. With a quota, a container's threads can land on any core, and two instances compete in bursts. Pinned CPUs give each instance its own cores and make timings repeatable. Before you give an instance more CPUs, measure again: the table above shows that more CPUs can be slower.

## When a test times out only on jitbox

1. **Look at the load** with `uptime` and `top -o cpu`. A jitbox job alone adds about 3 to the load. Above about 8 without it, or with Gradle, Xcode or a simulator running, the Mac is busy.
2. **If the load was high,** re-run the job once, on a quieter Mac.
3. **If it fails again on a quiet Mac,** the test is slow on this machine. Send that change to GitHub-hosted runners (see [examples/route](../examples/route)) and look into the test. Do not raise its timeout.

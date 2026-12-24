# Contributing

Thanks for helping. Testing jitbox on a machine we do not have is as useful as code.

## Test a platform

Linux and Windows (WSL 2) are experimental and need people with those machines.

1. Read [docs/security.md](docs/security.md). A job runs in a privileged container on your machine.
2. Set your machine up with [docs/platforms.md](docs/platforms.md).
3. Create a **private** repository of your own for the test. jitbox refuses public ones, and you need to be its admin.
4. Copy [examples/smoke/e2e.yml](examples/smoke/e2e.yml) to `.github/workflows/e2e.yml` in that repository.
5. Point jitbox at it (`JITBOX_REPO=you/your-test-repo`), run `jitbox doctor` and then `jitbox run`.
6. Start the `e2e` workflow from the Actions tab, or push a commit.
7. Report the result in the issue for your platform: the output of `jitbox doctor`, whether the workflow passed, and the relevant part of the log if it did not.

Logs hold the name of your machine and of your repository. Remove them before you post if you prefer. Never post a token.

## Change the code

You need `bats` (1.5 or newer), `shellcheck` and `shfmt`.

```sh
bats test/              # the script with a fake docker and gh; touches nothing real
test/engine-smoke.sh    # the real Docker with a fake gh; needs 2 CPUs and 2 GB
shellcheck -x bin/jitbox
shfmt -i 2 -ci -sr -d bin
```

- Work on a branch or a fork and open a pull request against `main`. CI must pass.
- `bin/jitbox` must run on bash 3.2, the one in macOS: no associative arrays, no `mapfile`, no `${var,,}`.
- In the tests, end every `[[ ... ]]` with `|| false`. On bash 3.2 a failing `[[ ]]` does not stop a test.
- Add a test for every change of behavior, and a line in [CHANGELOG.md](CHANGELOG.md).
- If you change `README.md`, change `README.es.md` too, or say in the pull request that the translation is missing.

## License of your contribution

jitbox is under [MIT-NC](LICENSE), a non-commercial license. You keep the copyright of what you write. By opening a pull request, you confirm that you wrote the contribution or have the right to submit it, and you agree that:

- Everyone gets your contribution under the license of jitbox.
- Daniel Cáceres Martínez, the copyright holder of jitbox, also gets a perpetual, worldwide, non-exclusive, irrevocable and royalty-free license to use, modify, distribute and sublicense your contribution for any purpose, commercial purposes included, and to publish it under other license terms.

If you do not agree, open an issue instead of a pull request.

## Security

Report security problems privately, as [SECURITY.md](SECURITY.md) says.

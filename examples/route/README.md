# Routing between GitHub-hosted runners and jitbox

This example sends each pull request or push to GitHub-hosted runners or to jitbox. A small `route` job decides, and the real job reads its output in `runs-on`. It routes for cost and confidence. It is not a security boundary.

## Files

- [`route.sh`](route.sh): copy it to `.github/jitbox-route.sh`.
- [`ci.yml`](ci.yml): copy it to `.github/workflows/ci.yml` and replace the test step with yours.
- [`jitbox-hosted-paths`](jitbox-hosted-paths): optional. Copy it to `.github/jitbox-hosted-paths` and list the paths that must always run on GitHub-hosted runners.

## Rules, in order

1. **A pull request from a fork goes to GitHub-hosted runners.** This rule saves you from surprises, but it does not protect you. On `pull_request`, GitHub runs the workflow file and `route.sh` as the pull request has them, so a fork can edit them and ask for `[self-hosted, jitbox]` directly. Only the repository settings keep fork code off your machine: no forks, or *Run workflows from fork pull requests* turned off ([docs/security.md](../../docs/security.md)).
2. **If `JITBOX_HOSTED_AVAILABLE` is `false`** (a repository variable), everything else goes to jitbox. Set it when your hosted minutes run out, and clear it when they come back.
3. **A push with no usable range** (new branch, force push) goes to GitHub-hosted runners.
4. **A change to a path in `.github/jitbox-hosted-paths`** goes to GitHub-hosted runners: workflows, lockfiles, migrations, authentication code, whatever must be judged on the reference platform. In a pattern, `*` also matches `/`.
5. **A pull request with the `ci-hosted` label** goes to GitHub-hosted runners. Adding the label re-runs the workflow.
6. **Everything else** goes to `JITBOX_DEFAULT_RUNNER`: `self-hosted` (the default) or `hosted`.

Checkout needs `fetch-depth: 0` in the `route` job, so that both ends of the range are in the clone.

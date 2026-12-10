#!/usr/bin/env bash
# Entrypoint of the jitbox runner container. Runs as root: starts dockerd
# inside the container, then runs the GitHub Actions runner as the runner user
# for a single job.
#
# - No arguments: reads the JIT configuration from the first line of standard
#   input (jitbox pipes it in; it is never written to disk), and the runner
#   takes one job and exits.
# - With arguments: starts dockerd and runs that command instead of the
#   runner. Useful to test the image; registers nothing.
set -euo pipefail

# With cgroup v2, dockerd needs the controllers delegated to its children:
# move the processes of the root group to a group of their own and enable
# every controller in the subtree. The official docker:dind entrypoint does
# the same.
if [[ -f /sys/fs/cgroup/cgroup.controllers ]]; then
  mkdir -p /sys/fs/cgroup/init
  xargs -rn1 < /sys/fs/cgroup/cgroup.procs > /sys/fs/cgroup/init/cgroup.procs || :
  sed -e 's/ / +/g' -e 's/^/+/' < /sys/fs/cgroup/cgroup.controllers \
    > /sys/fs/cgroup/cgroup.subtree_control
fi

# Read the JIT configuration first, so the pipe does not stay open.
jit=''
if [[ $# -eq 0 ]]; then
  IFS= read -r jit || :
  if [[ ! "$jit" =~ ^[A-Za-z0-9+/=]+$ ]]; then
    echo 'jitbox: no JIT configuration on standard input' >&2
    exit 64
  fi
fi

dockerd --host=unix:///var/run/docker.sock > /var/log/dockerd.log 2>&1 &
for _ in $(seq 60); do
  docker info > /dev/null 2>&1 && break
  sleep 1
done
if ! docker info > /dev/null 2>&1; then
  echo 'jitbox: dockerd did not start within 60 s; last lines of its log:' >&2
  tail -n 20 /var/log/dockerd.log >&2
  exit 70
fi
echo "jitbox: dockerd $(docker version --format '{{.Server.Version}}') ready inside the container"

if [[ $# -gt 0 ]]; then
  exec "$@"
fi

# The runner reads its configuration from this variable (ACTIONS_RUNNER_INPUT_
# plus the option name), so it does not show in the process list as
# --jitconfig would. Inside the container the runner user, and so every job
# step, can still read it, like the credentials the runner writes to
# /home/runner: that holds for any self-hosted runner. It is good for one job,
# and the container is removed afterwards.
export ACTIONS_RUNNER_INPUT_JITCONFIG="$jit"
unset jit
export HOME=/home/runner USER=runner LOGNAME=runner
cd /home/runner
exec runuser -p -u runner -- ./run.sh

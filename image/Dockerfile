# The jitbox runner image: the official GitHub Actions runner image, plus what
# Docker-in-Docker needs and what ubuntu-latest takes for granted.
#
# Each container takes one job with a just-in-time configuration and is then
# removed. dockerd runs inside the container, as on the ubuntu-latest VM: ports
# that a job publishes land on the runner's own 127.0.0.1, and the job never
# sees the host's Docker socket or its containers.

# Pinned by version and by the digest of its multi-architecture index.
# `jitbox check-update` says when a newer release exists; JITBOX_RUNNER_IMAGE
# overrides this default at build time.
ARG RUNNER_IMAGE=ghcr.io/actions/actions-runner:2.339.1@sha256:c42d2486c3e48af611257202bf1616cceaa916d5b56d5a1c84a5a138d206e84f
FROM ${RUNNER_IMAGE}

# Space-separated apt packages your workflows need (JITBOX_EXTRA_PACKAGES),
# for example postgresql-client-16.
ARG EXTRA_PACKAGES=""

USER root

# - iptables: dockerd ships in the image but needs it to give containers a
#   network.
# - libatomic1: the arm64 Node that actions/setup-node installs links to it;
#   without it, Node exits with 127. ubuntu-latest ships it.
# - zstd and xz-utils: ubuntu-latest ships both. With zstd, actions/cache
#   compresses as on GitHub (without it, it falls back to gzip and the cache
#   key differs); xz opens the .tar.xz files some actions download.
# Package versions are not pinned: the base image is pinned by digest, and
# Ubuntu drops superseded versions from its archive, which would break builds.
# hadolint ignore=DL3008
RUN apt-get update \
  && apt-get install -y --no-install-recommends \
    iptables \
    libatomic1 \
    xz-utils \
    zstd \
    ${EXTRA_PACKAGES} \
  && rm -rf /var/lib/apt/lists/*

# ubuntu-latest's locale. The base image sets no LANG, which means POSIX.
ENV LANG=C.UTF-8

# Open files: the runner raises the soft limit up to the hard one, and job
# steps inherit it. In a container the hard limit is 1048576; on ubuntu-latest
# it is 65536.
RUN printf 'runner soft nofile 65536\nrunner hard nofile 65536\n' > /etc/security/limits.d/jitbox.conf

# Tools that workflows written for ubuntu-latest take for granted. They come
# with the base image; checking here makes a new base image that drops one
# fail at build time instead of in the middle of a job.
RUN for tool in jq openssl sha256sum curl git unzip zstd xz; do \
    command -v "$tool" > /dev/null || { echo "missing $tool in the image" >&2; exit 1; }; \
  done

COPY entrypoint.sh /usr/local/bin/jitbox-entrypoint

# Starts as root to launch dockerd; the runner then drops to the runner user,
# which is in the docker group and has passwordless sudo, as on GitHub.
ENTRYPOINT ["/usr/local/bin/jitbox-entrypoint"]

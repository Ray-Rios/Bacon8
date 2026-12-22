#!/bin/bash
# Frees what old builds left inside Docker and hands the space back for the next one. Every deploy script runs it before its
# build and after its rollout; safe to run by hand at any time.
#
# Docker Desktop keeps everything in one file on C: (docker_data.vhdx). A build writes gigabytes; removing an old image frees
# them inside the file, but the file doesn't hear of it, so the next build made it grow again: 33 GB in one evening of deploys.
# `fstrim` is what tells it. The file still never gets smaller by itself: tools\win\compact_docker_disk.ps1 does that.
#
# Images that are running or have a name stay, and so do the volumes (the live databases and uploads): never `--volumes` here.
set -u
export MSYS_NO_PATHCONV=1   # (Git Bash would turn /var/lib into a Windows path)

docker image prune -f | tail -n 1
docker builder prune -f --max-used-space 4gb | tail -n 1
docker run --rm --privileged --pid=host alpine:3.22 nsenter -t 1 -m -- fstrim -v /var/lib \
  || echo "The trim didn't run: the next build will make Docker's disk file grow."

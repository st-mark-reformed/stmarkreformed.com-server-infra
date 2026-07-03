#!/usr/bin/env bash
#
# Convenience: show the task/placement state of every node's services.

# shellcheck disable=SC2046  # intentional word-split: pass each node id separately
docker node ps $(docker node ls -q)

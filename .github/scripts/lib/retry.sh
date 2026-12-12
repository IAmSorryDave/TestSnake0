#!/usr/bin/env bash
# Sourced by GitHub Actions scripts. Do not execute directly.

retry_command() {
  local attempts=$1 delay=$2
  shift 2
  local attempt

  for ((attempt = 1; attempt <= attempts; attempt++)); do
    if "$@"; then
      return 0
    fi
    if ((attempt < attempts)); then
      sleep "$delay"
    fi
  done
  return 1
}

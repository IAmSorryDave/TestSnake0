#!/usr/bin/env bash
# Sourced by GitHub Actions scripts. Do not execute directly.

gha_notice() {
  printf '::notice::%s\n' "$*"
}

gha_error() {
  printf '::error::%s\n' "$*" >&2
}

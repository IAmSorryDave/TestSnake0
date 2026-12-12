#!/usr/bin/env bash
# Sourced by GitHub Actions scripts. Do not execute directly.

require_positive_integer() {
  local name=$1 value=${2:-}
  if [[ ! "$value" =~ ^[1-9][0-9]*$ ]]; then
    gha_error "Invalid ${name}: ${value:-<unset>}"
    return 1
  fi
}

require_env() {
  local name=$1
  if [[ -z "${!name:-}" ]]; then
    gha_error "${name} is required"
    return 1
  fi
}

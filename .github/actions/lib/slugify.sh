#!/usr/bin/env bash
# Sourced by create-branch.sh and generate-specs.sh. Do not execute directly.

MAX_SLUG_LENGTH="${MAX_SLUG_LENGTH:-50}"

slugify() {
  local title=${1:-} slug
  slug=$(printf '%s' "$title" \
    | LC_ALL=C.UTF-8 iconv -c -f UTF-8 -t ASCII//TRANSLIT \
    | tr '[:upper:]' '[:lower:]' \
    | sed -E 's/[^a-z0-9]+/-/g; s/^-+//; s/-+$//')
  slug=${slug:0:MAX_SLUG_LENGTH}
  slug=${slug%-}
  printf '%s' "$slug"
}

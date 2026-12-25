#!/usr/bin/env bash
# Checks the app's version: that it is one Home Assistant can order, that the
# changelog has an entry for it, and, given the commit a change is made to, that
# a change to what ships has a new version.
#
# Usage: check-version.sh [base]
set -euo pipefail

cd "$(dirname "$0")/.."

fail() {
  echo "$*" >&2
  exit 1
}

version_in() {
  sed -n 's/^version: "\(.*\)"$/\1/p'
}

version=$(version_in <quiddity/config.yaml)
quiddity=$(sed -n 's/^ARG QUIDDITY_VERSION=//p' quiddity/Dockerfile)
[[ -n "${quiddity}" && -n "${version}" ]] ||
  fail "no Quiddity version in the Dockerfile, or no version in config.yaml"

# Year, month and day, and a count. Home Assistant can't order every suffix or
# revision, and an app on a version it can't order is never offered an update.
# It does order the leading zero of January to September.
[[ "${version}" =~ ^20[0-9]{2}\.(0[1-9]|1[0-2])(0[1-9]|[12][0-9]|3[01])\.(0|[1-9][0-9]*)$ ]] ||
  fail "version ${version} in config.yaml isn't YYYY.MMDD.N"

# The newest entry, which is what Home Assistant shows before an update.
heading=$(grep -m1 '^## ' quiddity/CHANGELOG.md || true)
[[ "${heading}" == "## ${version}" ]] ||
  fail "the first entry in CHANGELOG.md isn't for ${version}"
entry=$(awk '/^## /{n++; next} n==1' quiddity/CHANGELOG.md)
# The version ends at a space, a bracket or the end of a sentence, so that
# 0.2.0 doesn't match 0.2.0-alpha.1.
grep -qE "Quiddity ${quiddity//./\\.}([],;:) ]|\.?$|\. )" <<<"${entry}" ||
  fail "the entry for ${version} in CHANGELOG.md doesn't name Quiddity ${quiddity}"

if [[ $# -gt 0 ]]; then
  base="$1"
  old=$(git show "${base}:quiddity/config.yaml" | version_in)

  # A change of base image alone reaches users with the next release.
  dockerfile() {
    grep -v '^ARG BUILD_FROM='
  }
  if ! git diff --quiet "${base}" -- quiddity/config.yaml quiddity/rootfs quiddity/packslip-verify.mjs ||
    [[ "$(git show "${base}:quiddity/Dockerfile" | dockerfile)" != "$(dockerfile <quiddity/Dockerfile)" ]]; then
    newest=$(printf '%s\n%s\n' "${old}" "${version}" | sort -V | tail -n1)
    [[ "${version}" != "${old}" && "${newest}" == "${version}" ]] ||
      fail "the app has changed, so its version must be newer than ${old}: see CHANGELOG.md"
  fi
fi

echo "ok: ${version}, with Quiddity ${quiddity}"

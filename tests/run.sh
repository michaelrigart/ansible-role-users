#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

if [ $# -ne 1 ]; then
  echo 'usage: tests/run.sh <image>' >&2
  exit 1
fi

log=$(mktemp "${TMPDIR:-/tmp}/run.XXXXXX")
trap 'rm -f "$log"' EXIT

ANSIBLE_DEPRECATION_WARNINGS=true ansible-lint --strict --offline --config-file /dev/null 2>&1 | tee "$log"
if grep -Ei 'deprecat(ion ?warning|ed\])' "$log"; then
  echo 'FAILED: a deprecation warning' >&2
  exit 1
fi

docker run --rm -v "$PWD:/role:ro" "$1" /role/tests/cases.sh

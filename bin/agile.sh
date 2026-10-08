#!/usr/bin/env bash

# JIT launcher

set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
exec julia \
  --project="${AGILE_PROJECT:-$here/..}" \
  "$here/agile.jl" "$@"

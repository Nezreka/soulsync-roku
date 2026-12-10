#!/usr/bin/env bash
# SoulSync Roku desktop BrightScript test harness.
#
# Usage:
#   ./run.sh <file.brs> [more.brs ...]     run files (shims auto-included)
#   ./run.sh --no-shims <file.brs> ...     run without the Roku shims
#   BRS_ROOT=/path/to/channel ./run.sh ... resolve pkg:/ against another root
#
# The last file(s) must define main(); brs executes all files in one scope
# and calls main(). Print output goes to stdout; parse/runtime errors go to
# stderr and produce a non-zero exit code.
#
# Why -r matters: brs's default root is the current directory, and it scans
# the root for SceneGraph XML. Pointing it at this harness dir (which holds
# node_modules) crashes it with "Cannot read properties of undefined
# (reading 'toLowerCase')". The harness therefore always passes an explicit
# clean root (.pkgroot by default).
set -euo pipefail
cd "$(dirname "$0")"

SHIMS=(shims/ByteArray.brs shims/Sha256.brs shims/Sha512.brs shims/EvpDigest.brs shims/Hmac.brs)
if [[ "${1:-}" == "--no-shims" ]]; then
    SHIMS=()
    shift
fi
if [[ $# -lt 1 ]]; then
    echo "usage: $0 [--no-shims] <file.brs> [more.brs ...]" >&2
    exit 2
fi

ROOT="${BRS_ROOT:-$PWD/.pkgroot}"
exec ./node_modules/.bin/brs -r "$ROOT" "${SHIMS[@]}" "$@"

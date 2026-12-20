#!/usr/bin/env bash
# deploy_manifest.sh COMMIT — run in a freshly extracted harness deployment (git archive of COMMIT),
# before any deployment data (config/hosts.env, extra locks) is added. Writes DEPLOYED_COMMIT and
# DEPLOYED_MANIFEST.sha256 (every file, sorted). formal_task.py compares the harness with it at AUDIT, COUPLE and CLOSE:
# CLOSE refuses a deployment without this manifest, with a file that differs from it, or with a file it does not list in
# config/, fuzz/, prover/ or scripts/ (config/hosts.env alone may be added there). Other added files (a new lock) are
# listed in the closure.
set -euo pipefail
cd "$(dirname "$0")/.."
[ -n "${1:-}" ] || { echo "usage: $0 COMMIT" >&2; exit 2; }
echo "$1" > DEPLOYED_COMMIT
find . -type f ! -name DEPLOYED_COMMIT ! -name DEPLOYED_MANIFEST.sha256 -printf '%P\0' | LC_ALL=C sort -z \
  | xargs -0 sha256sum > DEPLOYED_MANIFEST.sha256
echo "deployment $1: $(wc -l < DEPLOYED_MANIFEST.sha256) files in DEPLOYED_MANIFEST.sha256"

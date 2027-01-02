#!/bin/bash
# The same captures and checks as `node shoot.js`, its four independent parts side by side.
# Captures go to the folder given as first argument, else a new folder under the system temp directory.
OUT="${1:-}"
if [ -z "$OUT" ]; then
  OUT="$(mktemp -d "${TMPDIR:-/tmp}/comux-site-shoot.XXXXXX")"
fi
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"
cd "$(dirname "$0")" || exit 1
rc=0; pids=()
for p in 1440 1024 390 extra; do PART=$p node shoot.js "$OUT" >"$OUT/shoot-$p.txt" 2>&1 & pids+=($!); done
for i in "${pids[@]}"; do wait "$i" || rc=1; done
cat "$OUT/shoot-"{1440,1024,390,extra}.txt
echo "captures in $OUT"
exit $rc

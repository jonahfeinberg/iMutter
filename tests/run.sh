#!/bin/bash
# Scores test sentences three groups at a time: tests/run.sh tests/text.tsv tests/hard.tsv ...
cd "$(dirname "$0")/.." || exit 1
D=$(mktemp -d)
for f in "$@"; do grep -v '^#' "$f"; done | awk -v d="$D" 'NF { print > (d "/part" NR % 3) }'
for i in 0 1 2; do iMutter.app/Contents/MacOS/iMutter --check text "$D/part$i" > "$D/out$i" 2>&1 & done
wait
[ -z "$QUIET" ] && cat "$D"/out* | grep -v "right;\|^ready"
cat "$D"/out* | awk '/right;/ { split($1, a, "/"); r += a[1]; t += a[2] } END { print r "/" t " right" }'

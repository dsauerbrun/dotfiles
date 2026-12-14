#!/usr/bin/env bash
# Usage: langsmith-queue.sh <queue-id> <since-iso-utc> <out-dir>
# Writes <out-dir>/queue.json (items added since <since>) and <out-dir>/tr/<trace>.json (every run in each trace).
set -euo pipefail
queue=$1 since=$2 out=$3
api=https://api.smith.langchain.com/api/v1
hdr=(-H "x-api-key: $LANGSMITH_API_KEY" -H "X-Tenant-Id: $LANGSMITH_WORKSPACE_ID")
mkdir -p "$out/tr"

offset=0; : > "$out/pages.jsonl"
while :; do
  page=$(curl -sf "${hdr[@]}" "$api/annotation-queues/$queue/runs?limit=100&offset=$offset")
  echo "$page" >> "$out/pages.jsonl"
  [ "$(jq length <<<"$page")" -lt 100 ] && break
  offset=$((offset + 100))
done
jq -s --arg since "$since" 'add | map(select(.added_at >= $since)) | sort_by(.added_at)' "$out/pages.jsonl" > "$out/queue.json"
echo "queue items since $since: $(jq length "$out/queue.json")" >&2

# LangSmith rate-limits trace reads; retry each with a 12s pause.
jq -r '.[] | "\(.trace_id) \(.session_id)"' "$out/queue.json" | while read -r trace session; do
  f="$out/tr/$trace.json"
  for _ in 1 2 3 4 5 6; do
    jq -e '.runs | type == "array"' "$f" >/dev/null 2>&1 && break
    curl -s -X POST "${hdr[@]}" -H 'content-type: application/json' "$api/runs/query" \
      -d "{\"session\":[\"$session\"],\"trace\":\"$trace\",\"limit\":100}" > "$f"
    jq -e '.runs | type == "array"' "$f" >/dev/null 2>&1 || sleep 12
  done
done
missing=0
for f in "$out"/tr/*.json; do jq -e '.runs | type == "array"' "$f" >/dev/null 2>&1 || missing=$((missing + 1)); done
echo "traces downloaded: $(ls "$out/tr" | wc -l), failed: $missing" >&2

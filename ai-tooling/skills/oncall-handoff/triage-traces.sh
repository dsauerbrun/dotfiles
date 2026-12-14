#!/usr/bin/env bash
# Usage: triage-traces.sh <out-dir>
# One line per trace: queryReporting calls, SQL errors, empty results, tool count and latency.
for f in "$1"/tr/*.json; do
  jq -r --arg t "$(basename "$f" .json)" '
    (.runs | map(select(.name == "queryReporting"))) as $q
    | (.runs | map(select(.run_type == "chain" and .parent_run_id == null))[0]) as $root
    | ($q | map(select(.error != null or ((.outputs | tostring) | test("SQL compilation error|Invalid input|rejected|not authorized")))) | length) as $err
    | "\($t[0:8])\tstart=\($root.start_time[0:16])\tqr=\($q | length)\tsql_err=\($err)\tempty=\($q | map(select((.outputs.rows? // [1]) | length == 0)) | length)\ttools=\(.runs | map(select(.run_type == "tool")) | length)\tlat=\((($root.end_time | sub("\\..*"; "") + "Z" | fromdate) - ($root.start_time | sub("\\..*"; "") + "Z" | fromdate)))s\ttruncated=\(.runs | length >= 100)"' "$f"
done | sort -k2 | column -t

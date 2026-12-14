#!/usr/bin/env bash
# Usage: show-trace.sh <trace-json>
# Prints the user's questions, each queryReporting call (why, SQL, output) and the final answer.
f=$1
echo "=== $(basename "$f" .json)"
jq -r '.runs[] | select(.run_type == "chain" and .parent_run_id == null) | .inputs.messages[]? | select(.role == "user")
  | .content | if type == "string" then . else (map(.text? // "") | join(" ")) end
  | select(test("<context>") | not) | "Q: " + .[0:700]' "$f"
jq -r '[.runs[] | select(.name == "queryReporting")] | sort_by(.start_time)[]
  | "--- QR \(.start_time[11:19]) err=\(.error // "" | tostring | .[0:300])
  WHY: \(.inputs.args[0].explanation // "" | .[0:250])
  SQL: \(.inputs.args[0].sqlText // (.inputs | tostring) | gsub("\\s+"; " ") | .[0:800])
  OUT: \(.outputs | tostring | .[0:400])"' "$f"
jq -r '.runs[] | select(.run_type == "chain" and .parent_run_id == null) | "FINAL: " + ((.outputs | tostring) | .[0:1500])' "$f"

#!/usr/bin/env bash
# Dump every review and inline comment I left on PRs in $WORK_GITHUB_REPO since a date,
# as JSONL plus a readable Markdown corpus. Used to refresh review-voice.md.
#
# Usage: export-my-reviews.sh [since=YYYY-MM-DD] [out-dir=/tmp/my-reviews]
set -euo pipefail
since="${1:-2025-05-19}"
out="${2:-/tmp/my-reviews}"
f=~/.config/agent-skills.env; [ -f "$f" ] && set -a && . "$f" && set +a
repo="${WORK_GITHUB_REPO:?set WORK_GITHUB_REPO}"
# A fine-grained GH_TOKEN in the environment may lack access to the repo; prefer the keyring token.
if ! gh api "repos/$repo" --silent 2>/dev/null; then export -n GH_TOKEN 2>/dev/null || true; unset GH_TOKEN; fi
me=$(gh api user --jq .login)
mkdir -p "$out"
q="repo:$repo is:pr reviewed-by:$me -author:$me updated:>=$since sort:updated-desc"
cat > "$out/q.graphql" <<'EOF'
query($q:String!, $me:String!, $after:String){
  search(query:$q, type:ISSUE, first:25, after:$after){
    pageInfo{ hasNextPage endCursor }
    nodes{ ... on PullRequest {
      number title url createdAt mergedAt state
      author{ login }
      reviews(author:$me, first:30){ nodes{ state body submittedAt url
        comments(first:50){ nodes{ path body diffHunk url createdAt replyTo{ id } } } } }
    } }
  }
}
EOF
after=""; i=0; : > "$out/reviews.jsonl"
while :; do
  i=$((i+1)); ok=0
  for _ in 1 2 3 4; do
    if [ -z "$after" ]; then resp=$(gh api graphql -F query=@"$out/q.graphql" -f q="$q" -f me="$me" 2>/dev/null || true)
    else resp=$(gh api graphql -F query=@"$out/q.graphql" -f q="$q" -f me="$me" -f after="$after" 2>/dev/null || true); fi
    if echo "$resp" | jq -e '.data.search.nodes' >/dev/null 2>&1; then ok=1; break; fi
    sleep 3
  done
  [ $ok = 1 ] || { echo "page $i failed after retries" >&2; break; }
  echo "$resp" | jq -c '.data.search.nodes[]' >> "$out/reviews.jsonl"
  has=$(echo "$resp" | jq -r '.data.search.pageInfo.hasNextPage'); after=$(echo "$resp" | jq -r '.data.search.pageInfo.endCursor')
  echo "page $i" >&2
  [ "$has" = true ] || break
  [ $i -ge 60 ] && break
done
jq -r '
  . as $pr |
  ($pr.reviews.nodes[] | select(.body != "" or (.comments.nodes|length)>0)) as $r |
  "### PR #\($pr.number) \($pr.title) (by \($pr.author.login), \($r.state), \($r.submittedAt[0:10]))\n" +
  (if $r.body != "" then "REVIEW BODY: \($r.body)\n" else "" end) +
  ([$r.comments.nodes[] | "  - [\(.path)] \(if .replyTo then "(reply) " else "" end)\(.body|gsub("\n";" ⏎ "))"] | join("\n")) + "\n"
' "$out/reviews.jsonl" > "$out/corpus.md"
jq -s '{prs: length, reviews: ([.[].reviews.nodes[]]|length), comments: ([.[].reviews.nodes[].comments.nodes[]]|length),
        states: ([.[].reviews.nodes[].state]|group_by(.)|map({(.[0]):length})|add)}' "$out/reviews.jsonl"
echo "corpus: $out/corpus.md"

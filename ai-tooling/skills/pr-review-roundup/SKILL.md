---
name: pr-review-roundup
description: Review every open PR where I am personally requested as a reviewer and have not yet responded, tell me where to focus as a reporting-team maintainer, draft comments in my voice for my approval, flag lint/Greptile/AGENTS.md candidates, then list the PRs I already responded to and who is waiting on whom. Use when I ask for a review roundup, "what should I review", "review my queue", or invoke pr-review-roundup. Read-only on GitHub unless I approve a specific comment.
---

# PR review roundup

One pass over my review queue, written to a Claude Doc (see **Roundup doc**)
with a short summary in chat. Two parts:

1. **Needs my review**: open, non-draft PRs where I am requested *by name* and
   have never reviewed or commented. Each gets a focused review brief.
2. **Already responded**: open PRs I reviewed or commented on, classified by
   who is waiting on whom.

Never post, approve, request changes, resolve threads, or check out a branch on
your own. Drafted comments are proposals; I say which to post, then you post
exactly those (see **Posting an approved comment**). The one thing you do
without asking is drop me from PRs my team no longer owns (see **Stale
requests: remove me**).

Optional arguments: `--include-drafts`, `--include-team-requests`,
`--only <pr-number>[,<pr-number>]`, `--skip-responded`.

## Configuration

Work-specific values are not in this file. Load them first:

```sh
f=~/.config/agent-skills.env; [ -f "$f" ] && set -a && . "$f" && set +a
for v in WORK_GITHUB_REPO WORK_REPO_DIR REVIEW_TEAM; do echo "$v=$(printenv "$v")"; done
echo "me=$(gh api user --jq .login)"
```

Substitute the printed values below; shell state doesn't carry between calls.
If one is empty, ask me for it and point to
`~/dotfiles/ai-tooling/skills/README.md`.

- `$WORK_GITHUB_REPO`: `owner/name`. `$WORK_REPO_DIR`: its checkout, used as cwd
  for reading surrounding code.
- `$REVIEW_TEAM`: the GitHub team I review for, e.g. `@VantaInc/reporting`.
  Review briefs are scoped to files this team maintains.
- `SKILL_DIR=$HOME/dotfiles/ai-tooling/skills/pr-review-roundup`.
- Team members, for the "already approved" check:
  `gh api orgs/${REVIEW_TEAM#@*/}/teams/${REVIEW_TEAM##*/}/members --paginate --jq '.[].login'`
  (that is `orgs/<org>/teams/<slug>/members`). If this 403s, say so and
  treat no one as a teammate.

**Token check.** If `gh api repos/$WORK_GITHUB_REPO` returns 404, the
`GH_TOKEN` in the environment is a fine-grained PAT without repo access. Prefix
every `gh` call in this run with `env -u GH_TOKEN` to fall back to the keyring
token, and tell me once.

Read `$SKILL_DIR/review-voice.md` before writing any brief or comment. It is
my review priorities and tone, distilled from ~900 of my reviews.

## 1. Build the queue

```sh
me=$(gh api user --jq .login)
gh api graphql -F query=@$SKILL_DIR/needs-review.graphql -f me="$me" \
  -f q="repo:$WORK_GITHUB_REPO is:pr is:open -is:draft user-review-requested:$me -reviewed-by:$me -commenter:$me -author:$me" \
  | jq -r --arg me "$me" --arg team "<space-separated team logins>" '($team | split(" ")) as $t | .data.search.nodes[] | "\(.number)\t\(.author.login)\t+\(.additions)/-\(.deletions) \(.changedFiles)f\tstill=\([.reviewRequests.nodes[].requestedReviewer.login // empty] | index($me) != null)\tteamApproved=\([.latestReviews.nodes[] | select(.state == "APPROVED" and .author.login != $me and (.author.login as $a | $t | index($a) != null)) | .author.login] | join(","))\t\(.title)"'
```

- `user-review-requested` excludes team-only requests. With
  `--include-team-requests`, switch to `review-requested:$me` and mark those
  rows "(team)". Otherwise report the skipped team-only count in one line.
- The search index lags. Drop rows where `still=false` and say so. If I ask why
  a PR is in the queue, the `timelineItems` in the same result show who
  requested whom and when.
- `--include-drafts` removes `-is:draft`.
- `teamApproved` non-empty means another `$REVIEW_TEAM` member has already
  approved the current head. Those PRs go to **Optional review, already
  approved** instead of the main queue: a one-line entry per PR with who
  approved and when, no brief. Offer to brief any of them if I ask. If the
  teammate's approval was dismissed by a later push, `latestReviews` won't
  show APPROVED and the PR stays in the main queue.

### Stale requests: remove me

Rebases often leave me requested after `$REVIEW_TEAM` stops owning any file in
the PR. For every PR where I am still requested by name (part 1 rows, and
part 3 `waiting-on-me:*` rows), check ownership before briefing it:

- **Owned** if the `<!-- maintainers-comment -->` bot comment has a section
  for `$REVIEW_TEAM`, *or* any changed file's last matching rule in
  `$WORK_REPO_DIR/CODEOWNERS` lists `$REVIEW_TEAM`. With no bot comment, use
  the nearest `MAINTAINERS` file as in part 2 step 1.
- **Not owned** → remove me as a reviewer without asking. This is a standing
  approval for this one action:
  `gh api repos/$WORK_GITHUB_REPO/pulls/$n/requested_reviewers -X DELETE -f 'reviewers[]=<me>'`.
  If `$REVIEW_TEAM` itself is still requested, remove it in the same call
  with `-f 'team_reviewers[]=<team slug>'`.
- Exception: if the description or a comment asks me *by name* for context,
  don't remove me. Brief it as usual with the one-line "nothing
  `$REVIEW_TEAM` maintains" note.

List removed PRs under **Removed from reviewers** in the doc (number, title,
which teams own the files now) and give the count in chat. Don't post a
comment about the removal.

## 2. Review each PR

Do the PRs in parallel when the agent supports subagents (one read-only
subagent per PR, each given this section, `review-voice.md`, and the PR
number). Otherwise go sequentially, smallest diff first. Everything is
read-only: `gh pr view`, `gh pr diff`, `gh api`, and reading files in
`$WORK_REPO_DIR`. Don't check out the branch.

For each PR:

1. **Scope.** Find the files `$REVIEW_TEAM` maintains from the bot comment that
   starts with `<!-- maintainers-comment -->` (author
   `developer-experience-ci-cd-app`):
   `gh pr view $n --json comments --jq '.comments[] | select(.body | startswith("<!-- maintainers-comment -->")) | .body'`.
   If there is no such comment, walk up from each changed file to the nearest
   `MAINTAINERS` file in `$WORK_REPO_DIR` and match `$REVIEW_TEAM`. If no
   file is in scope, the brief is one line: "nothing $REVIEW_TEAM maintains;
   you were requested by name, probably for context", plus the author's
   reason if the description gives one.
2. **Read.** PR description, `gh pr diff $n`, existing human and bot comments
   (don't repeat what Greptile or a human already raised; if a bot finding
   looks right and unaddressed, say so in one line). Read surrounding code for
   anything in scope you can't judge from the hunk.
3. **Classify the PR** as *mechanical* (an import move, package extraction,
   lint or tooling migration, rename sweep, translation sync, where in-scope
   hunks are the same transformation repeated) or a *real change*. For a
   mechanical PR, confirm nothing behavioral rode along in the in-scope files
   and keep the brief to a few lines with a suggested one-line approval. For
   a real change, **apply the checklist** in `review-voice.md` §"What I look
   for", in priority order, to every in-scope hunk, and say what you
   considered and dismissed, so a "nothing to add" is earned. Also check what the diff *doesn't* touch
   when the pattern usually requires it (a flag, a `MAINTAINERS` entry, a
   generated type override, a test).
4. **Draft comments** only where I would plausibly leave one, in my voice:
   label severity, ask rather than tell unless it is a defect, link to the
   existing pattern or doc. At most ~5 per PR; fold "same comment as above"
   repeats into one. Mark each `blocking`, `non-blocking`, or `question`.
5. **Flag codebase improvements.** Anything an LLM author got wrong that a
   machine or a written rule would have prevented. Route with the repo's
   `add-code-review-rule` skill rubric (`.agents/skills/add-code-review-rule/`
   in `$WORK_REPO_DIR`):
   - mechanical and judgment-free → **lint** (`eslint-plugin-vanta`,
     `oxlint-plugin-vanta`, or Semgrep); name the pattern and a one-line rule
     idea.
   - a convention about how to write code → **AGENTS.md** in the smallest
     covering directory; name the directory.
   - a recurring judgment call → **Greptile**: package `.greptile/rules.md`,
     root `.greptile/config.json` scoped rule, or a `CODE_REVIEW.<topic>.md`;
     name the surface.
   Skip one-offs. Note if the same flag has come up in an earlier PR in this
   run.

### Brief format

Each PR's work produces an **effort** score (1–10), a **suggested verdict**
(approve | approve with followups | comment | request changes), any
**blocker** that has to clear before I act (red CI, another team's change
request), and a details section. The verdict and effort put the PR in a
group in **At a glance** (see **Output shape**). Lead with the verdict:
I read the first line and decide whether to go further.

```
### [#<n> details](https://github.com/<owner>/<repo>/pull/<n>)

**<Verdict>.** <1–2 sentences: why, and what has to clear first, if anything.>

<author> · +<add>/-<del> · <k> of <files> files are <team>'s · CI <state>

**Look at, in order:**
1. `<path>` L<a>–<b>: <what to check and why it matters>
2. …

**Likely bugs:** <omit when none>
**Bot findings worth a look:** <omit when none>

**Comments** (tick to post):

- [ ] [<blocking|non-blocking|question>] `<path>` L<line>
    > <comment text in my voice>
- [ ] …

[↑ back to the checklist](#at-a-glance)
```

- The heading is a link to the PR whose text is exactly `#<n> details`,
  because the checklist links to its anchor `#<n>-details`.
- Every file reference in the doc links to the code, with the short name and
  line as the link text, for example
  [`controlStatusesAllBus.ts` L26](https://github.com/VantaInc/obsidian/pull/236706/files#diff-6695…R26).
  This covers the "look at" items, comment targets, prose and the drafted
  comment text, which keeps its links when posted. Each reference gets its
  own link: a file name, a symbol pointing at its definition, and every line
  number, so "L187/L207" is two links.
  - Lines the PR diff shows → their place in the PR diff:
    `https://github.com/<owner>/<repo>/pull/<n>/files#diff-<hash>R<a>-R<b>`,
    where `<hash>` is `printf %s "<full path>" | sha256sum`. Use `R` for
    new-side lines, `L` for deleted ones, and drop `-R<b>` for a single line.
    The diff shows only the lines inside a hunk, changed or context, so check
    the range against the hunk headers
    (`gh pr diff <n> | awk '/^diff --git/{f=$4} /^@@/{print f, $0}'`):
    every line from `<a>` to `<b>` must fall inside one `+<start>,<count>` hunk.
  - Lines the diff hides, in a changed file → a permalink on the PR's head
    commit (`gh pr view <n> --json headRefOid`), whose line numbers match the
    new side:
    `https://github.com/<owner>/<repo>/blob/<head sha>/<path>#L<a>-L<b>`.
    Never link a diff anchor for these: GitHub opens the diff with them
    collapsed, so the reader lands on nothing.
  - A file the PR doesn't change → a permalink on the PR's base commit
    (`gh pr view <n> --json baseRefOid`):
    `https://github.com/<owner>/<repo>/blob/<base sha>/<path>#L<a>-L<b>`.
  - A PR number → its PR URL.
- Mechanical PR: no numbered list. Name the in-scope files and lines in the
  verdict paragraph, and say that nothing behavioral rode along.
- Real change: at most 5 "look at" items, most important first, one line
  each. What you considered and dismissed goes in one line after the list,
  not as items.
- No drafted comments: write "No comments drafted." and, if there's a
  reason, why (for example, a reviewer already raised it).
- Codebase improvement candidates go in the doc-level section, tagged with
  the PR number, not in the PR's details.

## 3. Already responded

Skip with `--skip-responded`. Two searches, deduped by number, because a
PR-level comment without a review only matches `commenter:`:

```sh
me=$(gh api user --jq .login)
for q in "reviewed-by:$me" "commenter:$me"; do
  gh api graphql -F query=@$SKILL_DIR/responded.graphql -f me="$me" \
    -f q="repo:$WORK_GITHUB_REPO is:pr is:open -author:$me $q sort:updated-desc"
done | jq -s --arg me "$me" '[.[] | .data.search.nodes[]] | unique_by(.number) | {data:{search:{nodes:.}}}' \
  | jq -c --arg me "$me" -f $SKILL_DIR/classify-responded.jq
```

Buckets, in the order to report them:

| Bucket | Meaning | What to say |
| --- | --- | --- |
| `waiting-on-me:re-requested` | author re-requested me after my last review | "re-review requested <when>; <n> commits since". Offer to run a part-2 brief on the delta (`gh pr diff` is the whole PR; compare against the threads I left). |
| `waiting-on-me:replied` | someone replied in a thread I started, or @-mentioned me, after my last comment | quote the reply (`repliedToMe`/`mentions`) with its URL |
| `waiting-on-me:pushed-after-changes-requested` | I requested changes and they pushed | "they pushed <when>; re-review likely wanted even without a re-request" |
| `waiting-on-author` | my unresolved threads have my comment last, no new activity | "ball in their court; <n> open threads" |
| `approved-unmerged` | I approved, PR still open | one line each; note `mergeState` (BLOCKED/BEHIND/CLEAN) and other approvals |
| `quiet` | I commented, no open threads, no verdict | one line |
| `draft` | PR went back to draft | one line, count only unless it has activity |

Everything the jq emits is evidence; don't infer "waiting on me" from
anything it doesn't show. `myState` is my latest non-COMMENTED verdict, falling
back to the last review state; DISMISSED means a push wiped my verdict.

## Output shape

This is one run's tab in the roundup doc (see **Roundup doc**). The top is
a checklist I can see all at once, then tick off a PR at a time in any order
I choose. Everything I need to act on a PR, drafted comments included, sits
in that PR's details section further down the same tab, one click away.

```
# PR review roundup <date>
<as-of date chip> · <me>

## At a glance

<summary line>. Tick a PR off when you're done; **details** jumps to its comments.

### Approve now, about 2 minutes each          ← effort 1–2, verdict approve, no blocker
- [ ] **[#<n>](<url>)** <short title>: <one clause: why it's quick> · [details](#<n>-details)

### Approve after <blocker>                     ← verdict approve, but CI is red or a
- [ ] …                                           blocker must clear first; name it

### Real review, about <time>                   ← effort ≥ 3, or verdict comment /
- [ ] **[#<n>](<url>)** <short title>: <verdict>; <k> comments drafted · [details](#<n>-details)   request changes; hardest last

### Waiting on me from earlier reviews          ← part 3 waiting-on-me:* buckets
- [ ] **[#<n>](<url>)** <short title>: <what changed, e.g. "re-review requested Nov 30, 3 commits since"> · [details](#<n>-details)

### FYI, nothing to do                          ← plain bullets, no checkboxes
- [#<n>](<url>): optional, <teammate> approved      ← Optional review, already approved
- [#<n>](<url>): waiting on <author> to <reply…>    ← waiting-on-author
- [#<n>](<url>): you approved; <merge state>        ← approved-unmerged
- [#<n>](<url>): quiet / back to draft              ← quiet, draft
- #<n>: closed since the last run

<one line: removed-from-reviewers count, skipped count>

## Details
### #<n> details                                ← Brief format; same order as the checklist

## Codebase improvement candidates  ← deduped across all PRs, grouped lint / AGENTS.md / Greptile, (#n) tags
## Removed from reviewers           ← stale requests where $REVIEW_TEAM owns nothing (see §1)
## Skipped                          ← team-only requests, stale requests, drafts (counts + numbers)
```

- Leave out any group that is empty, except **At a glance** itself.
- Order the groups as shown, and the items within each group by effort,
  lowest first.
- The summary line is "<a> need you: <x> quick approves, <y> after a blocker,
  <z> real reviews. <c> waiting on you from earlier reviews, <d> waiting on
  others."
- PRs that are waiting on me get a details section too. If I haven't asked
  for a delta brief, it holds the quoted reply or the push summary, plus the
  offer to brief the delta.
- The heading text `## At a glance` and `#<n> details` must be exactly that,
  because the links point at their anchors. Each details heading also links
  to its PR.
- In the doc, PR numbers are Markdown links (bare URLs aren't clickable
  there). In chat, URLs are plain text on their own line.

## Roundup doc

When the agent has the Claude Docs tools (Claude Code), every run writes to
one standing doc, **PR review roundup**:
https://claude.ai/artifact/NAxAzhuhe4fXxjBoKWfdjv (doc id
`ab739b60-ac76-4da2-a452-ff2fa72f0549`). Each run adds **one new tab** to it.
Don't create a new doc, and don't edit an earlier run's tab.

1. Load the docs guide (`guide` with `topic.index`, `topic.editing` and
   `topic.tabs`) before the first docs call.
2. Name the tab `<YYYY-MM-DD HH:MM> <tz>`, the run's start time in my local
   time, and give it an `order` that puts the newest tab first:
   `printf 'r%010d' $((9999999999 - $(date +%s)))`. Tab orders compare as
   strings, so a later run gets a smaller value.
3. Create the tab first, holding the title, the byline and one `pending` block
   per **Output shape** section (ex.1 in `topic.tabs`, with the tab's
   `birthName` free of `/`). Give me its link,
   `https://claude.ai/artifact/NAxAzhuhe4fXxjBoKWfdjv#<tab id>`, in one short
   line, then fill one section per call.
4. Docs folders can't be set from any tool, so don't try to file the doc and
   don't report that as a failure.

In chat, report only: the one-line summary, the new tab's URL as plain text, the
three most urgent items, and anything that failed or was skipped. Keep the
full briefs in the doc.

Without the docs tools (Codex, pi, OpenCode for now): write the same Markdown
to `~/pr-review-roundup/<YYYY-MM-DD-HHMM>.md`, print that path and the
summary, and say the Claude Doc wasn't created.

**Posting from the doc.** When I say "post the ticked comments" (or name a
PR), read that run's tab back (the newest unless I name one), collect every
`- [x]` suggested comment under
**Details** (the checkboxes in **At a glance** only track my progress), show me the
exact text and target per comment, and post only after I confirm, following
**Posting an approved comment**. Edits I made to the comment text in the doc
are the text to post. Afterwards append `· posted <url>` to that line in the
doc.

## Posting an approved comment

Only after I name the comment(s) to post, verbatim or with my edits. Post
inline comments as one review so the author gets one notification:

```sh
sha=$(gh pr view $n --json headRefOid --jq .headRefOid)
gh api repos/$WORK_GITHUB_REPO/pulls/$n/reviews -X POST \
  -f commit_id="$sha" -f event=COMMENT \
  -f body="<optional summary in my voice>" \
  --input <(jq -n --arg p "<path>" --argjson l <line> --arg b "<text>" \
    '{comments: [{path: $p, line: $l, side: "RIGHT", body: $b}]}')
```

A PR-level comment is `gh pr comment $n --body "<text>"`. Approval, requesting
changes, and resolving threads stay mine; if I ask, use
`gh pr review $n --approve|--request-changes --body "<text>"` with the exact
text I gave. Print the URL of what was posted.

## Ground rules

- Read-only by default. Nothing is posted, approved, resolved, or checked out
  without my explicit go-ahead for that specific action. The one standing
  exception: removing me from reviewers on PRs `$REVIEW_TEAM` no longer owns
  (§1 **Stale requests**).
- Scope to `$REVIEW_TEAM` files. Mention an out-of-scope problem only if it
  is a probable bug or security issue, in one line, marked out of scope.
- Don't restate bot or human comments already on the PR.
- Prefer fewer, better comments, but reach "no comments" on a real change
  by considering improvements and dismissing them, not by skipping the pass.
  A nit I'd skip, you skip.
- Keep the corpus fresh: when I say my voice file is stale, run
  `$SKILL_DIR/export-my-reviews.sh [since]` and propose edits to
  `review-voice.md`; don't rewrite it wholesale.

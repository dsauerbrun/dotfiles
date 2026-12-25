---
name: oncall-handoff
description: Prepare my on-call handoff at the end of a shift. Round up the team's Datadog alerts and the #eng-app-performance-alerts threads that tag @reporting-oncall for the shift, grouped by cause, as a draft entry in the on-call log notebook's template with links to every monitor, Slack thread, PR and incident. Review the on-call dashboard for what to focus on, pick two interesting LangSmith traces from the agent query queue to review, and file Jira tasks for traces I mark unsound. Use when I say I'm handing off on-call, ask for an on-call roundup or shift summary, or invoke oncall-handoff.
---

# On-call handoff

Five steps, in this order. Each one ends with a short report in chat, so I can
stop after any of them. Steps 1–3 are read-only. Never edit the notebook, post
to Slack, move LangSmith items or create Jira tickets unless I approve that
specific write.

1. Alert roundup → a draft notebook entry
2. Dashboard review → what to focus on
3. LangSmith: two traces worth reviewing
4. Tickets for traces I marked unsound (only when I ask)
5. Offer to paste the entry into the notebook (only when I ask)

## Configuration

- Datadog team tag: `reporting`
- On-call log notebook: https://app.datadoghq.com/notebook/15250545 (ID `15250545`)
- On-call dashboard: https://app.datadoghq.com/dashboard/vng-4gi-itj (ID `vng-4gi-itj`)
- Alerts channel: #reporting-alerts (Slack channel ID `C0AVDHK3KD5`)
- Shared performance channel: #eng-app-performance-alerts (Slack channel ID
  `C06AZH0S8DA`). Other teams page us there by tagging the
  `@reporting-oncall` user group (ID `S0B59F1F9S8`).
- LangSmith org `48d5f062-4d9f-4a5a-97b3-969da929d3f4`, custom app
  `eb9c8278-ffed-4b2e-8274-b9b7cc0b9ec3`
- LangSmith "[Reporting] Query Reporting" queue:
  `073473d5-0961-4900-860b-fb7b8831c8c9`
- LangSmith "[Reporting] Weekly Quality Review" queue:
  `7e5c02a3-0f3b-4d90-8493-fbf9c29f4027`
- Jira epic for agent-quality tasks: `REP-709`
- LangSmith API access needs `LANGSMITH_API_KEY` and `LANGSMITH_WORKSPACE_ID`
  in the environment. Check with
  `env | grep -cE '^LANGSMITH_(API_KEY|WORKSPACE_ID)='` (expect 2). If either
  is missing, say so and skip steps 3 and 4.
- `SKILL_DIR=$HOME/dotfiles/ai-tooling/skills/oncall-handoff`
- Work in the session scratchpad. Call it `$OUT` below.
- Use the `pup` skill for Datadog. Load it before the first `pup` call. Run
  `pup auth test` first.

### Shift window

Shifts turn over on **Mondays at 12:00 America/New_York**. The shift that is
ending started at the previous turnover and ends at the latest one, or now if
I run this before noon on Monday. Compute both in UTC with
`TZ=America/New_York date`. Don't hardcode 17:00 UTC, because the offset moves
with daylight saving. Keep three forms of each bound: ISO, epoch seconds (for
`pup metrics` and `pup slos`) and epoch milliseconds (for logs).
The **previous shift** is the week before. Use it as the baseline in step 2.

The notebook says the turnover rule. If its intro text no longer matches this,
trust the notebook and tell me.

## 1. Alert roundup

```sh
pup notebooks get 15250545 > $OUT/nb.json
pup events search --query "source:alert team:reporting -status:ok" \
  --from <start-iso> --to <end-iso> --limit 1000 > $OUT/ev.json
```

- Read the notebook's intro markdown cell for the entry template, the runbook
  link and the format the last few shift entries used. Match their style:
  monitor names as links, counts, dates in UTC, one line of cause, and links
  to the fix.
- Group events by `monitor_id`. Normalize the titles: strip `[P1]`-style
  prefixes, `[Triggered on {...}]`, and 24-hex Mongo IDs. Then count by
  monitor and by day. Split prod from staging.
- **Group by cause, not by monitor.** Bursts across several monitors in the
  same hour usually share one cause. For each group, find it:
  - Read the monitor's query (`pup monitors get <id>`), then the logs behind it
    (`pup logs aggregate --group-by '@error.message'`).
  - Logs older than about 7 days need `--storage flex`. Without it, results
    come back nearly empty and look like a quiet week.
  - Read #reporting-alerts with `slack_read_channel` on `C0AVDHK3KD5`,
    oldest = shift start. Read every thread that has replies. Humans say there
    what was real and what the fix was.
  - Find every thread in #eng-app-performance-alerts that tags
    `@reporting-oncall`. The tag usually sits in a reply, not the alert
    itself, so search rather than skim the channel:
    `slack_search_public` with keywords `["reporting-oncall"]`, filters
    `in:<#C06AZH0S8DA> after:<day before shift start>`, `include_bots: true`.
    Keep results whose timestamp falls in the shift, then read each whole
    thread with `slack_read_thread` on its `thread_ts`. Also re-check threads
    tagged in earlier shifts that are still unresolved in the notebook's last
    entry. For each thread, note who asked, what they asked, whether we
    answered and the outcome. Fold it into the matching cause group, or give
    it its own group when no reporting monitor fired.
  - Search Slack for the error text and `incident` to find INC channels and
    their resolution. Search GitHub for the fix or revert PR.
- An `@reporting-oncall` thread with no reply from our team, or an open
  question, goes under **Still open** with its permalink.
- Classify each group as real (with cause and fix), noise (and why), or
  unexplained. Never guess a cause. Say "unexplained" and what you checked.
- Also list monitors currently not OK:
  `pup monitors search --query "team:reporting env:prod"`, filtered to
  `status != "OK"`. Call out **No Data** separately. It often means a broken
  query, not health.

**Output:** a draft entry in the notebook's template (`## <Mon D> - <Mon D>`,
Alerts / Investigated / Still open / Runbook updates / Detection gaps).
Fill Runbook updates with "none" plus a suggestion if a group had no runbook
section. Detection gaps come from step 2 too, so add them after it.
Below the draft, list every reference as plain URLs: monitors
(`https://app.datadoghq.com/monitors/<id>`), Slack permalinks, PRs, incidents
and Jira tickets.

## 2. Dashboard review

```sh
pup dashboards get vng-4gi-itj > $OUT/dash.json
```

Walk every widget, including those inside groups: title, data source, query.
Re-run each query for this shift and for the previous one, with `$env`
template variables set to `env:prod`. Use `pup metrics query` for metrics,
`pup logs aggregate --storage flex` for logs and `pup slos status` for SLOs.

Rules learned the hard way:
- `pup slos status` wants `--from`/`--to` as epoch seconds.
- `p50` isn't supported in logs percentiles; use `p75`.
- The shell is zsh, where `set -- $w` doesn't word-split. Write helper loops
  as bash scripts, or pass explicit arguments.
- Request-count widgets grouped by `@operationName` also count
  "Snowflake query completed" log lines. Restrict to `@meta.responseTime:*`
  for real request counts, and say whether the widget itself overcounts.

Report only what changed or matters, ranked:
- regressions against the previous shift (latency, error rate, query count per
  request)
- SLO error-budget burn (remaining now vs. at the start of the shift)
- lag or freshness that rose without a monitor firing (a **detection gap**,
  which goes into the step 1 draft)
- concentration in one domain or operation (find the domain with
  `@authInfo.domainId`)
- widgets that are broken, empty or misleading

For each item, give the number, the comparison, a likely cause if the evidence
supports one, and a suggested action.

## 3. LangSmith: two traces worth reviewing

The queue page is
`https://smith.langchain.com/o/48d5f062-4d9f-4a5a-97b3-969da929d3f4/a/-/custom-apps/eb9c8278-ffed-4b2e-8274-b9b7cc0b9ec3?appRoute=%2Fqueues%2F073473d5-0961-4900-860b-fb7b8831c8c9`.
It shows no input or output previews, so read the traces themselves.

```sh
$SKILL_DIR/langsmith-queue.sh 073473d5-0961-4900-860b-fb7b8831c8c9 <start-iso> $OUT/ls
$SKILL_DIR/triage-traces.sh $OUT/ls
$SKILL_DIR/show-trace.sh $OUT/ls/tr/<trace-id>.json   # for each candidate
```

`langsmith-queue.sh` retries rate-limited trace reads slowly. Wait for it, and
report any that still failed.

Shortlist using the triage columns: SQL errors, empty results, many calls or
high latency, truncated traces (100+ runs). Then read each candidate with
`show-trace.sh`. A good pick teaches something beyond one bad answer:
- the agent gave up or answered "couldn't verify" after an empty or failed
  query, without trying a broader query
- the agent hit a SQL error and recovered, or didn't (say what the error was:
  a nonexistent column, an alias out of scope, a wrong table)
- the data had a trap the agent handled well or badly, such as duplicated
  scope rows, framework filters, or snapshot vs. `DAY` columns
- numbers in the answer you can check against the query output
- a query on recent data inside the warehouse's freshness lag (up to about
  two hours)

Before calling something a bug, check what the trace actually ran. Read the
full failing and fixed SQL around the error position. Don't infer the cause
from the error text alone.

**Output:** two picks and one runner-up. For each give what the user asked,
what the agent did, why it's interesting and what to check during review,
plus links:
- queue item: `https://smith.langchain.com/o/48d5f062-4d9f-4a5a-97b3-969da929d3f4/a/-/custom-apps/eb9c8278-ffed-4b2e-8274-b9b7cc0b9ec3?appRoute=%2Fqueues%2F073473d5-0961-4900-860b-fb7b8831c8c9%3Fitem%3D<queue_run_id>`
  (`queue_run_id` from `queue.json`)
- trace: `https://smith.langchain.com/o/48d5f062-4d9f-4a5a-97b3-969da929d3f4/projects/p/<session_id>/r/<trace_id>?trace_id=<trace_id>`

Remind me of the notebook's manual step: send each pick to the weekly
quality-review queue (`7e5c02a3-0f3b-4d90-8493-fbf9c29f4027`) with "Send to
another queue" in the trace sidebar. Don't move them yourself.

## 4. Tickets for unsound traces

When I say I marked a trace unsound (or any other grade):

1. Read the human feedback:
   ```sh
   curl -s -H "x-api-key: $LANGSMITH_API_KEY" -H "X-Tenant-Id: $LANGSMITH_WORKSPACE_ID" \
     "https://api.smith.langchain.com/api/v1/feedback?run=<trace_id>&limit=100" \
     | jq '[.[] | select(.feedback_source.type == "app") | {key, score, comment}]'
   ```
   `type == "app"` is a human grade. `api` and `auto_eval` are evaluators.
   Treat the human comment as the root cause, even when it differs from your
   own hypothesis, and note your hypothesis as an open question.
2. Find the code that owns the behavior (for example the tool's description
   or schema) and check whether the guidance already exists.
3. Look for an existing ticket first: children of `REP-709`, plus a
   JQL text search on the failure mode. If one matches, offer to comment on it
   instead of filing a duplicate.
4. Use the `jira-operations:jira` skill to create the ticket. Default to a
   **Task** under `REP-709`, unassigned. Show me the full draft
   (problem, example with trace and queue links, done-when, suggested
   approaches, open questions) and wait for my go-ahead.

## 5. Notebook entry

Only when I ask. Datadog notebook cells are replaced whole. Re-read the
notebook, put the new entry at the top of the Shift log cell, keep every older
entry byte for byte, and show me the diff before saving.

## Chat summary

End with:
- the number of alerts by group
- the `@reporting-oncall` threads in #eng-app-performance-alerts, flagging any
  still waiting on us
- the top two or three dashboard focus items
- the two trace picks
- the reminders: send the picks to the review queue, and post the notebook
  link in the alerts channel

# Input: responded.graphql result. Arg: $me.
# Output: one object per PR with a bucket and the evidence behind it.
def human: select(.author.login | test("\\[bot\\]$|^(greptile-apps|github-actions|semgrep|datadog-vantainc|developer-experience-(ci-cd|pr)-app|localization-ci-cd-app|vanta-machine-account)$") | not);

.data.search.nodes[]
| . as $pr
| ($pr.reviews.nodes | max_by(.submittedAt)) as $mine
| ($pr.reviews.nodes | map(select(.state != "COMMENTED" and .state != "DISMISSED")) | max_by(.submittedAt)) as $myVerdict
| ($pr.timelineItems.nodes | map(select(.requestedReviewer.login == $me) | .createdAt) | max) as $reReq
| ($pr.commits.nodes[0].commit.committedDate) as $lastCommit
| ($pr.reviewThreads.nodes
    | map(select((.comments.nodes[0].author.login) == $me))
    | map({path, isResolved, isOutdated, url: .comments.nodes[0].url,
           last: (.comments.nodes | last),
           myLast: (.comments.nodes | map(select(.author.login == $me)) | last | .createdAt)})) as $myThreads
| ($myThreads | map(select(.isResolved | not))) as $open
| ($open | map(select(.last.author.login != $me and .last.createdAt > .myLast))) as $repliedToMe
| ($open | map(select(.last.author.login == $me))) as $ballInTheirCourt
| ($pr.comments.nodes | map(human) | map(select(.author.login != $me and (.body | test("@" + $me)))) | map(select(.createdAt > ($mine.submittedAt // "0")))) as $mentions
| {
    number: $pr.number, title: $pr.title, url: $pr.url, author: $pr.author.login, isDraft: $pr.isDraft,
    reviewDecision: $pr.reviewDecision, mergeState: $pr.mergeStateStatus,
    myState: ($myVerdict.state // $mine.state), myAt: ($mine.submittedAt),
    stillRequested: ([$pr.reviewRequests.nodes[].requestedReviewer.login] | index($me) != null),
    reRequestedAt: $reReq,
    pushedSinceMyReview: (($lastCommit // "0") > ($mine.submittedAt // "0")),
    otherApprovals: [$pr.latestReviews.nodes[] | select(.state == "APPROVED" and .author.login != $me) | .author.login],
    openThreads: ($open | length),
    repliedToMe: [$repliedToMe[] | {path, by: .last.author.login, at: .last.createdAt, url: .last.url, body: (.last.body[0:160])}],
    waitingOnAuthor: [$ballInTheirCourt[] | {path, url}],
    mentions: [$mentions[] | {by: .author.login, at: .createdAt, url, body: (.body[0:160])}],
    bucket: (
      if $pr.isDraft then "draft"
      elif ($reReq != null and $reReq > ($mine.submittedAt // "0")) then "waiting-on-me:re-requested"
      elif ($repliedToMe | length) > 0 or ($mentions | length) > 0 then "waiting-on-me:replied"
      elif (($myVerdict.state // "") == "CHANGES_REQUESTED") and (($lastCommit // "0") > $mine.submittedAt) then "waiting-on-me:pushed-after-changes-requested"
      elif (($myVerdict.state // "") == "APPROVED") then "approved-unmerged"
      elif ($ballInTheirCourt | length) > 0 then "waiting-on-author"
      else "quiet" end)
  }

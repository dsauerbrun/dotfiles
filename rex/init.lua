-- Rex's session restore resumes Claude Code through its built-in rule. This
-- Rex build has no built-in rule for pi, which reports `pi --session <uuid>`
-- itself, so trust that here (the rule Rex's docs list as built in).
rex.set("resume.trust.pi", {
  command = { "pi", "--session", rex.match.uuid },
})

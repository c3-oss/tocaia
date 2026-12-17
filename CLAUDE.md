# Claude Code notes

Read `INTENT.md` for product direction, scope, and trade-offs — it is the
gate every substantial proposal passes through. See `AGENTS.md` for
canonical repository guidance. Commands, layout, architecture rules,
live-vs-stub behavior, MCP constraints, comments policy, and documentation
expectations all live there.

For deeper AI-agent orientation, specialist-agent routing, project skills,
and task prompts, read `docs/agents.md`.

## Comments policy (quick reference)

Default to **no comments**. Add one only when the *why* is non-obvious — a
platform/API quirk, a subtle invariant the types don't express, a
non-obvious algorithmic or ordering choice. Never restate what the code
does; never reference past PRs, issues, or specific callers. One short
line max. Docstrings follow the same rule. Record decisions in markdown,
not code. Markdown docs state what *is*, in the present tense — not what
*was*. See `AGENTS.md § Comments` and `§ Documentation expectations` for
the full rule.

This file exists so Claude Code agents land on a familiar pointer. Do not
duplicate content from `INTENT.md` or `AGENTS.md` here beyond what's
above.

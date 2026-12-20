# Architecture decisions

Why the template works the way it does. One decision per file; a changed decision gets a new record that supersedes the old one.

- [0001](0001-what-loads-into-context.md) — context loads through Claude Code's own mechanisms, in four tiers
- [0002](0002-rules-enforced-by-code.md) — rules whose miss is irreversible, silent or takes the user's decision are enforced by code
- [0003](0003-ask-before-publishing-or-discarding.md) — the assistant asks before it commits, publishes or discards work

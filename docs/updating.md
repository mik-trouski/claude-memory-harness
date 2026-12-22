# Updating

There is no update script. The harness comes from the template through git; your files are never touched — [what's yours, what's the harness](../README.md#whats-yours-whats-the-harness).

Commit or stash first: restoring overwrites uncommitted changes in the paths below. Personal permissions belong in `.claude/settings.local.json`, not `settings.json`.

Once, add the template as a remote:
```bash
git remote add upstream https://github.com/mik-trouski/claude-memory-harness.git
```
For each release:
```bash
git fetch upstream --tags
git show <tag>:CHANGELOG.md
git restore --source=<tag> --staged --worktree -- .claude/rules/harness.md .claude/hooks .claude/skills/onboard .claude/skills/session-save .claude/settings.json scripts tests docs
git diff --cached
```
`<tag>` is the release you're updating to, e.g. `v1.1.0`. Read its changelog before you restore — the second command shows it; the copy in your folder isn't updated. The changelog lists what each release changed, any new path to add to `git restore`, and what to edit in your own files when a format changes — a column in `cos/loops.md`, a field in notes. Then review the diff, commit, and start a new Claude Code session.

- **Paths are exact for a reason:** restoring a path drops what the template doesn't have there. Your own skills under `.claude/skills/<name>` stay. Keep your own files out of `scripts/`, `tests/` and `docs/`, and your own hooks outside `.claude/hooks/`, registered in `.claude/settings.local.json`; your rules go in `CLAUDE.md`.
- **Not `git merge`:** a repository made with "Use this template" shares no history with the template.
- **Without git** (a zip): download the new release and replace the same paths — delete yours, then copy.

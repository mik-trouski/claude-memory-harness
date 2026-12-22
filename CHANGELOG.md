# Changelog

Each release is a git tag. Its entry says what changed, any new path to add to the update command, and, when a release changes the format of your own files, what to edit.

## v1.0.1 — 2026-12-22

Two fixes in the index rebuild, both about losing your text. No new paths, nothing to edit in your files.

- **A lost marker in `memory/MEMORY.md`.** When the `AUTO:END` line was gone, the rebuild dropped what you had written below it. Now a rebuild that finds a marker missing keeps the previous file whole as `memory/MEMORY.md.before-repair` and reports an error until you delete it.
- **Your file under the name of a generated hub**, such as `memory/hub-feedback.md`, was silently overwritten or deleted. Now it is left alone and reported: rename it.

## v1.0.0 — 2026-12-22

First public release.

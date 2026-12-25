# Draft a concise conventional commit message from staged/working changes

Inspect the repository state with `git_inspect` (`status` and `diff`, using `staged=true` if staged changes exist).

Extra context or scope hint: $ARGUMENTS

Output a concise Conventional Commits message:
- Subject line `<= 72` characters (`type(scope): summary`).
- Short bulleted body listing only verified behavioral changes and tests run.
- Do not modify files or run commands that alter repository state.

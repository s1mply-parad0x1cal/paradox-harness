# Working on pdxh

Ask the user for approval before starting any inference run. This includes
local smoke tests and verifier calls. Keep automated tests offline.

## Build and verification

- Keep one root `package.blood` and internal modules under `src/`. Put unit
  tests in sibling `*_tests.blood` or `*_spec.blood` files.
- Use the pinned Blood release. See README.md for local setup. Check the
  release's `share/skill/SKILL.md`, `blood guide list`, `blood guide packages`
  and `blood show --sig` before relying on pre-alpha syntax or APIs.
- Work one gate at a time. Run `blood check` and `blood test`, check the
  executed and refused counts, and report results before advancing.
  Run `blood lint` and build the executable before handoff.

## Boundaries for future gates

- Keep policy, parsing and state transitions pure. Declare effects in
  `needs` and wire providers at the roots. Keep POSIX FFI confined to
  `src/ffi/posix.blood`. No unsafe code in core logic or tools.
- Use `std.SecureMap` for external keys. Prefer first-party packages.
  Limit engine transport to loopback HTTP or a local Unix socket.
- Freeze Zone 0 once per session. Append skill bodies and nested instructions
  to the trajectory. Keep reasoning separate from assistant content.
- Route every tool through `pre_execute` and `post_execute`. Fail closed on
  unanswered approvals. Save pre-images before disk mutations and require
  matching successful receipts for completion claims.
- Keep caches, ledgers, scratch logs and local toolchains out of Git.

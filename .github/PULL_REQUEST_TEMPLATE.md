## Summary

- Specification / Bug Issue: `#`
- Behavioral & contract changes:

## Scope, Architecture & Test Delta

- [ ] Fits [ROADMAP.md](ROADMAP.md) scope (no Explicit Non-Goals crossed)
- [ ] Frozen Zone 0 (`Context.prefix` / `Context.tools`) never mutates mid-session
- [ ] Security & VFS boundaries preserved (`127.0.0.1` `http.TlsNone`, `openat2` VFS, fail-closed sandbox/approvals, no `allow_ffi` outside `src/ffi/`)
- [ ] `.pdxh/ledger.db` schema untouched or migrated additively inside `BEGIN IMMEDIATE`
- [ ] Production `src/**/*.blood` changes include `*_tests.blood` / `*_spec.blood` / `tests/*.blood` coverage (or explicit `[no-test-delta: <reason>]` commit justification)
- [ ] Zero personal `/home/<user>` paths, workstation hostnames, or private model aliases in diff

## Hybrid AI-Only Provenance Trailers (Required on Every Non-Merge Commit)

- `Agent-Harness`: *(one of `pdxh`, `antigravity`, `codex-cli`, `pi`, `hermes`, `opencode`, optional `/<version>`)*
- `Agent-Model`: *(exact model identifier)*
- `Human-Spec-Author`: *(Name `<email>`)*
- `Verification-Receipt`: *(summary of passing offline local CI gate)*
- `Signed-off-by`: *(Name `<email>` — Inbound=Outbound MIT + DCO v1.1 attestation)*
- For `pdxh`, submit one final commit on the current base with the `Attestation-Digest` trailer and [matching manifest](CONTRIBUTING.md#self-hosted-commits). Regenerate after rebasing. Preserve all six trailers in the squash. Keep raw ledgers and event streams private.

## Local Verification Receipts (Blood `0.0.29`, 100% Offline)

- [ ] `./scripts/check-pins-and-provenance.sh --pins --self-test`
- [ ] `./scripts/check-pins-and-provenance.sh --provenance --base origin/main --head HEAD`
- [ ] `./scripts/ci_local.sh --docker` (or `./scripts/ci_local.sh --native` when Docker is unavailable) -> `0` test failures, `0` lint findings, `libc.so.6` + `libm.so.6` only

<details>
<summary>Paste local CI & provenance receipt</summary>

```text
# Output from ./scripts/ci_local.sh and ./scripts/check-pins-and-provenance.sh --provenance
```

</details>

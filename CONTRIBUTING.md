# Contributing to `paradox-harness` (`pdxh`)

`paradox-harness` (`pdxh`) enforces strict kernel-sandbox, pinned-VFS, transactional SQLite WAL, and
offline verification boundaries in [Blood `0.0.26`](https://github.com/anomalyco/blood/releases/tag/v0.0.26).
Every contribution follows our **Hybrid AI-Only Contribution Policy** and automated provenance gates.

---

## 1. Scope & Specification-First Policy

- **Specification-First Intake:** Open or reference a tracked Specification Proposal
  ([`.github/ISSUE_TEMPLATE/spec_proposal.yml`](.github/ISSUE_TEMPLATE/spec_proposal.yml)) or Bug
  Report ([`.github/ISSUE_TEMPLATE/bug_report.yml`](.github/ISSUE_TEMPLATE/bug_report.yml)) before
  changing CLI subcommands/flags, model tools, `config.toml` keys, `.pdxh/ledger.db` schema columns,
  or `.pdxh/approve.sock` / NDJSON protocols.
- **Explicit Non-Goals:** Review [ROADMAP.md](ROADMAP.md) (no cloud OAuth/telemetry, no direct
  public-internet HTTPS via unaudited `pkg/tls`, no embedded JS/Python runtimes or extra dynamic C
  libraries beyond `libc.so.6` and `libm.so.6`, and no unsandboxed host-shell fallback).
- **Security Vulnerabilities:** Follow [SECURITY.md](SECURITY.md) (GitHub Private Vulnerability
  Reporting) instead of opening public issues.

---

## 2. Inbound=Outbound MIT License & DCO v1.1 Attestation

All specifications, patches, tests, and documentation are submitted under the repository's **MIT
License** ([LICENSE](LICENSE)) (inbound=outbound MIT) and must carry a **Developer Certificate of
Origin (DCO) v1.1** `Signed-off-by: Name <email>` trailer certifying that the human author has the
legal right to submit the work under MIT and that no unattributed or copyleft-incompatible material
is included.

---

## 3. Hybrid AI-Only Contribution Policy

### A. 100% Agent-Authored Code & Tests from Human Specifications
All production Blood code, unit/integration tests, `pkg/verify` finite-state proofs, and build/CI
scripts in `paradox-harness` are authored and verified by coding agents executing against explicit
human specifications, threat-model constraints, and deterministic acceptance checks.

### B. `Human-Spec-Author` Copyright & Provenance Trailers
The human specification author retains engineering accountability for problem framing, security
invariants, diff inspection, and local CI execution. Every non-merge commit **must** carry all five
trailers (enforced in CI by `scripts/check-pins-and-provenance.sh --provenance`):

```text
Agent-Harness: pdxh/0.9.5
Agent-Model: <exact-model-id>
Human-Spec-Author: Jane Doe <jane@example.com>
Verification-Receipt: ci_local.sh PASS (native/docker, 0 lint, libc+libm)
Signed-off-by: Jane Doe <jane@example.com>
```

### C. Approved Multi-Harness Roster
`Agent-Harness:` must match one of the approved harnesses (with optional `/<version>` suffix):
- `pdxh` (self-hosted `paradox-harness`)
- `antigravity`
- `codex-cli`
- `pi`
- `hermes`
- `opencode`

### D. Mandatory Test / Formal Proof Delta
Any PR or commit range modifying production `src/**/*.blood` (excluding `*_tests.blood` and
`*_spec.blood`) must also add or update at least one `*_tests.blood`, `*_spec.blood`, or
`tests/*.blood` verification file—or include an explicit `[no-test-delta: <reason>]` justification
in a commit message (reserved for `///` contract docstrings or non-behavioral signature cleanups).

### E. Tier-1 External Spec-Issue Intake (No Unsolicited External Code PRs)
To preserve deterministic provenance, sandbox invariants, and Blood `0.0.26` store hygiene,
**unsolicited external code pull requests are never merged directly** and are automatically closed
by [`.github/workflows/external-pr-gate.yml`](.github/workflows/external-pr-gate.yml) without
executing untrusted code.

External contributors participate through **Tier-1 Spec-Issue Intake**:
1. Open a **Specification Proposal** or **Bug Report** detailing the contract, edge cases, security
   impact, and offline verification criteria (including minimal `.sse` replay fixtures when helpful).
2. Once maintainers approve the specification, an approved agent harness implements and verifies the
   change cleanly and credits the external contributor in `Human-Spec-Author:`.

---

## 4. Toolchain, Architecture Rules & Local CI Verification

Do not duplicate ad-hoc build steps or skip binary rebuilds before native subprocess tests:
- **Operational Invariants & Blood `0.0.26` Idioms:** Follow [AGENTS.md](AGENTS.md),
  [src/ffi/AGENTS.md](src/ffi/AGENTS.md), and [docs/blood-cheatsheet.md](docs/blood-cheatsheet.md).
- **Single-Command Local CI Gate (Required Before Push/PR):**
  ```sh
  ./scripts/ci_local.sh --docker   # Exact Ubuntu 24.04 container parity (recommended)
  ./scripts/ci_local.sh --native   # Host toolchain parity when Docker is unavailable
  ./scripts/check-pins-and-provenance.sh --provenance --base origin/main --head HEAD
  ```
- **Sanitization Hygiene:** Keep all files and commit messages free of personal `/home/<user>` paths,
  workstation hostnames, private model aliases, and build artifacts (`.toolchain/`, `.pdxh/`,
  `dist/`, `./pdxh`, `*.db*`).

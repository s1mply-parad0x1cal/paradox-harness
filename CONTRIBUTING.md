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
Agent-Harness: codex-cli
Agent-Model: <exact-model-id>
Human-Spec-Author: Jane Doe <jane@example.com>
Verification-Receipt: ci_local.sh PASS (native/docker, 0 lint, libc+libm)
Signed-off-by: Jane Doe <jane@example.com>
```

#### Self-hosted commits

This repository squash-merges PRs. A PR containing work authored with `Agent-Harness: pdxh`
(including a version suffix) must present **one final commit directly on the current base**,
one `Attestation-Digest` trailer and one matching first-party manifest. Consolidate any
intermediate commits before generating evidence. Remove superseded manifests from the
proposed change and leave existing history under `attestations/` intact. Build
`./pdxh` before checking provenance. In a standalone checkout, finish the edits and record a
successful `bash scripts/check-pins-and-provenance.sh --pins` shell check after
the final mutation. Run any additional checks appropriate to the change. Close
the session, then generate the manifest
**before** adding its file to the commit.

```sh
proof=.pdxh/exports/change.json
required='bash scripts/check-pins-and-provenance.sh --pins'
trailer=$(./pdxh attest-pr --base HEAD --require-check "$required" --out "$proof") || exit 1
digest=${trailer#Attestation-Digest: }
./pdxh attest-pr --verify "$proof" --require-check "$required" || exit 1
printf '%s\n' "$trailer"
mkdir -p attestations
cp -n "$proof" "attestations/$digest.json"
git add -- "attestations/$digest.json"
```

Review the manifest for sensitive paths and session identifiers. Stage the exact attested
changes alongside it and include the printed trailer with the five above in the signed-off
commit. CI reads the manifest from that commit and compares the parent and commit in Git.
The provenance gate independently requires the exact command
`bash scripts/check-pins-and-provenance.sh --pins` in the v2 manifest and a
successful receipt after the final mutation. Include additional `--require-check`
arguments during generation and verification for relevant checks. Reviewers
must supply at least one independently selected command for v2 verification.
The manifest may contain additional checks. Reviewers should assess coverage. Interactive model verdicts
cannot satisfy this requirement. Historical v1 manifests are for integrity review
only and cannot satisfy the gate.

The only excluded path is that newly added regular, non-executable, byte-exact manifest.
Generate the pre-commit `WORKTREE` manifest as shown above so a squash can change the commit
ID. Regenerate after any change to the base or files. Never submit the ledger or raw events.

When merging, maintainers must copy all six trailers unchanged into the squash message.
CI validates each message independently. It checks the PR before merge and rechecks the actual
commit on each push to `main`. To reproduce the latter check in a standalone checkout,
run `./scripts/check-pins-and-provenance.sh --provenance --base HEAD^ --head HEAD` after
building. Maintainers must confirm the post-merge check passed before releasing.

For a detached local check of a single commit, pass `--attestation FILE` to
`scripts/check-pins-and-provenance.sh --provenance --base HEAD^ --head HEAD`. CI still
requires the committed file for self-hosted changes. Other harnesses retain the five-trailer
policy. Optional digest trailers are syntax checked. A detached manifest from
another harness must satisfy the same v2 pins requirement. See [the CLI reference](docs/reference.md#offline-change-attestation)
for session selection, historical NDJSON, receipt freshness and the limits of offline verification.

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
by [`.github/workflows/external-pr-gate.yml`](.github/workflows/external-pr-gate.yml).
Keep GitHub Actions fork approval set to **all external contributors**. Do not approve
unsolicited fork runs. The CI job separately checks owner, member or collaborator status
before checkout. The intake workflow only uses PR metadata and never checks out PR code.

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

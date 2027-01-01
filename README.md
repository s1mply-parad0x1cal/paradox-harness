# `paradox-harness` (`pdxh`)

`pdxh` is a local-first, kernel-sandboxed coding agent harness written in
[Blood `0.0.29`](https://github.com/anomalyco/blood/releases/tag/v0.0.29) for `paradox-engine` and
OpenAI-compatible `127.0.0.1` streaming inference servers (`llama-server`, `llama-swap`, `vLLM`,
`SGLang`, `Ollama`).

It compiles to a single Linux x86-64 executable linking dynamically **only** against `libc.so.6`
and `libm.so.6`—embedding its own SQLite WAL ledger (`bsqlite`), terminal UI, unified diff engine,
pinned `openat2` VFS, and unprivileged Linux namespace + BPF `seccomp` sandbox without external
container runtimes, Python wrappers, or `libseccomp`.

<p align="center">
  <img src="docs/assets/tui-preview.svg" alt="pdxh interactive TUI preview showing collapsible reasoning, BLAKE3 unified diff approval gate, verified receipts, and telemetry status bar" width="960" />
</p>

## Installation

### Prebuilt Linux x86-64 Release (`install.sh`)

`scripts/install.sh` verifies `SHA256SUMS.txt` before extraction, installs `pdxh` atomically into
`~/.local/bin` (with docs and starter prompt templates in `${XDG_DATA_HOME:-~/.local/share}/pdxh`),
never touches shell rc files, and runs `pdxh doctor`:

```sh
./scripts/install.sh                                       # Install or upgrade latest release
./scripts/install.sh --version v1.1.1 --prefix ~/.local/bin
./scripts/install.sh --from-dist ./dist                    # Offline install from local tarball
./scripts/install.sh --uninstall
```

Re-run `scripts/install.sh` at any time for an atomic in-place upgrade; existing workspace
`.pdxh/ledger.db` SQLite databases migrate additively inside `BEGIN IMMEDIATE` on open.

### Arch Linux (`PKGBUILD`)

Installs `/usr/bin/pdxh`, `/usr/share/pdxh/templates/...`, `/usr/share/doc/pdxh/...`, and
`/usr/share/licenses/pdxh/LICENSE` (`depends=('glibc')` only):

```sh
cd packaging/arch && makepkg -si
```

### Source Build (Pinned Blood `0.0.29`)

Requires Linux x86-64 (`kernel >= 5.9`), `clang`, `lld`, `readelf`, `curl`, `tar`, `sha256sum`, and `git`:

```sh
./scripts/bootstrap-toolchain.sh
export PATH="$PWD/.toolchain:$PATH" BLOOD_CC="$(command -v clang)"
blood pkg fetch
BLOOD_CPU=generic blood build -o ./pdxh
./pdxh doctor
```

To build a verified release tarball (`dist/pdxh-<version>-linux-x86_64.tar.gz` + `SHA256SUMS.txt`),
run `./scripts/package-release.sh --version v1.1.1`.

> **Ubuntu 24.04+ / Hardened Debian:** If `pdxh doctor` reports `EPERM`/`EACCES` on `sandbox.userns`
> (`kernel.apparmor_restrict_unprivileged_userns=1`), grant `userns,` via a local AppArmor profile
> for `pdxh` or see [docs/reference.md](docs/reference.md#kernel-prerequisites--pdxh-doctor).

## 5-Command Quickstart

```sh
./pdxh doctor                                           # Verify VFS, namespaces, seccomp, WAL & loopback
./pdxh                                                  # Discover 127.0.0.1 models & launch full-screen TUI
./pdxh read local-coder "Audit error handling in src/"  # Tier 1 read-only turn (in-memory DB, zero disk spill)
./pdxh run local-coder "Fix failing unit test"          # Tier 2 turn with BLAKE3-stamped diff & shell approval
./pdxh replay fixtures/inspect.sse                      # Tier 0 deterministic offline SSE simulation
```

Run `./pdxh --help` (or `/help` inside TUI / `--plain` chat) for all modes, flags, and slash commands:

| Tier | Modes | Summary |
| --- | --- | --- |
| Tier 0 | `replay` | Pure in-memory SSE simulation (`MemFs`/`SimFs`); shell and Git disabled |
| Tier 1 | `read` | Read-only tools (`fs_read`, `code_search`, `git_inspect`); zero disk spill |
| Tier 2 | `chat`, `run`, `dry`, `socket`, `headless` | Explicit TTY / `.pdxh/approve.sock` approval (or fail-closed `headless`) |
| Tier 3 | `host` | Auto-approves workspace writes & sandboxed `shell_exec` (`__sandbox_init` active) |

## Machine-readable answers

For single-turn automation, `--require-output hex:12` accepts exactly 12 hex
digits. Other [output contracts](docs/reference.md#final-answer-validation)
cover integers, JSON objects, exact literals and enumerated choices. A mismatch
withholds the answer and exits 6 without another model call. Combine the flag
with `--verify` and explicit receipt requirements to check the work. Wait for
final success before consuming the answer.

## Release qualification guidance

For general use, choose Qwen3.5 9B for both roles with `--think off`. For
supervised tasks with explicit checks, the 2B verifier can be paired with
Qwen3.5 9B, Qwen3.5 27B or Gemma 4 12B IT with thinking off. Keep the
9B → 2B default and verifier-only thinking profiles out of release decisions.

These recommendations cover a limited sample on the prior candidate. Model
selection and tool permissions remain independent. See the
[qualification guidance](docs/reference.md#release-qualification-guidance)
for evidence, review requirements and limits.

## Architecture Overview

<p align="center">
  <img src="docs/assets/architecture.svg" alt="pdxh three-pillar architecture diagram: 3-Zone KV Prefix Pipeline, Transactional Workspace VFS, and Native Kernel Sandbox Isolation" width="100%" />
</p>

- **3-Zone KV-Prefix Pipeline:** Freezes system instructions, startup docs, skill summaries, and
  tool schemas in Zone 0 across 100+ turns, compactions, `/verify`, and live `/model` switches while
  projecting non-destructive Zone 1 compactions and stripping ephemeral Zone 2 `<think>` traces.
- **Transactional Pinned VFS & SQLite WAL:** Traverses workspace files via
  `openat2(RESOLVE_BENEATH | RESOLVE_NO_SYMLINKS)`, requires whole-file BLAKE3 edit stamps, journals
  full `PENDING` pre-images in `.pdxh/ledger.db` (`synchronous=FULL`), and synchronizes `/undo` and
  multi-turn `/rewind` with disk state.
- **Zero-Dependency Kernel Sandbox & Split Verifier:** Runs `shell_exec` and `!cmd` inside private
  `user`/`mount`/`pid`/`net`/`ipc`/`uts` namespaces with secret masks and x86-64 `seccomp`-BPF,
  isolates `git_inspect` inside read-only `__git_sandbox`, and routes tool-free receipt verification
  to `PDXH_VERIFIER_PORT` / `PDXH_VERIFIER_MODEL`. Offline change attestations
  require fresh, operator-selected shell check receipts.

## Documentation & Governance

- [docs/architecture.md](docs/architecture.md) — 3-Zone context pipeline, `openat2` VFS, SQLite WAL mutation ledger, kernel sandbox, and split verifier design.
- [docs/reference.md](docs/reference.md) — Complete CLI modes/flags, `--json` exit codes, 30+ slash commands, TUI keybindings, `config.toml` & workspace trust, environment variables, and `.pdxh/approve.sock` protocol.
- [ROADMAP.md](ROADMAP.md) — Shipped architecture baseline, `v1.0.0` stabilization gate, post-`1.0` horizon, and explicit non-goals.
- [SECURITY.md](SECURITY.md) — Threat model, defense-in-depth controls, residual POSIX boundaries, and private vulnerability reporting.
- [CONTRIBUTING.md](CONTRIBUTING.md) — Hybrid AI-only contribution policy, Tier-1 specification intake, provenance trailers, and local CI gates.
- [CHANGELOG.md](CHANGELOG.md) — Release history and upgrade notes.
- [LICENSE](LICENSE) & [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md) — MIT license and third-party notices.

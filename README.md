# `paradox-harness` (`pdxh`)

`pdxh` is a local-first, kernel-sandboxed coding agent harness written in
[Blood `0.0.24`](https://github.com/anomalyco/blood/releases/tag/v0.0.24) for `paradox-engine` and
OpenAI-compatible `127.0.0.1` streaming inference servers (`llama-server`, `llama-swap`, `vLLM`,
`SGLang`, `Ollama`).

It compiles to a single Linux x86-64 executable linking dynamically **only** against `libc.so.6`
and `libm.so.6`—embedding its own SQLite WAL engine (`bsqlite`), terminal UI, unified diff engine,
Pinned `openat2` VFS, and unprivileged Linux namespace + BPF `seccomp` sandbox without external
container runtimes, Python wrappers, or `libseccomp`.

<p align="center">
  <img src="docs/assets/tui-preview.svg" alt="pdxh interactive TUI preview showing collapsible reasoning, BLAKE3 unified diff approval gate, verified receipts, and telemetry status bar" width="960" />
</p>

---

## 1. Install, Upgrade & Kernel Verification

### A. Prebuilt Linux x86-64 Release Binary (No Blood or Clang Required)

Download `scripts/install.sh` (or run it from a release checkout). The installer verifies
`SHA256SUMS.txt` **before** unpacking, installs `pdxh` atomically into `~/.local/bin` (and starter
templates into `${XDG_DATA_HOME:-~/.local/share}/pdxh`), never modifies `~/.bashrc` or `~/.zshrc`,
and runs `pdxh doctor`:

```sh
# Install latest release into ~/.local/bin
./scripts/install.sh

# Pin a specific release tag or custom prefix
./scripts/install.sh --version v0.9.3 --prefix "$HOME/.local/bin"

# Install offline from a local dist/ folder produced by scripts/package-release.sh
./scripts/install.sh --from-dist ./dist

# Uninstall binary and starter template directory
./scripts/install.sh --uninstall
```

**Upgrading:** Re-run `scripts/install.sh` at any time to perform an atomic in-place binary
upgrade. Existing workspace `.pdxh/ledger.db` databases migrate additively inside a `BEGIN IMMEDIATE`
transaction when opened by a newer release.

### B. Reproducible Source Build (Pinned Blood `0.0.24`)

Requires Linux x86-64, Clang/LLD (`clang`), `curl`, `tar`, `sha256sum`, and `git` for package fetching.

Blood 0.0.24 stores packages and compiler artifacts outside the checkout. If you followed the
previous build instructions, unset the checkout-local `XDG_CACHE_HOME` before building. Use the
default user cache or point `BLOOD_CACHE_DIR` at an external directory. Run `blood pkg fetch`
once to populate the new cache. The old `.blood/` directory is ignored.

```sh
./scripts/bootstrap-toolchain.sh
export PATH="$PWD/.toolchain:$PATH"
export BLOOD_CC="$(command -v clang)"

blood pkg fetch
BLOOD_CPU=generic blood check
BLOOD_CPU=generic blood build -o ./pdxh
blood test --engine native
blood lint src tests
./pdxh doctor
./pdxh replay fixtures/inspect.sse
```

To build a distributable release tarball (`dist/pdxh-<version>-linux-x86_64.tar.gz` +
`dist/SHA256SUMS.txt`) after running all verification gates and ELF `NEEDED` checks:

```sh
./scripts/package-release.sh --version v0.9.3
```

### C. Arch Linux Local Package (`PKGBUILD`)

On Arch Linux, build and install `pdxh` cleanly via [packaging/arch/PKGBUILD](packaging/arch/PKGBUILD)
(installs `/usr/bin/pdxh`, `/usr/share/pdxh/templates/...`, and `/usr/share/licenses/pdxh/LICENSE`
with `depends=('glibc')` only):

```sh
cd packaging/arch
makepkg -si
```

### D. Kernel Prerequisites & `pdxh doctor`

Run `./pdxh doctor [--json] [--require-engine]` (or `/doctor` in chat) to verify host readiness in
under 50 ms:

- **Linux x86-64 `>= 5.9`** with merged `/usr`, `procfs`, `tmpfs`, `openat2`, `renameat2`,
  `pidfd_open`, `close_range`, `flock`, `F_SETLEASE` (optional; falls back to `statx` + BLAKE3
  comparison), unprivileged user namespaces (`CLONE_NEWUSER`), OverlayFS `userxattr` (optional;
  falls back to sealed `memfd` copies), and BPF `seccomp`.
- **Ubuntu 24.04+ / Debian AppArmor Note:** Ubuntu 24.04 restricts unprivileged user namespaces by
  default (`kernel.apparmor_restrict_unprivileged_userns=1`), causing `sandbox.userns` in
  `pdxh doctor` to report `EPERM`/`EACCES`. Either install a local AppArmor profile granting
  `userns,` to `/home/*/.local/bin/pdxh` (recommended) or adjust
  `sudo sysctl -w kernel.apparmor_restrict_unprivileged_userns=0` (and
  `kernel.unprivileged_userns_clone=1` on hardened Debian kernels).

---

## 2. Architecture & Safety Guarantees

<p align="center">
  <img src="docs/assets/architecture.svg" alt="pdxh three-pillar architecture diagram: 3-Zone KV Prefix Pipeline, Transactional Workspace VFS, and Native Kernel Sandbox Isolation" width="100%" />
</p>

### Three-Zone KV-Prefix Context Layout
- **Zone 0 (Frozen Prefix):** Assembled once per session from the built-in runtime prompt, optional
  scrubbed workspace `SOUL.md`, `USER.md`, `AGENTS.md`, the first 150 lines of `MEMORY.md`, pinned
  `skills/*/SKILL.md` YAML summaries, and the 7 JSON tool schemas (`fs_read`, `fs_edit`,
  `fs_write`, `code_search`, `git_inspect`, `shell_exec`, `harness_ctl`). Zone 0 never mutates across
  100+ turns, compactions, `/verify` calls, or live `/model <id>` switches, maximizing worker KV
  prefix reuse.
- **Zone 1 (Durable Trajectory & Non-Destructive Projections):** Append-only user/assistant/tool
  turns, on-demand skill bodies, subtree `subdir/AGENTS.md` attachments, staged `!<cmd>` checks,
  and `[rewind summary]` blocks. Automatic and manual `/compact` create BLAKE3-verified projection
  checkpoints that replace older eligible status-`0` tool outputs with compact markers (preserving
  file stamps and call/result pairing) without mutating the durable transcript in SQLite.
- **Zone 2 (Ephemeral Stream & Dynamic Generation Reserve):** `<think>` / `reasoning_content` is
  streamed live to the TUI preview (`Ctrl+O`) or `PDXH_VERBOSE=1` stderr and stripped from
  subsequent requests. Dynamic generation budgeting shrinks `max_tokens` to fit the pressure
  ceiling (`PDXH_CONTEXT_PRESSURE`, default `70,85,95`) while reserving follow-up headroom.

### Transactional Pinned VFS, SQLite WAL & Synchronized `/rewind`
- All workspace opens traverse from a pinned directory descriptor via
  `openat2(RESOLVE_BENEATH | RESOLVE_NO_SYMLINKS)`, refusing symlinks, mount crossings, special
  files, and hard-linked regular files (`st_nlink != 1`).
- `fs_edit` requires the latest whole-file BLAKE3 stamp (`b3-...`) observed by the current session.
  Replacements stage into mode-`0600` `.pdxh/stage/` descriptors, `fsync`, verify `F_SETLEASE` /
  `statx` + byte identity, publish atomically (`RENAME_NOREPLACE` for new files), and `fsync`
  parent directories under `.pdxh/workspace.lock`.
- Every mutation or reversal journals a `PENDING` intent in `.pdxh/ledger.db` (SQLite WAL,
  `synchronous=FULL`) with full pre-images before touching disk. Startup reconciles interrupted
  intents against live bytes; `/undo` reverses individual turns; `/rewind <turn> [--note "..."]`
  validates and reverses all post-`<turn>` committed file edits before forking at `<turn>` so disk
  state and conversation history cannot drift apart.

### Zero-Dependency Kernel Sandbox & Self-Hosting Build Cache
- Every `shell_exec` and operator `!cmd` / `!!cmd` runs inside a fresh `pdxh __sandbox_init`
  process with private `user`, `mount`, `pid`, `net`, `ipc`, and `uts` namespaces, UID/GID `1000`
  mapping, `pivot_root`, read-only `/usr`, OverlayFS `userxattr` (or sealed `memfd` fallback),
  `0000` masks over `.pdxh*`, `.git`, `.env*`, `.ssh`, `.aws`, `.codex`, `.agents`,
  `.gitattributes`, `.gitmodules`, and credential files, `close_range(3, ~0U, 0)`,
  `PR_SET_PDEATHSIG(SIGKILL)` + monotonic `pidfd` deadline supervision, `rlimit` profiles
  (`build` default vs `strict`), and a native x86-64 BPF `seccomp` allowlist blocking sockets,
  mounts, namespace syscalls, `ptrace`, and `ioctl`.
- `git_inspect` runs `/usr/bin/git` directly via `execve` inside `__git_sandbox` (read-only mount,
  network, and PID namespaces) with hooks, external diffs, textconv, fsmonitor, credential helpers,
  and all network protocols disabled, keeping `.git` completely inaccessible to `shell_exec` and
  file tools.
- Disk-backed `shell_exec` runs mount an isolated `0700` `.pdxh/build-cache/{xdg,target}`
  (`PDXH_BUILD_CACHE=on|off`, `PDXH_CACHE_MAX_MIB=2048` quota) while keeping `/work/.pdxh` masked
  `0000`, and expose `<workspace>/.toolchain` read-only (`MS_RDONLY | MS_NOSUID | MS_NODEV`) when
  present so `pdxh` can self-host compiler checks inside the sandbox without allowing `.toolchain`
  edits. Blood writes to `/cache/xdg/blood` inside the sandbox, backed by
  `.pdxh/build-cache/xdg/blood`. The workspace's `.blood/` stays masked. `pdxh cache clean`
  also removes the legacy `.pdxh/build-cache/blood` directory.

### Split Verifier & Model-Checked Authorization
- Finite authorization and compaction invariants are exhaustively model-checked offline with
  `pkg/verify` (`src/gate/model_spec.blood`, `src/control/compact_spec.blood`).
- `/verify` and `harness_ctl(verify_subagent)` evaluate only scrubbed status-`0` SQLite receipts in
  a tool-free request, routing to `PDXH_VERIFIER_PORT` / `PDXH_VERIFIER_MODEL` when configured so
  verification never evicts the primary coding model's KV cache or overwrites its `u.prompt` budget
  anchor.

### Loopback Transport & Residual POSIX Boundaries
- Inference connects **only** to `http://127.0.0.1:<port>/v1/...` with `http.LiteralLookup`, no
  redirects, and `http.TlsNone` (Blood `0.0.24`'s userspace `pkg/tls` and `std.crypto` are
  unaudited; terminate TLS externally if bridging a remote host).
- Advisory `flock`/`F_SETLEASE` locks, OverlayFS lower layers, initial secret-mask scans, and
  heuristic credential scrubbing reduce accidental and model-driven hazards but do not defend
  against a hostile same-UID local process actively racing filesystem paths. See
  [SECURITY.md](SECURITY.md) for the full threat model.

---

## 3. CLI Usage & Execution Modes

Run `./pdxh` in a terminal with no arguments to discover chat models across `127.0.0.1` ports
(`18080`, `8080`, `11434`, `1234`, or `PDXH_ENGINE_PORTS` / `PDXH_ENGINE_PORT`) and open the
full-screen TUI. No inference request is sent until you submit a prompt.

```sh
./pdxh                                           # Discover loopback models & open TUI
./pdxh chat local-coder                          # Start TUI chat with an explicit model ID
./pdxh -c                                        # Continue most recent workspace chat
./pdxh chat -c local-coder                       # Continue most recent chat with model override
./pdxh -r [SESSION_PREFIX]                       # TUI session picker (or prefix resume / --plain table)
./pdxh --plain chat local-coder "Summarize src/" # Line-oriented chat mode (script/pipe friendly)
./pdxh read local-coder "Audit error handling"   # Tier 1 read-only turn (in-memory DB, zero disk spill)
./pdxh dry local-coder "Refactor parser"         # Stage edits in memory; prompt before disk flush
./pdxh run local-coder "Fix failing unit test"   # Single Tier 2 turn with terminal approval
./pdxh socket local-coder "Apply migration"      # Tier 2 turn using .pdxh/approve.sock
./pdxh headless local-coder "Inspect build"      # Tier 2 turn rejecting all approval prompts
./pdxh headless --json --max-turns 4 local-coder "Inspect build"  # Machine-readable NDJSON stream
./pdxh host local-coder "Run test matrix"        # Tier 3 turn auto-approving writes & sandboxed shell
./pdxh --worktree run local-coder "Prototype X"  # Run in detached HEAD worktree & export binary patch
./pdxh trust [status|inspect|approve|revoke]     # Inspect, BLAKE3-approve, or revoke repo config/prompts
./pdxh sessions                                  # List saved sessions, fork lineage, tokens & titles
./pdxh export [SESSION] --format md|jsonl        # Atomic 0600 Markdown or NDJSON session export
./pdxh /undo SESSION_ID [TURN]                   # Verify committed bytes & roll back a turn from CLI
./pdxh cache [status|clean]                      # Inspect or clean .pdxh/build-cache/ under lock
./pdxh doctor [--json] [--require-engine]        # Run local kernel, sandbox, ledger & endpoint checks
./pdxh replay [--json] fixtures/inspect.sse [--fault]  # Tier 0 deterministic offline SSE simulation
```

| Mode | Tier | Persistence & Approval Behavior |
| --- | --- | --- |
| `replay` | Tier 0 | Pure in-memory `SimFs` simulation; `shell_exec` and `git_inspect` refused |
| `read` | Tier 1 | Read-only tools (`fs_read`, `code_search`, `git_inspect`); in-memory DB; zero disk spill |
| `chat` | Tier 2 | Persistent `.pdxh/ledger.db` checkpoints; per-edit & per-command approval |
| `run` | Tier 2 | Single turn with line-oriented `once` / `scope` / `reject` terminal approval |
| `dry` | Tier 2 | Stages file mutations in memory (`shell_exec` disabled); prompts on `/diff` or exit flush |
| `socket` | Tier 2 | Approvals delegated exclusively to same-UID `.pdxh/approve.sock` |
| `headless` | Tier 2 | Rejects every action requiring interactive approval (fail-closed CI/batch check) |
| `host` | Tier 3 | Auto-approves workspace writes and sandboxed `shell_exec` (`__sandbox_init` still enforced) |

### Structured Headless Automation (`--json`, `--max-turns` & Exit Codes)
Pass `--json` to `run`, `read`, `headless`, `dry`, or `replay` (with optional `--max-turns <1..64>`,
`--verbose-thinking`, and `--verify`) to emit scrubbed, ANSI-free single-line NDJSON events on
`stdout`: `config_notice` (when untrusted repo config/prompts are ignored), `session_start`,
`turn_start`, `thinking_summary` (raw `<think>` text omitted unless `--verbose-thinking` is passed),
`tool_call`, `tool_receipt`, `compaction`, `verifier_result`, `turn_end`, and `run_exit`.

Headless and `--json` runs enforce deterministic process exit codes:
- `0`: Completed cleanly (`Pass` if verifier ran)
- `1`: Usage, config, lock-contention, or workspace initialization error
- `2`: Permission / approval gate rejected
- `3`: Verifier returned `Hold`
- `4`: Context budget exhausted or `--max-turns` reached before completion
- `5`: Engine transport / HTTP / stream error

### Unix Socket Approval Protocol (`.pdxh/approve.sock`)
While an approval is pending in `socket` mode or interactive `chat`, a same-UID local client may
connect to `<workspace>/.pdxh/approve.sock`, read one newline-terminated JSON object containing
`workspace`, `session`, `turn`, `call_id`, `scope`, `preview`, and `nonce`, and reply within 5s
(30s overall prompt deadline) echoing the exact `nonce`:

```json
{"decision":"allow_once","nonce":"<received nonce>"}
```

Valid decisions are `allow_once`, `allow_scope`, and `reject`. Mismatched nonces, foreign UIDs, and
timeouts fail closed.

### External Stream Cancel & Steering Files
Create `.pdxh/cancel` to abort an in-flight SSE stream. In `chat` mode, write up to 8 KiB of UTF-8
text into a mode-`0600` `.pdxh/steer` file to interrupt the current stream and redirect the model
within the same turn (up to 12 model requests per turn).

---

## 4. Interactive TUI Keybindings & Slash Commands

The status bar displays `MODEL:PORT`, active `TIER/SANDBOX_PROFILE` (`ovl:build`, `ovl:strict`,
`memfd:build`, `memfd:strict`), optional `[worktree]` and `[+N staged !cmd]` badges, estimated
context tokens/limit (`~USED/LIMIT PCT%`), frozen Zone 0 digest (`Z0#`), turn (`T`), and committed
receipts (`OK`).

### Keybindings

| Key | Action |
| --- | --- |
| `Enter` | Submit prompt (or queue up to 32 prompts while a turn is running) |
| `Ctrl+J` / `Shift+Enter` | Insert literal newline in multiline composer |
| `Up` / `Down` | Recall prompt history or navigate `@` / model / session pickers |
| `@<query>` | Fuzzy-complete gitignore-filtered workspace paths (`Tab` or `Enter` inserts) |
| `Esc` / `Ctrl+C` | Cancel in-flight stream or clear draft (`Ctrl+C` / `Ctrl+D` on empty idle draft quits) |
| `Ctrl+S` / `Alt+Enter` | Interrupt stream and immediately steer the active turn with the composer draft |
| `Ctrl+O` | Fold/unfold the 5-line live reasoning preview and token/elapsed badge |
| `PageUp` / `PageDown` | Scroll conversation transcript |
| `y` / `s` / `n` / `N` | Approve once (`y`), approve exact scope (`s`), reject (`n`), or reject with redirect note (`N`) |

In the `/sessions` (`pdxh -r` / `pdxh resume`) picker: `Enter` resumes, `Ctrl+N` edits the title,
`Ctrl+F` forks at the saved checkpoint, `Ctrl+E` exports Markdown, and `Ctrl+X` confirms deletion.

### Slash Commands & Operator Shell Escapes

| Command | Description |
| --- | --- |
| `!!<command>` | Run `<command>` inside `__sandbox_init` and print exit code, elapsed ms, and scrubbed output with zero context or KV impact |
| `!<command>` | Run `<command>` inside `__sandbox_init`, scrub/truncate via `post_execute`, record an `operator_shell` receipt, and stage for the next user prompt |
| `/pending [clear]` | List or discard staged `!<command>` attachments before submitting a prompt |
| `/sessions`, `/history`, `/resume [prefix]` | Browse saved sessions/forks or resume directly by unique session ID prefix |
| `/title <text>` or `/rename [title]` | Override the auto-derived 64-character single-line session title |
| `/fork [title]` | Branch a new session from the current checkpoint without copying undo/receipt authority |
| `/rewind <turn> [--note "..."]` | Verify & reverse post-`<turn>` committed WAL edits, fork at `<turn>`, and append a scrubbed Zone 1 `[rewind summary from turns M..N]` |
| `/export [md\|jsonl\|json] [path]` | Write an atomic `0600` scrubbed Markdown report or NDJSON event log (default `.pdxh/exports/<session>.<ext>`) |
| `/delete` | Type `delete` to remove the chat from history while keeping workspace files, receipts, and CLI `/undo` |
| `/new` | Start a fresh session with the current model and newly frozen startup files |
| `/model [id\|list]` | Open model picker (TUI), list advertised context capacities (`--plain` / `list`), or switch `<id>` live mid-session with Zone 0 preserved |
| `/undo [turn]` | Verify current disk bytes and reverse committed mutations from `turn` (default: current turn) |
| `/diff` | Display net committed diffs and (in `dry` mode) review/flush staged overlay edits |
| `/discard` | Abandon unflushed `dry`-mode edits without altering published files |
| `/tier read\|dry\|chat\|host` | Switch permission tier and clear remembered approval scopes |
| `/think on\|off\|verifier` | Request model reasoning on all calls, no calls, or verifier calls only |
| `/skill <name>` | Append a pinned `skills/<name>/SKILL.md` body into Zone 1 |
| `/prompts` | List discovered zero-Zone-0 Markdown prompt templates (`system`, `installed`, `user`, trusted `workspace`) |
| `/<template> [args]` or `/prompt <name> [args]` | Expand `$ARGUMENTS` and `$1`..`$9` (scrubbed & budget-checked) and submit as a Zone 1 user turn (Zone 0 unchanged; cannot shadow built-ins) |
| `/trust [status\|inspect\|approve\|revoke]` | Inspect, BLAKE3-approve, or revoke repo-local `.pdxh/config.toml`, `pdxh.toml`, and `.pdxh/prompts/*.md` |
| `/verify [task]` | Run an isolated tool-free receipt verification via `PDXH_VERIFIER_PORT` / `PDXH_VERIFIER_MODEL` |
| `/context [history]` | Show token breakdown by Zone/role, generation reserve, and compaction history |
| `/compact [preview]` | Preview or apply non-destructive Zone 1 tool-output compaction |
| `/budget` | Display worker capacity, session cap, output allowance, and pressure thresholds |
| `/stats` | Show primary and split-verifier token usage, KV cache hits, client decode rate, and sandbox badge |
| `/cache [status\|clean]` | Show `.pdxh/build-cache/` byte usage vs quota or wipe cached artifacts |
| `/doctor` | Run local VFS, sandbox, SQLite WAL, build-cache, tool, and loopback endpoint diagnostics |
| `/clear`, `/help`, `/quit` | Clear visible scrollback (retaining history), show command help, or exit |

---

## 5. XDG Configuration, Workspace Trust & Environment Reference

### Precedence & Safe TOML Keys
Configuration resolves strictly in order:
`CLI flags` > `PDXH_* env vars` > `trusted <workspace>/.pdxh/config.toml` (or `<workspace>/pdxh.toml`) > `${XDG_CONFIG_HOME:-$HOME/.config}/pdxh/config.toml` > compiled defaults.

Only 9 safe TOML keys are accepted (`default_model`, `engine_port`, `verifier_port`, `verifier_model`,
`sandbox_profile`, `sandbox_fs`, `build_cache`, `cache_max_mib`, `context_cap`). Unknown or
out-of-range keys fail closed with file/key diagnostics. Config files cannot alter `127.0.0.1`
loopback binding, unmask sensitive paths, or auto-select Tier 3 `host` mode.

Repo-local config and `.pdxh/prompts/*.md` files are ignored until approved via `pdxh trust inspect`
and `pdxh trust approve` (or `/trust inspect` + `/trust approve`). Approved digests are stored in
`${XDG_DATA_HOME:-$HOME/.local/share}/pdxh/trust.toml` (dir `0700`, file `0600`) keyed by canonical
workspace `realpath` -> combined BLAKE3 manifest digest; any byte modification automatically
invalidates trust until re-approved.

### Prompt Templates (`templates/prompts/*.md`)
Reusable Markdown templates are discovered in precedence order from trusted `<workspace>/.pdxh/prompts/`
(`workspace`), `${XDG_CONFIG_HOME:-$HOME/.config}/pdxh/prompts/` (`user`),
`${XDG_DATA_HOME:-$HOME/.local/share}/pdxh/templates/prompts/` (`installed`), and read-only system
`${XDG_DATA_DIRS:-/usr/local/share:/usr/share}/pdxh/templates/prompts/` (`system`, e.g. Arch `PKGBUILD`
installs under `/usr/share/pdxh/templates/prompts/`). Starter templates: `review.md`, `commit-msg.md`,
and `audit.md`. Built-in slash commands always retain priority and cannot be shadowed by template filenames.

### Environment Variables

| Variable | Default | Purpose |
| --- | --- | --- |
| `PDXH_DEFAULT_MODEL` | *(none)* | Default model ID when omitted on CLI (overridden by `--model` or positional `<model>`) |
| `PDXH_ENGINE_PORT` | `18080` | Pin primary loopback worker/router port (`1..65535`); disables multi-port discovery |
| `PDXH_ENGINE_PORTS` | `18080,8080,11434,1234` | Up to 8 comma-separated loopback ports scanned by the model picker |
| `PDXH_VERIFIER_PORT` | `PDXH_ENGINE_PORT` | Separate loopback port (`1..65535`) for `/verify` & `verify_subagent` to preserve primary KV cache |
| `PDXH_VERIFIER_MODEL` | Active session model | Exact model ID queried on `PDXH_VERIFIER_PORT` |
| `PDXH_CONTEXT_LIMIT` / `PDXH_CONTEXT_CAP` | Worker advertised or `32768` | Session context cap (`2048..262144`); smaller worker limit always wins |
| `PDXH_MAX_TOKENS` | `1024` (`2048` with `/think on`) | Per-request completion token cap (`64..16384`), shrunk dynamically near pressure ceiling |
| `PDXH_CONTEXT_PRESSURE` | `70,85,95` | Increasing percentages (`10..100`) for warning, auto-compaction, and request stop ceiling |
| `PDXH_SANDBOX_FS` | `overlay` | `overlay` (zero-copy OverlayFS `userxattr` with `memfd` fallback) or `memfd` (64 MiB/file sealed copy) |
| `PDXH_SANDBOX_PROFILE` | `build` | `build` (16 GiB AS, 512 MiB FSIZE, 2048 FDs, 256 MiB `/tmp`) or `strict` (2 GiB AS, 64 MiB FSIZE, 512 FDs, 64 MiB `/tmp`) |
| `PDXH_BUILD_CACHE` | `on` | `on` or `off`; bind-mounts isolated `.pdxh/build-cache/{xdg,target}` in disk-backed `shell_exec` |
| `PDXH_CACHE_MAX_MIB` | `2048` | Pre-launch quota (`1..1048576` MiB) enforced across `.pdxh/build-cache/` |
| `PDXH_MASK_TOOLCHAIN` | `0` | Set `1` to hide `<workspace>/.toolchain` inside `shell_exec` instead of mounting it read-only |
| `PDXH_VERBOSE` | `0` | Set `1` to stream sanitized reasoning traces to `stderr` in line-oriented CLI modes |
| `PDXH_SMOKE_MODEL` | *(none)* | Space-separated model ID(s) used by `scripts/smoke.sh` when no CLI arguments are supplied |

---

## 6. Live Loopback Smoke Test

With a local OpenAI-compatible worker running on `127.0.0.1`, pass an explicit model ID (or set
`PDXH_SMOKE_MODEL`) and optional `PDXH_ENGINE_PORT`:

```sh
PDXH_ENGINE_PORT=18080 bash scripts/smoke.sh local-coder-model
```

Each model runs in a temporary directory, executes `fs_read` -> `fs_edit` -> `shell_exec`
(`grep -qx green value.txt`), passes the isolated verifier, and verifies WAL `/undo` restoration.

---

## Governance, Roadmap & Contributing

- [ROADMAP.md](ROADMAP.md) — Shipped architecture baseline, `v1.0.0` stabilization gate, post-`1.0` horizon, and explicit non-goals.
- [CONTRIBUTING.md](CONTRIBUTING.md) — Issue-first scope rules, inbound=outbound MIT + DCO provenance attestation, AI-assisted contribution accountability, and PR verification gates.
- [AGENTS.md](AGENTS.md) & [src/ffi/AGENTS.md](src/ffi/AGENTS.md) — Two-tier agent instructions (frozen Zone 0 root guide + Zone 1 kernel FFI/sandbox rules).
- [SECURITY.md](SECURITY.md) — Threat model, defense-in-depth invariants, residual POSIX boundaries, and private vulnerability reporting.

## License

MIT — see [LICENSE](LICENSE) and [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

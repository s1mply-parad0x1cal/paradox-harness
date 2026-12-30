# `pdxh` CLI, Interactive TUI & Configuration Reference

Complete operational reference for `paradox-harness` (`pdxh`). For architectural design and security
boundaries, see [architecture.md](architecture.md) and [SECURITY.md](../SECURITY.md).

---

## 1. CLI Usage, Flags & Execution Modes

Run `pdxh` in a terminal with no arguments to discover chat models across `127.0.0.1` ports
(`18080`, `8080`, `11434`, `1234`, or `PDXH_ENGINE_PORTS` / `PDXH_ENGINE_PORT`) and open the
full-screen TUI. No inference request is sent until you submit a prompt.

```sh
./pdxh                                           # Discover loopback models & open TUI
./pdxh --help                                    # Print CLI modes, commands, and flags (-h)
./pdxh --version                                 # Print pdxh version and pinned Blood compiler (-V)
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
./pdxh export [SESSION] --format md|jsonl|json [--out PATH]  # Atomic 0600 session export
./pdxh attest-pr --base REV --require-check COMMAND [--require-check COMMAND ...] [--head REV] [--session ID] [--events NDJSON] [--out PATH]
./pdxh attest-pr --verify MANIFEST.json [--require-check COMMAND ...] [--base REV --head REV]
./pdxh /undo SESSION_ID [TURN]                   # Verify committed bytes & roll back a turn from CLI
./pdxh cache [status|clean]                      # Inspect or clean .pdxh/build-cache/ under lock
./pdxh doctor [--json] [--require-engine]        # Run local kernel, sandbox, ledger & endpoint checks
./pdxh replay [--json] fixtures/inspect.sse [--fault]  # Tier 0 deterministic offline SSE simulation
```

### CLI Flags

| Flag | Values / Range | Description |
| --- | --- | --- |
| `--plain` | *(flag)* | Line-oriented console mode without full-screen TUI (`chat`, `-c`, `-r`, `--worktree`) |
| `--json` | *(flag)* | Emit scrubbed single-line NDJSON on `stdout` (`run`, `read`, `headless`, `dry`, `replay`, `doctor`) |
| `--max-turns` | `1..64` (default `12`, `64` in `replay`) | Maximum streaming model rounds per turn |
| `--verify` | *(flag)* | Require the declared receipt expectations before a separate tool-free task check |
| `--require-check` | `COMMAND` | Require an exact successful `shell_exec` command for automatic verification |
| `--require-read` | `PATH` | Require a successful read of the specified path for automatic verification |
| `--require-edit` | `PATH` | Require a committed edit or write to the specified path for automatic verification |
| `--require-output` | `SPEC` | Check the complete final answer against one [output contract](#final-answer-validation) |
| `--verbose-thinking` | *(flag)* | Include scrubbed reasoning text in `--json` `thinking_summary` events |
| `--model` | `<model-id>` | Default or override model ID (alternative to positional `<model>`) |
| `--engine-port`, `--port` | `1..65535` | Pin primary `127.0.0.1` inference worker port |
| `--verifier-port` | `1..65535` | Separate `127.0.0.1` port for `/verify` & `verify_subagent` |
| `--verifier-model` | `<model-id>` | Separate model ID queried on the split verifier endpoint |
| `--sandbox-profile` | `build` \| `strict` | Per-process `rlimit` and `/tmp` profile for `__sandbox_init` |
| `--sandbox-fs` | `overlay` \| `memfd` | Workspace mount backend inside `__sandbox_init` |
| `--build-cache` | `on` \| `off` \| `true` \| `false` | Mount isolated `.pdxh/build-cache/{xdg,target}` in `shell_exec` |
| `--cache-max-mib` | `1..1048576` | Pre-launch `.pdxh/build-cache/` quota in MiB |
| `--think` | `off` \| `on` \| `auto` \| `default` \| `verifier` | Model reasoning policy (`auto` normalizes to `default`) |
| `--context-cap` | `2048..262144` | Session context window cap (smaller worker limit always wins) |
| `-V`, `--version` | *(top-level)* | Print `pdxh <version> (Blood 0.0.28)` and exit `0` |
| `-h`, `--help` | *(top-level)* | Print CLI usage summary and exit `0` |

### Execution Mode Matrix

| Mode | Tier | Persistence & Approval Behavior |
| --- | --- | --- |
| `replay` | Tier 0 | Pure in-memory `MemFs`/`SimFs` simulation; `shell_exec` and `git_inspect` refused |
| `read` | Tier 1 | Read-only tools (`fs_read`, `code_search`, `git_inspect`); in-memory DB; zero disk spill |
| `chat` | Tier 2 | Persistent `.pdxh/ledger.db` checkpoints; per-edit & per-command approval |
| `run` | Tier 2 | Single turn with line-oriented `once` / `scope` / `reject` terminal approval |
| `dry` | Tier 2 | Stages file mutations in memory (`shell_exec` disabled); prompts on `/diff` or exit flush |
| `socket` | Tier 2 | Approvals delegated exclusively to same-UID `.pdxh/approve.sock` |
| `headless` | Tier 2 | Rejects every action requiring interactive approval (fail-closed CI/batch check) |
| `host` | Tier 3 | Auto-approves workspace writes and sandboxed `shell_exec` (`__sandbox_init` still enforced) |

### Structured Headless Automation (`--json` & Deterministic Exit Codes)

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
- `5`: Engine transport, HTTP or stream error, including a tool call on an answer-only retry
- `6`: Final answer failed the requested output contract

With the default thinking policy, a completed stream containing only reasoning and no
tool calls can use one remaining round to request a visible answer with thinking off.
The retry keeps the original tool schemas. If the parsed reply contains a tool call,
the harness rejects it before dispatch. No empty assistant message is committed.
Headless and JSON runs retain exit 5. The `run_exit.reason` field reports
`tool call rejected during answer-only recovery`. Plain output sends this reason
to stderr and the interactive UI displays it in the session. Earlier parsing and
budget failures keep their own diagnostics. Only the default policy (including
its `auto` alias) uses this retry.

Automatic `--verify` is available in `run`, `socket`, `host`, `headless` and
`read`, including `--worktree` where supported. It is unavailable in `dry`,
`chat` and `replay`. Supply at least one typed expectation with `--verify`.
Repeat or combine `--require-check COMMAND`, `--require-read PATH` and
`--require-edit PATH` up to 16 distinct expectations. Targets must be trimmed,
single-line, at most 2,048 bytes, and free of sensitive or redacted values and
unsafe or flag-like targets. Paths must be workspace-relative.

Every expectation must match a successful receipt before the model verifier runs.
A command must match exactly and succeed after the last workspace mutation.
A required read must follow the latest edit of that path. A required edit needs
a matching committed WAL entry and a net change from the start of the turn.
When only path expectations are supplied,
every edited path must have a corresponding edit expectation. The flags never
execute commands or invoke tools.

For example, `./pdxh run --verify --require-check 'bash scripts/check-pins-and-provenance.sh --pins' MODEL 'Run bash scripts/check-pins-and-provenance.sh --pins'`
requires the agent to run that command successfully. Choose expectations that cover
the task and use an execution mode that permits the required tools.

The `verifier_result` event includes `advisory` and `reason`. Model-requested
checks are advisory. For automated acceptance require a non-advisory `Pass`
and final exit 0. A Pass has an empty reason. Local rejections use an empty model name and port 0.
A Hold reports a fixed reason, including missing evidence, invalid replies,
transport failure, incomplete input, token exhaustion or cancellation.
Raw verifier responses are never used as error messages.

A bare `/verify` uses the scrubbed prompt from the current turn. After steering,
give an explicit `/verify TASK` to clarify the revised claim. Interactive `/verify`
and `harness_ctl(verify_subagent)` are advisory model verdicts and cannot supply
attestation evidence. The verifier receives the task and scrubbed receipts. It has
no tools or conversation history. Review the actual checks before relying on a
model verdict.

### Final answer validation

Use `--require-output SPEC` once in `read`, `run`, `headless`, `socket` or `host`.
It also works with `--worktree` where the mode is supported. This CLI-only check
is independent of `--verify`. The model receives the prompt, so describe the
desired format there too.

```sh
./pdxh read --json --verify --require-read proof.txt --require-output hex:12 \
  local-coder 'Read proof.txt and return only the 12 hex digits after marker=.'
```

| Contract | Accepted final answer |
| --- | --- |
| `hex:N` | Exactly N ASCII hexadecimal digits, either case. N is 1–65536 in decimal without leading zeros. |
| `integer` | One or more ASCII digits with an optional leading minus. Leading zeros are allowed. No numeric range check. |
| `json-object` | One complete JSON object. Arrays, prose and extra documents fail. Apply schema and duplicate-key checks separately. |
| `exact:VALUE` | The literal value, case-sensitive. Quote the argument in your shell if it contains spaces. |
| `enum:A,B` | One of 2–16 distinct case-sensitive literals separated by commas. Commas cannot occur within a choice. |

The specification is limited to 2,048 bytes. Use nonempty, single-line literals
without surrounding whitespace, terminal controls or sensitive values. Never put
secrets in arguments, which may appear in process listings. Malformed or repeated
contracts fail with exit 1 before a request.

The check covers the whole visible answer up to 65,536 bytes, before plain output
adds its line ending. No trimming, extraction or automatic repair occurs. JSON
allows its own whitespace. Answers that would change during output scrubbing or
terminal sanitization fail. A mismatch exits 6 with the fixed reason
`final answer does not match required output`. The rejected answer is withheld,
the automated verifier is skipped, and any already committed tool changes remain
in the ledger. Missing or truncated streams retain their engine errors. The
existing default-thinking recovery for reasoning-only replies remains answer-only.

With a contract, intermediate tool rounds and rejected answers have empty
`turn_end.assistant_text`. Buffer the final answer until both `run_exit.code`
and the process exit are 0. If using `--verify`, also require a non-advisory
`verifier_result` of `Pass`. A valid answer may precede a verifier Hold.
Format checks alone cannot establish factual correctness or successful tool use.
A required read proves access to the file. Use a trusted expected value or a
separate behavioral check to establish that the reported value is correct.

### Release qualification guidance

This support policy draws on a small live sample from candidate `3fb8714`.
It does not certify later builds, restrict model selection or change tool
permissions. The Qwen models below are Qwen3.5. Thinking refers to `--think`.

| Primary | Verifier | Thinking | Recommended use |
| --- | --- | --- | --- |
| Qwen 9B | Qwen 9B | `off` | General purpose |
| Qwen 9B | Qwen 2B | `off` | Structured, supervised tasks only |
| Qwen 27B | Qwen 2B | `off` | Structured, supervised tasks only |
| Gemma 4 12B IT | Qwen 2B | `off` | Structured, supervised tasks only |
| Qwen 9B | Qwen 2B | `default` | Withheld after an answer-only retry stopped maintenance before the edit |
| Qwen 9B | Qwen 2B | `verifier` | Withheld after token exhaustion blocked valid checks |

For supervised changes, use `run` or `socket` with explicit approval. The `host`
mode auto-approves writes and shell commands. Choose a task-specific test before
starting and require the exact command with `--verify --require-check COMMAND`.
Add `--require-edit PATH` for each required edit. Require a non-advisory `Pass`
and final exit 0, then independently review the diff, test coverage and CI.
Self-hosted changes also require a v2 attestation and independent verification
of the pins check and change-specific commands. An advisory verdict cannot
authorize acceptance.

All 66 negative automation trials stopped locally before verifier inference.
Each thinking-off pairing completed one supervised maintenance task. The
advisory comparison held the primary at 9B. With thinking off, the 9B verifier
judged 12 of 12 cases correctly but shares the primary's model and may share
its mistakes. With thinking off, the 2B verifier gave six false approvals in
12 calls, accepting an unrelated command and a wrong-file read three times
each. With verifier thinking enabled, five of 12 calls exhausted the token
budget. A matched receipt establishes that the required action succeeded.
Reviewers still decide whether the check proves the requested behaviour.

### Offline change attestation

Run `attest-pr` from the root of a standalone Git checkout with its own `.git/` directory.
Sandboxed Git cannot follow a linked worktree's pointer to an external repository. Close the
workspace session first. Generation takes the workspace lock and reads a private in-memory
snapshot of the ledger and WAL (128 MiB combined). It never migrates or repairs the source
database. Neither generation nor verification calls a model.

- `--base REV` compares the base commit with current files, including non-ignored untracked
  files. `--head REV` compares two commits instead. Every changed path must have a continuous
  committed edit history matching both endpoints, including any undo or rewind reversals.
  Pending edits, unexpected bytes, symlinks, mode changes and unsupported paths fail closed.
  Limits include 4,096 paths, 1 MiB per file and 4 MiB per Git response.
- `--session ID` accepts an exact ID or unique prefix and restricts evidence to that session
  and its verified ancestors. Otherwise the latest contributing session supplies the check.
  Provide `--events FILE` with matching NDJSON `session_start` records when a session lacks a
  saved chat checkpoint. The historical Zone 0 digest must agree with any saved checkpoint.
- Supply one or more `--require-check COMMAND` values when generating and verifying
  a manifest. Each exact command needs a successful `shell_exec` receipt after the
  last committed workspace mutation, including reversals and dry-run publication.
  Run the checks in the selected session after the final edit. Model verdicts cannot
  replace command receipts. A new additive ledger table, `command_bindings`,
  binds each eligible command to the original tool argument. Older receipts need
  a fresh check after upgrade. The reviewer chooses the required commands independently
  and must assess whether they cover the change.
- By default JSON goes to stdout and the `Attestation-Digest` trailer to stderr. With
  `--out`, a new mode-0600 file receives the JSON and stdout carries the trailer. Existing
  files are never replaced. Use a new name under `.pdxh/exports/` to keep evidence private.
  An absolute output path requires an existing mode-0700 parent directory owned by the
  caller. The harness stages there for atomic publication even on another filesystem.
  Manifest and event inputs are limited to 4 MiB each.

For a `pdxh.attest.v2` manifest, `--verify FILE` requires at least one
reviewer-supplied `--require-check COMMAND`. Each supplied command must match a
manifest receipt exactly. Additional manifest checks are permitted. Verification
also checks canonical JSON, field consistency and the BLAKE3 digest over the
payload without its digest field. Historical v1 manifests can be checked for
integrity without a required command. A warning on stderr identifies this mode.
They cannot satisfy the v2 provenance policy. Add both `--base` and `--head` to compare
the paths, modes and blob contents with Git. A `WORKTREE` manifest binds the proposed change
without a circular dependency on its future commit ID. A commit-based manifest also pins the
head ID. Verification needs no ledger. It checks integrity, while authorship and the provenance
of the underlying ledger still rely on the trusted operator. The provenance script checks
the DCO sign-off. For pdxh-authored changes, the repository requires the exact
command `bash scripts/check-pins-and-provenance.sh --pins`; add tailored
checks for the change. Verify commit signatures separately.

The manifest exposes session IDs, file paths, versions, commit IDs, turn numbers and check
types. File contents, call IDs, targets, scrubbed summaries and any supplied event stream
are represented by digests. Inspect the manifest before sharing it and keep the ledger
and raw NDJSON private. See [the contribution procedure](../CONTRIBUTING.md#self-hosted-commits).

### Unix Socket Approval Protocol (`.pdxh/approve.sock`)

While an approval is pending in `socket` mode or interactive `chat`, a same-UID local client
(`SO_PEERCRED`) may connect to `<workspace>/.pdxh/approve.sock`, read one newline-terminated JSON
object containing `workspace`, `session`, `turn`, `call_id`, `scope`, `preview`, and `nonce`, and
reply within 5s (30s overall prompt deadline) echoing the exact `nonce`:

```json
{"decision":"allow_once","nonce":"<received nonce>"}
```

Valid decisions are `allow_once`, `allow_scope`, and `reject`. Mismatched nonces, foreign UIDs,
oversized frames (`> 1024` B), and timeouts fail closed.

### External Stream Cancel & Steering Files

Create `.pdxh/cancel` to abort an in-flight SSE stream. In `chat` mode, write up to 8 KiB of UTF-8
text into a mode-`0600` `.pdxh/steer` file to interrupt the current stream and redirect the model
within the same turn (up to 12 model requests per turn).

---

## 2. Interactive TUI Keybindings & Slash Commands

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

| Command | `--plain` | Description |
| --- | --- | --- |
| `!!<command>` | Yes | Run `<command>` inside `__sandbox_init` and print exit code, elapsed ms, and scrubbed output with zero context or KV impact |
| `!<command>` | Yes | Run `<command>` inside `__sandbox_init`, scrub/truncate via `post_execute`, record an `operator_shell` receipt, and stage for the next user prompt |
| `/pending [clear]` | Yes | List or discard staged `!<command>` attachments before submitting a prompt |
| `/sessions` | Yes | List saved sessions/forks (opens interactive session picker in TUI) |
| `/history`, `/resume [prefix]` | TUI (`-r` CLI) | Browse saved sessions/forks or resume directly by unique session ID prefix |
| `/title <text>`, `/rename [title]` | Yes | Override the auto-derived 64-character single-line session title |
| `/fork [title]` | TUI | Branch a new session from the current checkpoint without copying undo/receipt authority |
| `/rewind <turn> [--note "..."]` | Yes | Verify & reverse post-`<turn>` committed WAL edits, fork at `<turn>`, and append a scrubbed Zone 1 `[rewind summary from turns M..N]` |
| `/export [md\|jsonl\|json] [path]` | Yes | Write an atomic `0600` scrubbed Markdown report or NDJSON event log (default `.pdxh/exports/<session>.<ext>`) |
| `/delete` | TUI | Type `delete` to remove the chat from history while keeping workspace files, receipts, and CLI `/undo` |
| `/new` | TUI | Start a fresh session with the current model and newly frozen startup files |
| `/model [id\|list]` | Yes | Open model picker (TUI), list advertised context capacities (`--plain` / `list`), or switch `<id>` live mid-session with Zone 0 preserved |
| `/undo [turn]` | Yes | Verify current disk bytes and reverse committed mutations from `turn` (default: current turn) |
| `/diff` | TUI | Display net committed diffs and (in `dry` mode) review/flush staged overlay edits |
| `/discard` | TUI | Abandon unflushed `dry`-mode edits without altering published files |
| `/tier read\|dry\|chat\|host` | TUI | Switch permission tier and clear remembered approval scopes |
| `/think [on\|off\|auto\|default\|verifier]` | Yes | Query (`--plain`) or set model reasoning on all calls, no calls, default, or verifier calls only |
| `/skill <name>` | TUI | Append a pinned `skills/<name>/SKILL.md` body into Zone 1 |
| `/prompts` | Yes | List discovered zero-Zone-0 Markdown prompt templates (`system`, `installed`, `user`, trusted `workspace`) |
| `/<template> [args]`, `/prompt <name> [args]` | Yes | Expand `$ARGUMENTS` and `$1`..`$9` (scrubbed & budget-checked) and submit as a Zone 1 user turn (Zone 0 unchanged; cannot shadow built-ins) |
| `/trust [status\|inspect\|approve\|revoke]` | Yes | Inspect, BLAKE3-approve, or revoke repo-local `.pdxh/config.toml`, `pdxh.toml`, and `.pdxh/prompts/*.md` |
| `/verify [task]` | Yes | Run an isolated tool-free receipt verification via `PDXH_VERIFIER_PORT` / `PDXH_VERIFIER_MODEL` |
| `/context [history]` | TUI | Show token breakdown by Zone/role, generation reserve, and compaction history |
| `/compact [preview]` | TUI | Preview or apply non-destructive Zone 1 tool-output compaction |
| `/budget` | TUI | Display worker capacity, session cap, output allowance, and pressure thresholds |
| `/stats` | Yes | Show primary and split-verifier token usage, KV cache hits, client decode rate, and sandbox badge |
| `/cache [status\|clean]` | TUI (`cache` CLI) | Show `.pdxh/build-cache/` byte usage vs quota or wipe cached artifacts |
| `/doctor` | TUI (`doctor` CLI) | Run local VFS, sandbox, SQLite WAL, build-cache, tool, and loopback endpoint diagnostics |
| `/clear` | TUI | Clear visible scrollback while retaining conversation history |
| `/help`, `/quit` | Yes | Show available slash commands or exit cleanly |

---

## 3. XDG Configuration, Workspace Trust & Environment Reference

### Precedence & Safe TOML Keys

Configuration resolves strictly in order:
`CLI flags` > `PDXH_* env vars` > `trusted <workspace>/.pdxh/config.toml` (or `<workspace>/pdxh.toml`) > `${XDG_CONFIG_HOME:-$HOME/.config}/pdxh/config.toml` > compiled defaults.

Only safe TOML keys are accepted (`default_model`, `engine_port`, `verifier_port`, `verifier_model`,
`thinking`, `sandbox_profile`, `sandbox_fs`, `build_cache`, `cache_max_mib`, `context_cap`). Unknown
or out-of-range keys fail closed with file/key diagnostics. Config files cannot alter `127.0.0.1`
loopback binding, unmask sensitive paths, or auto-select Tier 3 `host` mode.

### Workspace Trust (`pdxh trust`)

Repo-local config (`.pdxh/config.toml`, `pdxh.toml`) and `.pdxh/prompts/*.md` files are ignored
until approved via `pdxh trust inspect` and `pdxh trust approve` (or `/trust inspect` +
`/trust approve`). Approved digests are stored in `${XDG_DATA_HOME:-$HOME/.local/share}/pdxh/trust.toml`
(dir `0700`, file `0600`) keyed by canonical workspace `realpath` -> combined BLAKE3 manifest
digest; any byte modification automatically invalidates trust until re-approved, and
`pdxh trust revoke` removes the stored entry.

### Prompt Templates (`templates/prompts/*.md`)

Reusable Markdown templates are discovered in precedence order from trusted
`<workspace>/.pdxh/prompts/` (`workspace`), `${XDG_CONFIG_HOME:-$HOME/.config}/pdxh/prompts/`
(`user`), `${XDG_DATA_HOME:-$HOME/.local/share}/pdxh/templates/prompts/` (`installed`), and
read-only system `${XDG_DATA_DIRS:-/usr/local/share:/usr/share}/pdxh/templates/prompts/` (`system`,
e.g. Arch `PKGBUILD` installs under `/usr/share/pdxh/templates/prompts/`). Starter templates:
`review.md`, `commit-msg.md`, and `audit.md`. Built-in slash commands always retain priority and
cannot be shadowed by template filenames.

### Environment Variables

| Variable | Default | Purpose |
| --- | --- | --- |
| `PDXH_DEFAULT_MODEL` | *(none)* | Default model ID when omitted on CLI (overridden by `--model` or positional `<model>`) |
| `PDXH_ENGINE_PORT` | `18080` | Pin primary loopback worker/router port (`1..65535`); disables multi-port discovery |
| `PDXH_ENGINE_PORTS` | `18080,8080,11434,1234` | Up to 8 comma-separated loopback ports scanned by the model picker |
| `PDXH_VERIFIER_PORT` | `PDXH_ENGINE_PORT` | Separate loopback port (`1..65535`) for `/verify` & `verify_subagent` to preserve primary KV cache |
| `PDXH_VERIFIER_MODEL` | Active session model | Exact model ID queried on `PDXH_VERIFIER_PORT` |
| `PDXH_THINK` | `default` | Reasoning policy (`off`, `on`, `auto`, `default`, `verifier`) |
| `PDXH_CONTEXT_LIMIT` / `PDXH_CONTEXT_CAP` | Worker advertised or `32768` | Session context cap (`2048..262144`); smaller worker limit always wins |
| `PDXH_MAX_TOKENS` | `4096` (or configured cap) | Per-request completion token cap (`64..16384`), shrunk dynamically near pressure ceiling |
| `PDXH_CONTEXT_PRESSURE` | `70,85,95` | Increasing percentages (`10..100`) for warning, auto-compaction, and request stop ceiling |
| `PDXH_SANDBOX_FS` | `overlay` | `overlay` (zero-copy OverlayFS `userxattr` with `memfd` fallback) or `memfd` (64 MiB/file sealed copy) |
| `PDXH_SANDBOX_PROFILE` | `build` | `build` (16 GiB AS, 512 MiB FSIZE, 2048 FDs, 256 MiB `/tmp`) or `strict` (2 GiB AS, 64 MiB FSIZE, 512 FDs, 64 MiB `/tmp`) |
| `PDXH_BUILD_CACHE` | `on` | `on`, `off`, `true`, or `false`; bind-mounts isolated `.pdxh/build-cache/{xdg,target}` in disk-backed `shell_exec` |
| `PDXH_CACHE_MAX_MIB` | `2048` | Pre-launch quota (`1..1048576` MiB) enforced across `.pdxh/build-cache/` |
| `PDXH_MASK_TOOLCHAIN` | `0` | Set `1` to hide `<workspace>/.toolchain` inside `shell_exec` instead of mounting it read-only |
| `PDXH_VERBOSE` | `0` | Set `1` to stream sanitized reasoning traces to `stderr` in line-oriented CLI modes |
| `PDXH_SMOKE_MODEL` | *(none)* | Space-separated model ID(s) used by `scripts/smoke.sh` when no CLI arguments are supplied |

---

## 4. Kernel Prerequisites, `pdxh doctor` & Live Loopback Smoke Test

### Kernel Prerequisites & `pdxh doctor`

Run `./pdxh doctor [--json] [--require-engine]` (or `/doctor` in TUI chat) to verify host readiness
in under 50 ms:
- **Linux x86-64 `>= 5.9`** with merged `/usr`, `procfs`, `tmpfs`, `openat2`, `renameat2`,
  `pidfd_open`, `close_range`, `flock`, `F_SETLEASE` (optional; falls back to `statx` + BLAKE3
  comparison), unprivileged user namespaces (`CLONE_NEWUSER`), OverlayFS `userxattr` (optional;
  falls back to sealed `memfd` copies), and BPF `seccomp`.
- Hosts with submounts under `/usr` also need recursive read-only `mount_setattr` support
  (Linux 5.12 or a backport). The sandbox fails closed if it cannot lock those mounts.
- **Ubuntu 24.04+ / Debian AppArmor Note:** Ubuntu 24.04 restricts unprivileged user namespaces by
  default (`kernel.apparmor_restrict_unprivileged_userns=1`), causing `sandbox.userns` in
  `pdxh doctor` to report `EPERM`/`EACCES`. Either install a local AppArmor profile granting
  `userns,` to `/home/*/.local/bin/pdxh` (recommended) or adjust
  `sudo sysctl -w kernel.apparmor_restrict_unprivileged_userns=0` (and
  `kernel.unprivileged_userns_clone=1` on hardened Debian kernels).

### Live Loopback Smoke Test

With a local OpenAI-compatible worker running on `127.0.0.1`, pass an explicit model ID (or set
`PDXH_SMOKE_MODEL`) and optional `PDXH_ENGINE_PORT`:

```sh
PDXH_ENGINE_PORT=18080 bash scripts/smoke.sh local-coder-model
```

Each model runs in a temporary directory, executes `fs_read` -> `fs_edit` -> `shell_exec`
(`grep -qx green value.txt`), passes the isolated verifier, and verifies WAL `/undo` restoration.

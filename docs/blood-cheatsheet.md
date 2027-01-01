# Write Blood `0.0.29`, Not Rust (`pdxh` Cheatsheet)

High-density delta guide for agents editing `.blood` sources in `paradox-harness`. Consult
`.toolchain/share/skill/SKILL.md` or `blood guide <topic>` before guessing unfamiliar syntax.

## Syntax & Ownership Delta Table

| Concept | Write in Blood `0.0.29` | Never Write (Rust/Legacy Trap) |
| --- | --- | --- |
| Local bindings | `let n = 0u64` then `n += 1` | `let mut n = 0` (`let mut` rejected) |
| Closures | `xs.filter { x => x.ok }`, `sql.tx_write({ mut tx => ... })?` | `\|x\| x.ok`, `\|mut tx: sql.Tx\| -> ()` |
| Call-site modes | `f(x)` (borrow), `f(mut x)`, `f(move x)` (dot `x.push(y)` auto-`mut`) | `f(&mut x)` or bare `f(x)` for `mut`/`move` params |
| Effects & errors | `pub fn f(x: T) -> U needs { S } fails { E }` | `needs`/`fails` before `-> U`, or `Result<U, E>` return |
| Error boundary | `let r = try f()` (`Result<U, E>`), `f()?`, `try { f()? } catch { ... }` | `.unwrap()`, silent `catch { _ => () }` |
| Variants & `is` | `.Some(v)`, `fail .Invalid`, `if x is .Some(v)`, `let .Some(v) = x else { return }` | `Option::Some(v)`, `if let Some(v) = x` |
| Statements | One statement per line, **no trailing `;`**, `//` and `///` only | Trailing `;` everywhere, `/* ... */` block comments |
| Safe indexing | `v.get_view(i)` / `v.get_cloned(i)` (`Option`); `v[i]` traps on OOB | `v.get(i)?` expecting `Option` (`get` `fails { NotFound }`) |
| Untrusted maps | `let m: std.SecureMap<str, T> = std.SecureMap.new()?` (needs `Random`) | Unseeded `Map`/`Set` on external/config/JSON keys |
| Casts & strings | `n.to_u64()`, `"port $p (${p + 1})"`, `"$$VAR"` (literal `$`), `s.push(other)` | `n as u64`, `"$obj.field"`, unescaped `"$SHELL_VAR"`, `a + b` |
| Value derives | `@derive(Copy, Eq, Hash)` / `@derive(std.Json)` / `@derive(sql.Row)` | `#[derive(...)]` or `copy struct` |
| Implementations | Bare `impl` for public types and traits, unqualified methods and layer operations | `pub impl`, `priv impl` on all-public heads, visibility on operations |
| Skill front matter | `yaml.Doc.parse(text)` | `yaml.parse(text)` |
| Lexicon knobs | Full words on `pub` items: `config`, `options`, `context`, `engine.Transport` | `cfg`, `opts`, `ctx`, or stuttering `engine.EngineTransport` |

## Capability Wiring & Deterministic Test Patterns

- **Root wiring (`provide`):** Keep parsing, policy (`src/gate/policy.blood`), and budgeting pure;
  declare ambient effects in `needs { ... }` and bind layers at `main` or `test` roots:
  ```blood
  provide { std.sys.MemFs, std.sys.Clock.Fixed, std.sys.Random.Fixed, sql.sqlite.Memory, SimChanges, NoShell, DisabledVerifier } {
      ledger.init()?
      ...
  }
  ```
- **SQLite providers** — Supply `std.sys.Random.Fixed` for deterministic in-memory fixtures. File-backed production connections use the host randomness provider. Include `source: .Blood` on root grants.
- **Virtual time vs. `sleep_in_test`:** `blood lint` enforces `sleep_in_test` against wall-clock
  `std.sys.Clock.sleep` in tests. Use `std.sys.Clock.Fixed`, `std.sys.Clock.Test`
  (`Clock.Test.advance(...)`), or `std.sim.SimClock` to intercept virtual time in simulated tests;
  for native subprocess/PTY tests, synchronize on `pidfd` poll, socket readiness, or EOF.
- **Native binary rebuild rule:** Subprocess tests (`__sandbox_init`, `__git_sandbox`, `doctor`,
  `cache`, PTY) exec `./pdxh` from disk. Rebuild `BLOOD_CPU=generic blood build -o ./pdxh` before
  `blood test --engine native` whenever `src/ffi/`, CLI flags, or sandbox entrypoints change.
- **FFI & WAL status codes:** Confine all `extern service` / POSIX syscalls to `src/ffi/*.blood`.
  Tool receipts use explicit SQLite status codes: `0` committed, `1` error/denied, `100` dry-run
  staged, `101` undone, and `102` abandoned (only when no `PENDING` WAL `mutation_intent` owns it).

## Fast Contract & Signature Discovery (Save Context Tokens)

Add 1–2 line `///` contract docstrings on `pub` module-boundary symbols (zero body comments) and
inspect signatures, docstrings, and callers directly from the Blood compiler store instead of
reading entire implementation files:

```sh
blood show --sig --docs pdxh.execute_ev pdxh.gate.pre_execute pdxh.ledger.abandon
blood map --sig --docs src/core/ledger.blood src/ffi/pinned_vfs.blood
blood show --callers pdxh.commit_image
blood lint src tests   # Enforces root blood-lint.json ({"lexicon": true}) with 0 findings
```

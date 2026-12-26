## Summary

- What changed and why:
- Linked Issue (required for new CLI flags, tools, `config.toml` keys, schema changes, or protocol changes): `#`

## Scope & Architecture Impact

- [ ] Change fits [ROADMAP.md](ROADMAP.md) scope (no Non-Goals crossed)
- [ ] Frozen Zone 0 (`Context.prefix` / `Context.tools`) unchanged mid-session
- [ ] Security boundaries preserved (`127.0.0.1` `http.TlsNone`, `openat2` VFS, fail-closed sandbox/approvals, no `allow_ffi` outside `src/ffi/`)
- [ ] Any `.pdxh/ledger.db` schema change is additive inside `BEGIN IMMEDIATE` (or N/A)
- [ ] Diff checked for zero personal `/home/<user>` paths, hostnames, or private model aliases

## Local Verification Receipts (Blood `0.0.23`, Offline)

- [ ] `BLOOD_CPU=generic blood check` -> `ok: check`
- [ ] `BLOOD_CPU=generic blood build -o ./pdxh` (run **before** native tests)
- [ ] `blood test --engine native` -> `failed=0 skipped=0 refused=0`
- [ ] `blood lint src tests` -> `0 lint findings`
- [ ] `readelf -d ./pdxh | grep NEEDED` -> `libc.so.6` and `libm.so.6` only
- [ ] `PDXH_ENGINE_PORT=1 ./pdxh doctor` (`FAIL 0`) and `./pdxh replay fixtures/inspect.sse`

<details>
<summary>Paste local verification output</summary>

```text
# Output from blood --version, blood test --engine native, blood lint src tests, and readelf -d ./pdxh | grep NEEDED
```

</details>

## License, Provenance & AI-Assistance Attestation

- [ ] **Inbound=Outbound MIT & DCO v1.1 Provenance (Required):** I certify that this contribution is submitted under [LICENSE](LICENSE) (MIT), is my original work or submitted under a compatible license right, and contains no unattributed or copyleft-incompatible code (`git commit -s` / `Signed-off-by:` encouraged)
- [ ] **Human Review & Verification Accountability (Required):** I have personally read and understood every changed line, ran the local verification gates above (receipts pasted), and disclosed any AI/agent assistance below

Assisted-by: *(none, or tool/model name)*

# Third-Party Notices

`paradox-harness` (`pdxh`) is released under the MIT License (see [LICENSE](LICENSE)).

Prebuilt `pdxh` binaries link dynamically only against the host C runtime (`libc.so.6` and
`libm.so.6`) and statically compile modules from the Blood standard library and first-party
packages listed below.

---

## Blood Compiler, Standard Library & First-Party Packages — MIT License

`pdxh` is compiled with [Blood `v0.0.28`](https://github.com/anomalyco/blood/releases/tag/v0.0.28)
and incorporates code from Blood's `std` library and first-party `pkg/` modules (`ansi`,
`bsqlite`, `diff`, `fuzzy`, `git.config`, `html`, `http`, `regex`, `schedule`, `sql`, `sql.sqlite`, `terminal`, `tls`,
`tls.io`, `toml`, `tui`, `ui.doc`, `ui.tokens`, `walk`, `yaml`; plus test-only `pty`, `verify`, `vt`).

- Copyright (c) 2026 Anomaly
- Source: <https://github.com/anomalyco/blood>
- License: MIT

```text
MIT License

Copyright (c) 2026 Anomaly

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

---

## Transitive Notices from Blood `std` and `pkg/`

The Blood standard library and terminal/regex packages compiled into `pdxh` derive tables or
algorithms from the following permissively licensed upstream projects (full upstream license texts
ship in Blood's release `THIRD-PARTY-NOTICES.md` and `UNICODE-LICENSE.txt`):

1. **Unicode Character Database (`std/unicode.blood`, `pkg/regex/`)**
   - Copyright © 1991–2026 Unicode, Inc.
   - Licensed under the Unicode License V3 (<https://www.unicode.org/license.txt>).
2. **Ghostty / `libghostty-vt` (`pkg/terminal/`, `pkg/vt/`)**
   - Copyright (c) Mitchell Hashimoto and Ghostty contributors.
   - Licensed under the MIT License (<https://github.com/ghostty-org/ghostty>).
3. **notcurses (`pkg/terminal/subcell.blood` octant lookup table)**
   - Copyright (c) Nick Black and notcurses contributors.
   - Licensed under the Apache License, Version 2.0 (<https://github.com/dankamongmen/notcurses>).
4. **Zstandard (`std/compress/deflate/` match planner)**
   - Copyright (c) Meta Platforms, Inc. and affiliates.
   - Licensed under the 3-Clause BSD License (<https://github.com/facebook/zstd>).
5. **libdeflate (`std/compress/deflate/` lazy match search)**
   - Copyright 2016 Eric Biggers; Copyright 2024 Google LLC.
   - Licensed under the MIT License (<https://github.com/ebiggers/libdeflate>).

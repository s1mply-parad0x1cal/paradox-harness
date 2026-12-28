---
name: blood-dev
description: Edit and verify a single Blood package.
triggers: [blood, package.blood, blood test]
---
Read the pinned compiler's guide for the relevant topic and confirm signatures
with `blood show --sig`. Keep capabilities explicit. Use a two-speed loop:
inner iteration with `BLOOD_CPU=generic blood check` and targeted
`blood test -k <suite> --engine native`; outer handoff gate with
`BLOOD_CPU=generic blood build -o ./pdxh` before full
`blood test --engine native`, `blood lint src tests`, and
`readelf -d ./pdxh | grep NEEDED`. Report any refused tests and distinguish
cached results from executed cases.

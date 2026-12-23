---
name: blood-dev
description: Edit and verify a single Blood package.
triggers: [blood, package.blood, blood test]
---
Read the pinned compiler's guide for the relevant topic and confirm signatures
with `blood show --sig`. Keep capabilities explicit. Run the affected tests,
then `blood check`, `blood test`, `blood lint` and `blood build`. Report any
refused tests and distinguish cached results from executed cases.

# Current Feature

## Status

<!-- Not Started|In Progress|Completed -->

Not Started

## Goals

<!-- Goals & requirements -->

## Notes

<!-- Any extra notes -->

## History

<!-- Keep this updated. Earliest to latest. -->
<!-- Format per completed feature: date + name, one sentence of what shipped,
     then max 2–3 bullets for non-trivial decisions/gotchas worth remembering,
     then a `Details:` link to the spec. Full detail lives in the spec, not here.
     Minor milestones (setup, chore) get a single line, no bullets. -->

### 2026-10-03 — Project Setup — Completed
Xcode project (PoloMember, PoloGuard, PoloKit), Claude context/skills adapted from rick-verse without CI, Claude Design prompts, private GitHub repo.

### 2026-10-03 — Domain & Security — Completed
PoloKit split into `PoloDomain` + `PoloSecurity`; device-bound rotating pass tokens (club-signed credential + device signature per 30s window, `PC1.` wire format) verified fully offline by `PassVerifier`; CoreImage QR generation. 24 Swift Testing tests.
- Two signatures instead of TOTP: the guard holds only the club public key + revocation list, no member secrets; a screenshot dies in ~1 min, a copied credential fails on another device
- Signatures cover the exact received bytes (no JSON re-encode); unknown claims version → `unsupportedVersion`, not `malformed`
- Xcode project moved to repo root; package tests run from `Packages/PoloKit` (project-level PoloKit scheme has no test action)
- Details: `context/features/domain-security-spec.md`

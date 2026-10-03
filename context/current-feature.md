# Current Feature: Domain & Security

## Status

<!-- Not Started|In Progress|Completed -->

In Progress

## Goals

<!-- Goals & requirements -->

- Split PoloKit into `PoloDomain` + `PoloSecurity` targets under one `PoloKit` product (Xcode link unchanged)
- Domain entities: `Member`, `Vehicle`, `Pass`, `PassKind`, `AccessDecision`, `DenyReason`
- Device-bound rotating pass token: server-signed credential (Ed25519) + device signature over a 30s window; wire format `PC1.…`
- `PassVerifier` — fully offline, ±1 window clock skew, revocation set, deterministic deny-reason order
- `RotationWindow` (index + seconds remaining) and `QRCodeGenerator` (CoreImage)
- Swift Testing coverage for every allow/deny path + QR round-trip

## Notes

<!-- Any extra notes -->

- Time is always injected — no wall-clock reads inside PoloSecurity
- Signatures cover the exact received bytes (no JSON re-encoding before verify)
- Out of scope: anti-passback, Keychain key storage, demo issuer key fixture, revocation sync
- Spec: `context/features/domain-security-spec.md`

## History

<!-- Keep this updated. Earliest to latest. -->
<!-- Format per completed feature: date + name, one sentence of what shipped,
     then max 2–3 bullets for non-trivial decisions/gotchas worth remembering,
     then a `Details:` link to the spec. Full detail lives in the spec, not here.
     Minor milestones (setup, chore) get a single line, no bullets. -->

### 2026-10-03 — Project Setup — Completed
Xcode project (PoloMember, PoloGuard, PoloKit), Claude context/skills adapted from rick-verse without CI, Claude Design prompts, private GitHub repo.

# Pivot: From a Private Club to Hotels and Villas for Events

[Русская версия](../ru/pivot-events-venues.md)

A thought experiment; nothing here is implemented. The interview question: "What if this isn't a private club but a chain of hotels and villas hosting events, weddings and so on? How does the change of business model affect the overall picture and the existing apps?"

What changes most is **who comes to the gate and how often**. Almost everything else follows from that.

## What changes in the business

| | Private club | Hotels, villas, events |
|---|---|---|
| Who arrives | regular members the guards know by sight | hundreds of one-off guests; a 200-person wedding of strangers |
| Pass lifetime | a membership year | one evening or a weekend |
| Venues | one | many, each with its own gates and zones |
| Who issues passes | the club | an organiser (the couple, an events agency), the venue, the hotel |
| Attitude to the app | a member installs it once, for the long term | a guest won't install an app for one wedding |

The last row is the key one.

## 1. The security model flips

Today protection rests on the **device key**: the app creates a key, the club writes it into the credential, and the phone signs the QR every 30 s (see [One Pass, End to End](pass-qr-walkthrough.md)). A one-off guest without the app has no device key.

- **Wallet becomes the primary channel** (or a link from an email/SMS), not the app. The club recommendation "Wallet as a card" (question 11 in [PassKit & Wallet](passkit-wallet.md)) doesn't hold here: for a guest, Wallet *is* the pass. The style is `eventTicket`, with the date and the venue address.
- **The ticket becomes a bearer token**: whoever shows it gets in. Screenshot forwarding is stopped not by a device signature but by **single use**: a ticket admits once (or by "in, out, in" rules).
- **Single use needs shared state between gates.** Anti-passback works per device today. At a wedding with three entrances a screenshot gets in three times. Options:
  - sync the guard devices at the venue over the local network or Multipeer, without internet;
  - online validation with an offline fallback;
  - one entry per event where that's acceptable.
- **The rotating in-app QR stays** for those who install the app: regular hotel guests, VIPs, organisers. "One pass, several channels of different trust" becomes the norm.
- **An App Clip** is a strong candidate: a guest opens a link or taps an NFC tag and gets a lightweight app with no install. It can create a device key and show a rotating QR, at least for the event.

## 2. The credential becomes contextual

The pass no longer answers "member or not" but "where, when and which zone".

```
claims: pid, kind, vf, vu, dk
   ↓
claims: tid (ticket), eid (event), vid (venue), zones: ["ceremony","reception"], vf, vu, [dk]
```

- **The guard knows where it stands:** the device is set to a venue, event and zone. `PassVerifier` checks "does this ticket fit **this gate, now**", not only "is it genuine". New deny reasons such as `wrongVenue`, `wrongZone`.
- **`GateDecision` gets event rules:** whether re-entry is allowed, from what time to admit, how to handle plus-ones.

## 3. Keys and revocations

- **One club key for everything is too much risk:** a leak at one venue compromises them all. You need per-venue or per-tenant keys, **rotation**, and a key id (`kid`) in the token. Instead of the bundled `ClubKeys`, the guard downloads a key set during sync, like the revocation list. This continues the `PC1` versioning topic.
- **The revocation list grows** to thousands of tickets: the guard pulls only its venue and today's events, and expired tickets are pruned.
- **An event manifest on the device:** who's invited, names, zones. This enables offline lookup by name ("I'm Smith, I don't have a QR"). Manual lookup went to the backlog in the MVP; for weddings it's needed from day one.

## 4. What happens to the apps

**PoloMember → "Guest" (plus an App Clip and Wallet)**
- Sign-in by a one-time link from the invitation, not an OTP account.
- Schedule and Updates become **the programme of one event**: timings, the villa map, transfers. Pushes are scoped to the event.
- **Sponsorship generalises into the organiser's guest list:** instead of "up to 4 guests a month" (`SponsorshipPolicy`), a per-event quota, RSVP, plus-ones. The "someone issues passes for others" logic already exists; the rules change.
- A new **organiser** role: upload the list, send invitations, see who arrived. More likely web than iOS.

**PoloGuard → "Check-in" for staff**
- Pick the venue, event and zone at the start of a shift.
- Lookup by name, counters ("143 of 200 arrived"), roles: security, reception, coordinator.
- Sync between devices at one venue.
- Offline stays critical (villas out of town), so `SyncEngine`, the outbox and idempotency pay off even more.

**Hotels** are a separate story: room keys in Wallet go through lock vendors and the hotel management system. Explicitly out of scope; stick to events.

## 5. Privacy (POPIA)

- **Guest data comes from a third party:** the organiser uploads names and phone numbers. You need a lawful basis, a notice to the guest, and a way for them to agree or opt out. "The member consented on a screen" doesn't carry over as is.
- **Retention:** guest data is deleted on a schedule after the event. The Privacy screen (export, deletion) stays, but per event.
- **Minimisation:** a guard at a villa needs the guest list of **one event**, not of the whole chain.

## 6. What stays, what changes, what's new

| Stays (pays off) | Changes | New |
|---|---|---|
| PoloKit, Clean Architecture, the `WalletService` seam | `ClubKeys` → a key set with `kid` and rotation | a multi-tenant backend with roles and venues |
| offline signature checks, `SyncEngine`, outbox, idempotency | claims: event, venue, zones | a web portal for organisers and venues |
| the `PC1` format, versioning | anti-passback → single use across devices | an App Clip, Wallet `eventTicket` + web service |
| the scan log, fail closed | Sponsorship → an event guest list | offline lookup by name, an event manifest |
| POPIA infrastructure | consent → per event, from third parties | per-venue branding (`PoloDesign` tokens per tenant) |

## Bottom line

The architecture holds: the modules, offline sync and the Wallet seam were designed for exactly this kind of change. What breaks is **the assumption about the user**: a private club is few people, long term, known by sight; events are many people, once, without the app. Therefore:

1. **Wallet and an App Clip become the main channels**, the app a secondary one.
2. **Copy protection moves** from the device signature to single-use tickets, and single use needs sync between gates.
3. **The biggest new piece of work isn't iOS** but a multi-tenant backend and an organiser portal.

The first step in a real pivot is a prototype of one scenario: a wedding at a villa, 150 guests, two entrances, no connectivity. It shows straight away whether offline single use holds up without shared state, and half of the decisions depend on the answer.

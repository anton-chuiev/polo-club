# Claude Design Prompts

How to use: paste **Brand brief** first in a new Claude Design project, then one screen prompt at a time. Export a PNG of each screen (light + dark) to `context/screenshots/<app>-<screen>-<light|dark>.png`. Feature 4 (`design-system`) builds tokens from these.

---

## 1. Brand brief (paste first)

```
I'm designing two native iOS 26 apps for a private, members-only polo club. Use Apple's Liquid Glass design language: translucent glass surfaces, floating glass tab bar and toolbar, rounded continuous corners, SF Pro typography with Dynamic Type sizes, SF Symbols icons. iPhone 17 Pro frame (402×874 pt).

Brand: exclusive, calm, old-money sporting heritage — think country club and equestrian, not flashy. 
Palette:
- Primary: deep polo green #0F3D2E
- Accent: brass/gold #C9A45C (sparingly: highlights, active states, the pass)
- Surface: warm cream #F5F0E6 (light mode), near-black green #0A1A14 (dark mode)
- Status: allow green #2E9E5B, deny red #C2413A, pending amber #D99A2B
Imagery: blurred photo of a polo field / horses behind glass surfaces where appropriate.
Logo placeholder: a simple monogram "PC" with two crossed mallets.

App 1 — "Polo Club" (members): digital entry pass, match schedule, club updates, guest sponsorship, privacy/consent.
App 2 — "Polo Club Gate" (security guards at the gate): fast QR scanning that works offline, big clear ALLOW/DENY results, scan log with sync status. Optimized for one-handed use outdoors in sunlight: large type, high contrast, huge tap targets.

Produce every screen in both light and dark mode. Keep a consistent component set across both apps.
```

---

## 2. Member app

### 2.1 Digital Pass (hero screen — do this first)
```
Member app, "Pass" tab (tab bar: Pass, Schedule, Updates, Guests, Profile). 
A large Liquid Glass membership card centered on a blurred polo-field background: club monogram, member name "Anton Chuiev", membership tier "Full Member · Season 2026", member photo (circle), validity "Valid until 31 Mar 2027".
Below the card: a large QR code on a white rounded tile, with a thin circular countdown ring showing it refreshes every 30 seconds and caption "Refreshes in 18s". 
Status chip: "Works offline" with a checkmark.
Under it: the black Apple "Add to Apple Wallet" button, and a secondary row "Registered vehicles: CA 123-456" with a car symbol.
```

### 2.2 Schedule & Calendar
```
Member app, "Schedule" tab. Segmented control at the top: "List" / "Calendar".
List mode: upcoming events grouped by date — match cards ("Chukker Cup Semi-final · Field 1 · 14:00", team names with colored jersey dots), social events ("Members' Sunday Brunch · Clubhouse"), each with a glass "Add to Calendar" button (calendar.badge.plus).
Calendar mode: month grid with dots under days that have events, selected day highlighted in gold, event list for the selected day below.
```

### 2.3 Club Updates
```
Member app, "Updates" tab. Feed of club announcements as glass cards: title, 2-line preview, time ago, category tag (Match, Facilities, Members, Urgent). One pinned "Urgent: Field 2 closed due to rain" card in amber at the top. Unread dot on new items.
Also design the announcement detail screen: hero image, title, date, body text, "Related event" card with Add to Calendar.
```

### 2.4 Onboarding: Sign-in + Consent
```
Member app onboarding, 3 screens:
1) Sign-in: club monogram, "Welcome to the Club", phone number field with country code (+27), "Send code" button; then a 6-digit OTP entry state.
2) Privacy consent (POPIA, South Africa): title "Your privacy", short plain-language explanation, a list of consent toggles with one-line descriptions: "Identity verification (ID number) — required", "Vehicle registration for gate access — required", "Photo for your pass — required", "Club news & marketing — optional". Link "Read full privacy notice (v1.2)". Primary button "I agree" disabled until required toggles are on.
3) Profile setup: photo picker (circle with camera badge), South African ID number field with inline validation state (valid/invalid), vehicle plates list with "+ Add vehicle", "Continue".
```

### 2.5 Guests (sponsorship)
```
Member app, "Guests" tab. Header: "Guest passes this month: 2 of 4 used" with a gold progress ring.
List of sponsored guests: name, visit date, status chip (Upcoming / Used / Expired), tap to show the guest's QR.
Primary button "Sponsor a guest" opens a sheet: guest full name, ID/passport number, vehicle plate (optional), visit date picker, consent checkbox "My guest agreed to share these details", "Create guest pass".
```

### 2.6 Profile & Privacy
```
Member app, "Profile" tab: member photo, name, tier; sections as an inset grouped glass list: Personal details, Vehicles, Notifications, Privacy & Data (Consent history with versions and dates, "Withdraw optional consents", "Export my data", destructive "Delete account").
```

---

## 3. Guard app ("Polo Club Gate")

### 3.1 Scanner (hero screen)
```
Guard app, main screen: full-screen live camera viewfinder with a rounded square scan frame and subtle animated corners.
Top glass bar: gate name "Main Gate", guard name, and a connectivity pill — show two variants: "Online · synced" (green) and "Offline · 7 pending" (amber).
Bottom floating glass controls: torch toggle, "Manual lookup" (search by plate / ID), and "Scan log" with a badge count.
Optimized for sunlight: high contrast, large controls.
```

### 3.2 Scan result: ALLOW / DENY
```
Guard app, result sheet that slides over the camera after a scan. Two variants:
ALLOW: big green full-width header with checkmark "ALLOWED", member photo (large), name, "Full Member", registered plate "CA 123-456" in a license-plate style chip, small line "Verified offline · 14:32:08".
DENY: big red header with xmark "DENIED", reason in large text ("Pass revoked" / "QR expired — ask member to refresh" / "Invalid signature" / "Guest pass not valid today"), member info if known, "Call supervisor" button.
Both: "Next scan" huge button at the bottom; auto-dismiss countdown.
Also a GUEST variant of ALLOW: gold "GUEST" badge, "Sponsored by Anton Chuiev", visit date.
```

### 3.3 Scan log & sync
```
Guard app, "Scan log" screen: list of today's scans — time, name, ALLOW/DENY icon, gate, and a sync status icon per row (synced checkmark / pending clock). 
Top: sync banner "7 scans waiting to sync — will upload when online" with a "Sync now" button; when syncing, a progress state; when a conflict was resolved, an info row "Pass #1042 was revoked on server — local result kept for audit".
Filter chips: All / Allowed / Denied / Pending.
```

### 3.4 Guard sign-in
```
Guard app sign-in: monogram, "Gate Access", staff ID + PIN fields, gate picker (Main Gate, Stables Gate, VIP Entrance), "Start shift". Footer: "Last data sync: 2 min ago · 1,248 passes cached for offline use".
```

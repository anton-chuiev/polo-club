# Push fixtures (PoloMember)

Simulator-only demo pushes: there is no APNs registration (no paid developer account), and `simctl push` doesn't need one.
Each payload carries a `deepLink` (`poloclub://…`) that the app opens on tap. No personal data in any payload.

```sh
xcrun simctl push booted com.antonchuiev.poloclub.polomember Tools/push/urgent-field-closed.apns
xcrun simctl openurl booted poloclub://updates/A77E0000-0011-4C5D-8E9F-000000000002
```

Or drag a `.apns` file onto the simulator window (it reads `Simulator Target Bundle`).
Banners need the notification permission, which the app asks for only if the member granted "Club updates" in the consent.

| File | Opens |
|---|---|
| `urgent-field-closed.apns` | the pinned urgent announcement |
| `new-announcement.apns` | the semi-final line-ups announcement (with its related event) |
| `match-reminder.apns` | the Schedule tab |
| `pass-updated.apns` | the Pass tab |

# Feature registry
Status denotes evidence scope, not release certification.
| System | Server / integration | Client / full scenario |
|---|---|---|
| Auth email/password | PASS API settings (prior CI) | BLOCKED email/redirect; E2E NOT RUN |
| Profile details + interests + languages | PASS SQL | NOT RUN |
| Profile photos (4) | PASS metadata policy only | NOT RUN actual upload/download/cleanup |
| Discovery age/gender/language/interest/online | PASS SQL | NOT RUN |
| Separate live age filter | PASS SQL | NOT RUN |
| Presence visibility | PASS SQL | NOT RUN multi-device/expiry |
| Followers, mutual, requests, stranger privacy | PASS SQL | NOT RUN |
| Notifications internal social | PASS SQL | NOT RUN |
| Block and unblock | PASS SQL | NOT RUN |
| Existing temporary text match, timer, mutual | PASS prior SQL | NOT RUN real clients |
| Permanent chat reply/edit/delete/unread | PASS SQL | NOT RUN |
| Media in messages, typing, Realtime, read receipts | NOT RUN / not implemented | NOT RUN |
| Video LiveKit TURN | BLOCKED provider, not implemented | NOT RUN |
| Geography, distance, global catalog | NOT RUN / not implemented | NOT RUN |
| Translations, push, account lifecycle, admin, appeals | NOT RUN / not implemented | NOT RUN |
| PWA, physical devices, full visual fidelity | NOT RUN | NOT RUN |

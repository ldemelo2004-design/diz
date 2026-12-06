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

## APEX additions
| System | Evidence | Remaining |
|---|---|---|
| Material system and profile navigation | CI PASS / earlier Pages PASS | actual screenshot comparison NOT RUN |
| Device center | code + CI PASS | physical camera/mic NOT RUN, local only |
| Account update and other session signout | code + CI PASS | actual email/password E2E NOT RUN |
| Support requests | migration applied, RLS enabled | user/admin E2E NOT RUN |
| Scoped export | migration + client | NOT RUN; not complete portability |
| Pinned and muted conversation indicators | migration + client | NOT RUN multi-user; push not implemented |
| Serialized live calls | unit tests and CI PASS | two-client E2E NOT RUN |
| PWA | manifest, offline fallback, build workflow | latest Pages verification pending |
| Moderation, support review, sanctions and appeals | migrations + admin UI | admin provisioning and authorization/flows NOT RUN |


## ABSOLUTE updates
See ABSOLUTE_EXECUTION_LEDGER.md for exact evidence and limitations. Geography (catalog + filters): SQL PASS isolated; video signaling and queue: SQL PASS isolated, relay service BLOCKED; media metadata authorization: SQL PASS isolated; attachment client and real storage transfer NOT RUN; notifications + Realtime: migration and client, hosted transport NOT RUN; follower lists UI implemented, full cross-client E2E NOT RUN. All required remaining gates explicitly NOT RUN or BLOCKED.

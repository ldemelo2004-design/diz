# DIZ current audit — 2026-12-07
Baseline main 436c7c9701cf90c5f27acc7ba8c16e48545ed643: development 47756054668 PASS; SQL 47756054496 PASS; isolated UI 47756054685 PASS; Pages 47756054750 PASS. All four verified on GitHub, not inferred.
Scope: repository contract/code inspection, baseline workflow conclusions, read-only hosted metadata/advisors. No hosted destructive/real-account or load tests. New commit's CI must be checked separately.

| System | Evidence / current finding | Required next proof |
|---|---|---|
| Homepage/auth | baseline build and public browser passed; real email/recovery not verified | hosted delivery and onboarding E2E |
| Onboarding/personalization | SQL snapshot, linked city, separate scopes; UI mock filters | real accounts and device GPS, policy acceptance/resume |
| Minha conta | baseline direct entry, draft/visitor, two slots, settings; directory geometry in both themes added | each category action, real physical back and keyboard |
| Photos/media | fixture crop/upload metadata; fixed obsolete four-photo copy previously | actual binary encoders, retention/orphans, signature validation |
| Discovery/location | isolated SQL and fixture; 37,460 catalog places, 244 countries/territories; nearest center is approximate | authoritative catalog comparison, real cross-device persistence |
| Live text/video | SQL matching/consent and simulated fail-closed video; TURN unavailable per existing evidence | protected TURN and actual two-device audio/video/reconnect |
| Rooms | UI fixture only before this audit; hosted grants and active cleanup confirmed. Added actual migration and isolated room RPC/cleanup test | real Realtime two-client, reactions/mentions/mutes, hot-room capacity; favorites superseded by ROOMS ONE |
| Conversations | fixture thread/search/archive/requests/drafts; SQL authorization | real multi-user media, offline retry and delivery |
| Notifications | received in-app routing fixture, no supported preferences API exposed | push, per-category settings and delivery |
| Privacy/safety | SQL block/read guards, hosted advisors | full real-account lifecycle and independent security review |
| Account/support/admin | components exist, not exhaustive browser E2E | synthetic deletion/export/appeal/sanction/support tests; no real-account destructive tests |
| Themes/feedback/devices | browser theme/sound preferences and base viewport matrix | physical haptics/permissions/device/accessibility checks |
| Scale | free single-region, bounded polling/leases; no measured load capacity | capacity model, isolated load/soak, monitoring, recovery, budget |
| Retired Feed | legacy source and SQL retained; hosted authenticated feed/assets execute denied | regression confirms old access paths denied, preserve historical records |
| CI | Pages previously did not depend on SQL; SQL fixture omitted current rooms migration | added required SQL gate and current-room fixture; verify new runs |

Hosted read-only verification: anon room RPC false, authenticated room RPC true, authenticated direct room table select false, authenticated feed/assets RPC false; active room cleanup job=1, latest run succeeded. Advisor: 48 RLS-without-policy INFO (private deny-direct by design for some, individual review not completed); leaked-password protection WARN. No security scan or independent pentest completed.
Confirmed corrections in this audit: prevent room composer text mutation while send in flight; canceling edit no longer leaves edited text ready to be sent as a new message; include current room migration in SQL fixture with exact scheduled cleanup command (scheduler itself not emulated); gate Pages on same-revision SQL; add account duplicate-option/geometry assertions across both themes. No hosted data/schema changes.
Production readiness: BLOCKED. Baseline preview green does not certify millions of users. No real hosted E2E, physical devices, independent security assessment, production capacity, backup recovery or full audit of each control completed. Current mandatory gaps must not be declared done. 

## ROOMS ONE change
Baseline main 95ab3b46e6bc2382118643f031672674225a4d54: development 47757191055 PASS, UI 47757190835 PASS, SQL 47757190780 PASS, Pages 47757190756 PASS. Replaced two-tab directory and favorites with one selected room, single selector and confirmed recent visits; no hosted schema or data changes. New local account-scoped model and tests for canonical identity, exact limit, dedupe, persistence, failed joins, direct entry, independent filters, profile reset and responsive picker. Latest workflow conclusions must be checked separately. Physical and hosted multi-user validation remain not run.

## Universal messaging / compact rooms
Baseline 5d3c801e3aa5a538c6d99842aa71fb360daa1192, all four Actions success: 47802810265 development, 47802810213 SQL, 47802810629 UI, 47802810252 Pages. Shared menu for private, live and rooms; live edit/reply/delete/reaction RPC and projection, isolated tests. Compact room entry/search and retained history. Not full implementation of 35-section master: delete-for-me, forwarding, search, batch selection, live message-specific reports, room reactions/mentions, offline queues, older-page reconciliation, media lifecycle, complete read/delivery state and actual two-device validation remain pending. No claim of million-user capacity. Verify new CI and hosted migration separately.

## DIZ ATLAS room directory
Baseline c4cd7c24f5860c498e2564166cc82850595d8e3d: development 47804567055 PASS, SQL 47804567213 PASS, UI 47804567221 PASS, Pages 47804567092 PASS. Visual directory redesign uses inline decorative vector, canonical parent shortcuts, current history timestamps, one search and proper empty state. Existing engine/database untouched. Added tests for shortcut entry, selection independence, duplicate prevention and directory touch/overflow. New CI must be checked; physical-device and full hosted validation remain pending.

## DIZ SQUARE redesign
Baseline 108c6e543892ee50000863d90696bc2730a12739: development 47806253587 PASS; SQL 47806253658 PASS; UI 47806253602 PASS; Pages 47806253555 PASS. Six conceptual alternatives compared; SQUARE selected for combined scope access, compactness and no fabricated activity. Replaced Atlas artwork and stacked card; revised chat heading, composer and message style. No DB changes. New browser checks and six viewport captures per identity; current CI pending, screenshots not yet independently reviewed and physical-device/hosted multi-user tests not run.

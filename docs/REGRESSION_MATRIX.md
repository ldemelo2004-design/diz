# Regression matrix
All full original R01–R36 cases remain NOT RUN. NEXUS targeted SQL results are recorded in INTEGRATION_EVIDENCE.md; they are not equivalent to complete user journeys. Browser, physical devices, concurrent clients, email and network loss are unverified.


# STANDARD regression matrix
| Contract | Verification |
|---|---|
| Shared live scope, ages, geography and gender | isolated SQL tests/sql-fixture/absolute.sql, hosted definition checks |
| Discover unaffected by live changes | isolated SQL equality assertion |
| Old video age endpoint canonical | isolated SQL |
| Full public location toggle | isolated SQL hidden result null; all 3 labels visible |
| Shared live settings from both entry points | browser fixture |
| Top close, downward drag and Escape | browser fixture at 320×480 |
| Archive/request chevron state | browser fixture |
| Notification and photo dismissal | browser fixture |
| Direct profile, drafts, crop and separate media | existing browser and SQL tests |
| Permanent rules and obsolete route guards | tests/standard-governance.test.mjs |
| Physical gestures, international load, hosted communication | NOT RUN/BLOCKED; not equivalent to browser fixture |
Record latest workflow conclusions before reporting publication. See release gates.

# Permanent prevention rules
| ID | Mandatory rule | Evidence / enforcement |
|---|---|---|
| PREVENT-001 | No duplicate equivalent preferences; canonical live scope | SQL alias + browser cross-entry tests |
| PREVENT-002 | Labels describe whole behavior | location wording test |
| PREVENT-003 | Chevron follows expansion state | shared ExpandChevron |
| PREVENT-004 | Top close for long temporary panels | browser top close |
| PREVENT-005 | Handle must implement gesture | pointer drag regression |
| PREVENT-006 | Preserve unsaved state | profile draft fixture |
| PREVENT-007 | Adapt legacy consumers | SQL video alias |
| PREVENT-008 | Confirm saves only after backend | CAS / transaction assertions |
| PREVENT-009 | Error is not empty result | explicit loading/error states |
| PREVENT-010 | Reject stale async responses | picker generation |
| PREVENT-011 | Every filter affects matching | SQL fixture |
| PREVENT-012 | No invisible obsolete criteria | SQL profile-only metadata test |
| PREVENT-013 | Parent selection invalidates children | Selector contract |
| PREVENT-014 | Radius not exact-city constraint | neighboring-city SQL assertion |
| PREVENT-015 | Hidden presence private | presence SQL |
| PREVENT-016 | Multiple clients independent | lease SQL |
| PREVENT-017 | Identity/gallery separate | photo SQL |
| PREVENT-018 | Failed replacement preserves original | media contract |
| PREVENT-019 | Direct profile editing | browser test |
| PREVENT-020 | Settings behind gear | browser test |
| PREVENT-021 | Shared semantic components | component contract |
| PREVENT-022 | Distinct appropriate icons | visual review |
| PREVENT-023 | All themes | fixture theme switching, full review pending |
| PREVENT-024 | Gesture accessible alternative | top close / Escape |
| PREVENT-025 | Deduplicate feedback | event identity |
| PREVENT-026 | Reduced motion | CSS media query |
| PREVENT-027 | Preserve active session | session controller |
| PREVENT-028 | Server 180 seconds | SQL |
| PREVENT-029 | Private mutual consent | SQL |
| PREVENT-030 | Preserve message scroll | browser fixture |
| PREVENT-031 | Account isolation | authorization assertions |
| PREVENT-032 | No legacy security bypass | SQL permissions |
| PREVENT-033 | Cleanup resources | lifecycle review |
| PREVENT-034 | Never weaken tests | CI policy |
| PREVENT-035 | Verify actual publication | release gates |
| PREVENT-036 | Inspect screenshots | visual gate |
| PREVENT-037 | Build is not functional proof | evidence scope |
| PREVENT-038 | No fake external services | release gates |
| PREVENT-039 | Authorized resources only | AGENTS |
| PREVENT-040 | Expand this registry on every systemic defect | mandatory review |
Rules are binding requirements, not a claim that every enforcement mechanism is complete. New defect entries must record reproduction, cause, consumers, fix, test, commit and result. STANDARD changes tracked in commits e9592cdf through f48a986 and follow-up corrections.

## CONVERSATION OS — mandatory prevention rules
| ID | Rule | Enforcement |
|---|---|---|
| CONV-001 | Main list contains only non-archived conversations | SQL list / browser isolation |
| CONV-002 | Requests and archived conversations have dedicated contextual destinations | browser navigation |
| CONV-003 | Pending requests are not accepted conversations | SQL |
| CONV-004 | Acceptance creates or reuses exactly one authorized thread | SQL retry / unique pair |
| CONV-005 | Archives are per-account and non-destructive | SQL |
| CONV-006 | Counts use authoritative server data | request_summary + browser |
| CONV-007 | Notifications resolve exact authorized destination | SQL / browser |
| CONV-008 | Stable ordering: pinned, activity, stable id | list ordering |
| CONV-009 | Gestures always have accessible alternative | contextual menu + top close |
| CONV-010 | Preserve drafts, search and reading context | existing and expanded browser tests |
| CONV-011 | Shared semantic component and design tokens | SheetHeader, PresenceBadge, native.css |
| CONV-012 | Update consumers, routes, fixtures and docs together | regression matrix |
| CONV-013 | Avoid SQL record-variable and alias collisions | legacy video filter correction + SQL reconstruction |

## SOCIAL SOVEREIGN
- SOCIAL-001: No duplicate global navigation destinations.
- SOCIAL-002: Central account menu owns profile/settings navigation.
- SOCIAL-003: Own presence uses confirmed leases and privacy distinction.
- SOCIAL-004: Two active featured photographs independent of avatar.
- SOCIAL-005: No deletion of legacy media during limit changes.
- SOCIAL-006: Shared encoder for supported uploaded media.
- SOCIAL-007: No oversized original fallback after compression failure.
- SOCIAL-008: Encoded MIME agrees with file and metadata; server signature validation remains required.
- SOCIAL-009: Confirm media replacement before cleanup.
- SOCIAL-010: Bounded reference-aware cleanup.
- SOCIAL-011: Unique normalized username at database level.
- SOCIAL-012: Availability never substitutes for unique transactional write.
- SOCIAL-013: Stable account UUID across username changes.
- SOCIAL-014: Historical mention targets use stable account UUID.
- SOCIAL-015: Optional onboarding steps skippable.
- SOCIAL-016: Adult identity required server-side.
- SOCIAL-017: Skipped preferences neutral.
- SOCIAL-018: Initial saved discovery criteria enforced.
- SOCIAL-019: No separate Online Now directory.
- SOCIAL-020: Randomization respects filters.
- SOCIAL-021: Reuse existing social graph.
- SOCIAL-022: Server audience enforcement.
- SOCIAL-023: Transactional idempotent post creation.
- SOCIAL-024: Unique interactions and votes.
- SOCIAL-025: Reposts reference original media.
- SOCIAL-026: Deleted content hidden and not resurrected.
- SOCIAL-027: Blocking and restrictions propagate.
- SOCIAL-028: Notification references stable authorized destination.
- SOCIAL-029: Integrate moderation and account lifecycle before production.
- SOCIAL-030: Bounded cursor pagination.
- SOCIAL-031: Private bookmarks and restricted audiences protected.
- SOCIAL-032: No invented engagement or AI claims.
- SOCIAL-033: Meaningful functional and authorization regression tests.
- SOCIAL-034: Server upload budgets.
- SOCIAL-035: Update all dependencies and historical tests.
These are permanent requirements, not assertions of exhaustive enforcement. See SOCIAL_SOVEREIGN_RELEASE.md for current evidence and incomplete gates.

## GEOGRAPHIC ROOMS
- ROOM-001: No public Feed writes or uploads even with an older client; enforce server permissions.
- ROOM-002: Catalog-backed room keys; one active presence lease, limited history, no media uploads.
- ROOM-003: Server-authorized text, anti-spam, block visibility, report integration and automatic expiration; verify real hosted transport separately from UI fixtures.

- ROOM-004: ROOMS ONE supersedes two-tab directory: exactly one selected room, one picker, no favorites, no region directory. Profile city default; manual selection independent. Recent direct entry does not replace selection.
- ROOM-005: Only successful server join records history; maximum five canonical unique visits, newest first; hide selected room visually but retain its real visit. Local per-account keys, retain legacy saved data without reading it. No writes to profile or discovery/live preferences. Picker reuses Selector; current level limits visible fields.

- PERSONAL-001: Onboarding stores actual preferences before first access; separate personal identity and desired gender.
- PERSONAL-002: Profile-linked modes dynamically resolve canonical profile location; manual/current do not change profile. GPS is approximate and requires confirmation.
- PERSONAL-003: Settings and direct filter entry use identical RPC and revision guards. Initial snapshots never overwrite current preferences automatically.

- PERSONAL-004: SettingsRow uses a unique accessible title and separate accessible description. Regression checks exact navigation labels and preserves descriptions. Both Pages and internal browser gates must execute, never bypass them on failure.

## ONE ACCOUNT
- ACCOUNT-001: One central directory, direct header avatar, exactly four main tabs, no legacy account menu or second settings page.
- ACCOUNT-002: Separate personal/photos/location editors; no duplicate mounted editor, location visibility remains in location.
- ACCOUNT-003: Shared discovery/live sheets; same RPC and revisions. Account subpages return to directory, directory returns to origin; preserve underlying tab, draft and scroll.
- ACCOUNT-004: Photo limit copy must match two highlights. No new unsupported notification controls. Existing public profile and privacy remain separate.
- ACCOUNT-005: Preserve and expand UI regression, do not bypass CI. Native modal focus locks both background and account mains.

- ACCOUNT-006: Lazy account views may render headings before their asynchronous data is available. Browser assertions must await actual data-dependent elements before checking exact counts; never reduce expected counts or bypass failures.

## Total integrity
- QA-001: Every change invokes DIZ_TOTAL_INTEGRITY_PROMPT.md; all four checks and current SHA deployment evidence required.
- QA-002: Pages deploy depends on build/browser and reusable SQL; new migrations included in isolated reconstruction; exact room expiry SQL tested, hosted scheduler separate.
- QA-003: Count/geometry assertions in both account identities; no duplicate management options. Await real data-dependent elements.
- QA-004: Do not change a pending room draft during send; canceling edit clears edit content rather than turning it into a new message.
- QA-005: Distinguish preview checks, mocked UI, actual isolated DB, hosted metadata, real E2E, physical devices and scale. No unsupported production readiness claims.

## Universal messages
- MSG-001: Shared MessageActions, MessageQuote and context mode; expose only supported capabilities. Ownership and expiry enforced server-side. Delete-for-all label explicit.
- MSG-002: Both live modes share universal_live_message, session authorization, lock, nonce and edit revision; deleted content and reply preview sanitized in authoritative projection. No change to matchmaking or call transport.
- MSG-003: Cancel edit restores previous draft; reply/edited target unavailable must never bypass server validation. Preserve prior retention limits.
- ROOM-006: Compact one-tap directory, single header search, no large card, no new categories. Preserve confirmed recents and profile reset.

- ROOM-007: Atlas directory enriches visual hierarchy without internal categories or repeated actions. One search entry, selected room direct entry, optional parent geography shortcuts absent when already present in recents, true visit timestamps and informative empty state. No fake room counts or extra presence requests. Both identities and narrow touch geometry tested.

- ROOM-008: SQUARE supersedes Atlas artwork and layout. Single integrated floor with scope-aware communication symbols, one selected entry, nonduplicated parent links, one search, recent timeline, short empty state. Remove unused Atlas CSS and SVG. Keep existing authorization, transport, history and back; test six viewport sizes in both identities.

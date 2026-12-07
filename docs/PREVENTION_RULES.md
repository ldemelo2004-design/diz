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

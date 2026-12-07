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

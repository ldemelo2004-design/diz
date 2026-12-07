# STANDARD defect registry
- STD-001 duplicate chat/video criteria: separate age/geo/extra tables and editor state; canonical text storage with live/video adapters, old records retained. PREVENT-001/007/011; SQL and UI regression. Migration e9592cdf; geo matcher follow-up 9e6c15c1.
- STD-002 decorative handles and bottom-only close: shared SheetHeader, drag threshold, fixed top close and actions, nested picker back; PREVENT-004/005/024; browser gesture tests. Commits 6e45aee6, a73d4211, d7001a82.
- STD-003 inconsistent disclosure glyphs: shared SVG stateful chevron and reduced-motion transitions; PREVENT-003; browser archive/request assertions. Commits 81f1606e, 9e630cc7.
- STD-004 misleading city-only visibility: one existing server visibility flag already controls country/region/city and matching eligibility; accurate label and formatter; PREVENT-002; SQL privacy assertions and UI label test.
- STD-005 false empty blocked/notification lists: explicit loading/error presentation; PREVENT-009.
- STD-006 legacy geolocation matcher omitted during initial migration: hosted introspection found old scope lookup, corrected with separate migration. PREVENT-007/032. Hosted definition verified.
Further complete audit and all-screen visual review remain NOT RUN. Do not interpret this registry as an exhaustive defect inventory.

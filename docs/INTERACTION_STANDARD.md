# Interaction standard
- Native navigation: contextual back restores the parent. Full-screen destinations do not use sheet gestures. Temporary sheets have top close, drag handle where appropriate, normal body scrolling, keyboard/back/Escape alternatives and unsaved-draft confirmation. A nested picker closes before its containing sheet.
- Disclosure rows use ExpandChevron and actual aria-expanded state; no text glyph swaps. Keep navigation-only arrows separate. Focus remains on the control. Content removed on collapse cannot remain keyboard-focusable.
- Controls provide press feedback, accessible labels and sufficient touch targets. Use the shared feedback service only for intentional or confirmed events. Respect reduced-motion, sound and vibration settings.
- Loading, error and empty states must differ. Never claim an unconfirmed operation succeeded. Every change must preserve drafts and appropriate scroll position.
- Current shared handle supports pointer drag (not body-scroll handoff); validate real Android/iOS gestures before production.

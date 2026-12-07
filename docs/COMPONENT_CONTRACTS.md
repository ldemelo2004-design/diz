# Shared component contracts
- FilterSheet/FilterWorkspace (src/geo.tsx): portal dialog, top SheetHeader, scroll-only body, fixed actions, revisioned save, discard confirmation; scopes discover/live. Old text/video RPC aliases canonicalize server-side.
- SheetHeader (src/standard.tsx): pointer capture on handle, downward distance/velocity threshold, cancel/reset, accessible close, blocked while saving. Handle-only dragging; body remains normally scrollable.
- ExpandChevron: SVG right→down on actual aria-expanded state; transition honors reduced motion. Navigation-only chevrons do not imply expansion.
- Location Selector: canonical ID, explicit choice, parent invalidation, generation-gated debounce/pagination; nested picker closes before enclosing panel. formatLocation removes blank/duplicate labels.
- ProfilePhotos: identity vs gallery independent; confirmed replacement before cleanup; crop editor unchanged; direct owner avatar.
- PresenceBadge: shared bounded batched queries; privacy enforced server-side.
- Every new component: accessible labels, visible focus, semantic state, theme tokens, touch geometry, loading/error/disabled and reduced-motion behavior.

# Shared component contracts
- FilterSheet/FilterWorkspace (src/geo.tsx): portal dialog, top SheetHeader, scroll-only body, fixed actions, revisioned save, discard confirmation; scopes discover/live. Old text/video RPC aliases canonicalize server-side.
- SheetHeader (src/standard.tsx): pointer capture on handle, downward distance/velocity threshold, cancel/reset, accessible close, blocked while saving. Handle-only dragging; body remains normally scrollable.
- ExpandChevron: SVG right→down on actual aria-expanded state; transition honors reduced motion. Navigation-only chevrons do not imply expansion.
- Location Selector: canonical ID, explicit choice, parent invalidation, generation-gated debounce/pagination; nested picker closes before enclosing panel. formatLocation removes blank/duplicate labels.
- ProfilePhotos: identity vs gallery independent; confirmed replacement before cleanup; crop editor unchanged; direct owner avatar.
- PresenceBadge: shared bounded batched queries; privacy enforced server-side.
- Every new component: accessible labels, visible focus, semantic state, theme tokens, touch geometry, loading/error/disabled and reduced-motion behavior.

## Conversation OS
Inbox owns conversation list/threads/drafts and a single useConversationRequests collection. Shell owns contextual main/archive/requests route and exact target navigation. Requests is a dedicated consent view, not an accordion. ConversationMenu uses SheetHeader; ordinary row options have accessible controls. `request_summary` returns bounded pending rows and an authoritative incoming count. `nexus_messages` list enforces account-specific archive state.

- Minha conta: Shell owns accountOpen and AccountPage; independent of the four-tab state. Category views reuse existing editors; visible main is unique, underlying tab is hidden not unmounted. Native shell makes both mains inert during modal focus. Return restores scroll. Account avatar shortcut opens the same photo category.

- ROOMS ONE: one selected Room plus independent active chat and account-scoped local recent history. RoomPicker uses shared Selector optional maxLevel and SheetHeader with nested picker back. Chat invokes onJoined only after server confirms join. room-history.mjs canonicalizes scope identity and keeps maximum five visits. No parallel favorites.

- Universal messaging: MessageActions owns context menu; MessageQuote references existing message ID; MessageMode renders reply/edit context. LiveMessages shared by text/video; both route to universal_live_message with mode/session/seq/nonce/reply/expected_edited_at. Private and rooms adapt existing authorized RPCs. No fake unsupported actions.

- Atlas directory: RoomArt is decorative inline SVG; broaderRooms derives canonical country/region parents of selected room; parent buttons use same open() as recent access and disappear if already listed in recents. No additional queries. Visit date comes from existing confirmed history.

- SQUARE: replaces Atlas UI, RoomSymbol is decorative scope-aware social glyph, floor displays selected and eligible parent entries through same open() callback, recent timeline keeps canonical dedupe. RoomPicker and Chat transport unchanged; room header/composer use SVGs and theme tokens.

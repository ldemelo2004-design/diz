# Geographic rooms
Hosted migration geo_rooms_replace_feed applied. Feed execution revoked and storage writes restricted; old post and asset preserved. Rooms use catalog-backed virtual keys, private broadcast invalidation with authoritative polling, 30-message pages, 300-message per-room cap, 24h retention, cron every 5 minutes, 2s/60-per-5m rate limits, reports via existing moderation. Initial UI uses initials, device-local favorites/recent. Pending: hosted two-client verification, reactions, mention/response notifications, room-specific restrictions, synchronized favorites, quota monitoring/economy settings, full translations and device review. No Vercel deployment.

Owner refinement: only two directory categories: Minha região (default, profile country/region/city) and Salvas (explicit favorites). Catalog exploration is a contextual Add rooms action in Salvas, never a third tab. No recent-room list. Browsing does not alter profile location or automatically save rooms. UI fixture verifies two tabs, profile-derived rooms, adding and removing a separate country without modifying the defaults.

## ROOMS ONE — supersedes prior directory decisions
One selected room (profile city by default, region/country fallback), one geographic picker using the existing canonical Selector with scope-limited fields, a single entry button and up to five confirmed unique recent visits. Manual selection persists locally per account; reset follows profile again. Recent clicks enter directly and keep the selected room unchanged. Hide selected room from visible recent list but retain it in chronological history. History is updated only after successful join RPC response. Old favorites are preserved but not read; no migration or extra Supabase tables. Existing room transport and security contract unchanged. New model tests and isolated browser fixture cover selection, failed entry, history, reload and reset; latest CI must be verified. Physical devices and actual hosted multi-user transport remain unverified.

## Atlas visual update
Single search, selected location with inline vector and one-tap entry, optional country/state parent shortcuts, recent history with actual timestamps and informative empty state. Parent shortcuts are hidden if already in recents. No extra categories, network calls or favorites. Same history and permissions.

## SQUARE (current)
Asymmetric social floor, one search, chronological compact timeline, inline no-history note. Scope-aware original SVG communication motifs replace Atlas globe. Chat styling aligned; no transport or database changes.

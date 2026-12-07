# Dependency map — current changes
Live preference → ascension_filters canonical text storage → diz_filters (age), absolute_geo_filters (geo), infinity_filter_extra (gender) → absolute_live_core → bilateral absolute_geo_match / infinity_extra_match. Legacy absolute_video filter_get/save and absolute_geo text/video/live map to canonical text. Discover remains independent. Historical video rows retained for migration preservation, not authoritative.
Filter sheet → FilterWorkspace → SheetHeader → native shell focus/back → Selector nested picker. Main and video entry points share component and live scope.
Location → absolute_locations.visible → absolute_geo profile_public / absolute_geo_match → PublicLocation and visitor profile. No coordinates returned publicly.
Expansion → ExpandChevron → requests, blocked accounts, archive switch and thread options. Keep aria-expanded synchronized.
Profile → ProfileEditor draft / ProfilePhotos → profile refresh; no duplicate editor destination.

Conversation OS: Shell route -> Inbox -> nexus_messages list/thread_get/archive/unarchive + apex_tools preferences. Shared request model -> nexus_social request_summary/accept/decline/cancel -> conversation uniqueness and notifications. Notification request routes to Requests; accepted routes to authorized peer conversation, message/continuation to thread_get. Legacy request array remains available.

ONE ACCOUNT: header avatar -> account directory -> personal (UsernameEditor/ProfileEditor), photos (ProfilePhotos identity/gallery), location (GeoProfile), experience (canonical FilterSheet, privacy, appearance, feedback), management (DeviceCenter, AccountCenter, ExportProfile, SupportCenter), admin gated. Profile location saved -> diz:profile-location -> shell refresh + Rooms directory reload. Main tab stays mounted when account is open.

ROOMS ONE: absolute_geo profile_get -> default room; RoomPicker -> Selector -> ascension_catalog -> manual selection; Chat -> geo_rooms join -> recordVisit -> local per-account history. Profile location change only affects profile-linked selection. Recent entry does not mutate manual selection or any filter. No database changes.

Universal messages: shared menu -> engine adapter -> server authorization. Live text/video -> universal_live_message -> absolute_live_core and live_messages projection; private -> nexus_messages / absolute_message_extra; room -> geo_rooms. Compact rooms directory -> existing RoomPicker -> confirmed join -> same history model.

Atlas presentation -> selected Room -> broaderRooms -> existing open()/join() -> existing recordVisit(); visible recents suppress duplicate parent shortcut. No new server dependency.

SQUARE visual replacement -> same selected/broaderRooms/visibleVisits -> open/confirmed join; no additional queries or new storage. Shared MessageActions remains used inside chat.

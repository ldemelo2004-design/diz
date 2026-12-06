# ABSOLUTE defect registry
| Defect | Cause | Correction | Evidence |
|---|---|---|---|
| Discovery fails | Legacy migration renamed public.diz_profiles inside discovery function | absolute_correct_discovery_profile_relation | Hosted function definition verified; isolated SQL PASS run 47708886631 |
| Attachment actions fail | PL/pgSQL variable a ambiguous with conversation.a | absolute_fix_media_attachment_ambiguity | Isolated SQL PASS run 47708886631 |
| Video missing | No real media controller, queue or protected signaling | absolute_video_relay_signaling, TURN edge, video.tsx | Code/migrations; real relay transport BLOCKED |
| Pending polling can swallow video actions | Single in-flight guard returned silently | queued action wait and immediate local stop | latest checks pending |
| Geography missing | No canonical catalog or matching integration | absolute_geo and seed migrations | hosted counts, isolated SQL PASS |

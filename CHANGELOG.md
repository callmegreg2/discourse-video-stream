# Changelog

All notable changes to the `discourse-video-stream` plugin will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

---

## [0.0.19] - 2026-12-04

### Security
- **Live Stream & Upload Group Gating**: Added `video_stream_allowed_groups` (default: Staff & Trust Level 1+, `1|2|11`) and `video_stream_live_stream_allowed_groups` (default: Staff only, `1|2`), enforced via `Guardian` (`can_upload_video_stream?`, `can_create_video_live_stream?`) and exposed safely on `CurrentUserSerializer` so silenced/suspended users and unauthorized trust levels cannot bypass restrictions or create live streams.
- **Server-Side Upload Rate Limiting & Quotas**: Added Discourse `RateLimiter` enforcement on `/video-stream/upload-url`, `/video-stream/prepare-upload` (configurable `video_stream_max_uploads_per_minute` default `5`, `video_stream_max_uploads_per_day` default `30`), and `/video-stream/create-live-stream` (`5`/hour, `20`/day).
- **Server-Side Size, Extension, File Type & Duration Enforcement**: Added [`DiscourseVideoStream::UploadValidator`](file:///C:/Users/Administrator/.gemini/antigravity/scratch/discourse-video-stream/app/services/discourse_video_stream/upload_validator.rb) to reject `Upload-Defer-Length`, enforce `video_stream_max_file_size` and `video_stream_allowed_extensions` server-side across both TUS and Bunny prepare endpoints, and reject non-video MIME types.
- **Cloudflare Metadata Hardening**: Unconditionally overwrote `maxDurationSeconds` on the server and whitelisted allowed incoming `Upload-Metadata` keys (`name`, `filename`, `filetype`), preventing clients from bypassing duration limits or injecting arbitrary Cloudflare stream directives.
- **Credential Whitespace Sanitization**: Standardized credential whitespace trimming and URL-encoding across `VideoUploadService`, `PrepareUploadService`, and `LiveStreamService`.

### Added
- **Abandoned Upload & Edit-Removal Cleanup**: Extended `DeletedVideoTracker` and `CleanUpDeletedStreamVideos` (`video_stream_clean_abandoned_uploads`, default `true`) to clean up unposted abandoned uploads and videos edited out of posts after the grace period, while sparing videos actively referenced in posts or saved Discourse drafts.
- **Sequential Multi-File Upload Queue**: Queued multiple simultaneously dropped large videos in `VideoStreamUploadPreProcessor` so later files wait for the active upload modal instead of cancelling earlier uploads.

---

## [0.0.18] - 2026-11-27

### Fixed
- **Provider-Agnostic Upload Error Message**: Updated `video_stream.errors.upload_url` in `config/locales/server.en.yml` to `"Unable to request an upload URL from the video streaming service. Please try again later."` so errors for either Cloudflare Stream or Bunny.net Stream do not mention Cloudflare specifically.

---

## [0.0.17] - 2026-11-27

### Fixed
- **Permanent Deletion Bypassing Grace Period**: Permanently deleting a post or topic (`force_destroy: true` / `permanent: true`) now bypasses the `video_stream_delete_grace_period_hours` wait so the video is deleted from Cloudflare/Bunny on the next `CleanUpDeletedStreamVideos` run (while soft-deleted posts continue to respect the configured grace period).
- **Cleanup Observability & Credential Trimming**: Added informational logging in `DeletedVideoTracker` when scheduling, skipping within the grace period, cancelling, or completing deletions, and trimmed whitespace from API credentials in `VideoDeletionService`.

---

## [0.0.16] - 2026-11-25

### Added
- **Automatic Video Cleanup on Post Deletion**: Uploaded videos (Cloudflare Stream and Bunny.net Stream) are now automatically scheduled for deletion from their provider when their original post or topic is deleted, preventing orphaned videos on external providers.
- **Configurable Deletion Grace Period**: Added `video_stream_delete_on_post_delete` (default `true`) and `video_stream_delete_grace_period_hours` (default `48` hours, matching Discourse's `clean_orphan_uploads_grace_period_hours`). Pending deletions are automatically cancelled if the post/topic is recovered or if another active post still references the video.

---

## [0.0.15] - 2026-10-24

### Changed
- **Plugin Metadata & Branding**: Updated the plugin display name in the Discourse Admin UI to "Bunny.net and Cloudflare Video Stream", updated the author to `dthirdfatpig`, configured the repository URL to `https://github.com/dthirdfatpig/discourse-video-stream`, and updated the description to "Integrates Cloudflare and Bunny.net Video Stream for video uploads and playback in Discourse."

---

## [0.0.14] - 2026-10-20

### Fixed
- **Native Upload Pipeline for Under-Threshold Videos**: Resolved an issue where videos under the configured file size threshold (e.g. 10 MB) remained stuck indefinitely on "Processing upload" with a spinning wheel and no network activity. Replaced `addComposerUploadHandler` with `addComposerUploadPreProcessor` (`UploadPreProcessorPlugin`), ensuring files under the threshold fall through seamlessly to Discourse's native upload pipeline (`/uploads.json`) while videos equal to or exceeding the threshold continue to be intercepted and directed to the streaming upload modal.
- **Source Map 404 Errors**: Removed nonexistent `sourceMappingURL` directives from `shaka-player.ui.js`, `tus.min.js`, and `shaka-player.ui.css`, eliminating 404 warnings in browser developer tools (F12).

---

## [0.0.13] - 2026-10-18

### Removed
- **Download Feature**: Completely removed the download feature and 3-dots overflow download button for both Cloudflare Stream and Bunny.net Stream to eliminate customer subdomain exposure and ensure complete privacy.

### Fixed
- **Persistent Fullscreen Aspect Ratio Changer**: Fixed aspect ratio selection (16:9, 4:3, 21:9, Zoom/Crop, Stretch/Fill, Fit/Auto) reverting upon entering fullscreen and having no effect when changed inside fullscreen mode. Dynamic scaling and object-fit constraints are now applied via explicit inline properties and separated CSS fullscreen pseudo-classes, ensuring selections persist seamlessly across fullscreen transitions, window resizes, and device orientation changes on both Windows and Android.

---

## [0.0.12] - 2026-10-18

### Added
- **Multi-Quality Download Submenu**: Upgraded the 3-dot overflow menu "Download" option into an interactive submenu that inspects the video manifest's active variant tracks and presents all available resolutions (1080p Full HD, 720p HD, 480p SD, 360p, Original File / Best Quality) for both Bunny.net Stream and Cloudflare Stream. Clicking any resolution directly triggers the download for that specific quality rendition.

---

## [0.0.11] - 2026-10-18

### Added
- **Download Button in Overflow Menu**: Added a "Download" button to the player's 3-dot overflow menu (`file_download` icon), triggering direct MP4 video downloads for both Bunny.net Stream and Cloudflare Stream.
- **Aspect Ratio Selector in Overflow Menu**: Added an "Aspect Ratio" submenu to the 3-dot overflow menu allowing users to switch dynamically between Fit (Auto), 16:9 (Widescreen), 4:3 (Standard), Zoom (Crop), Stretch (Fill), and 21:9 (Cinema) in both post embed view and fullscreen mode.

---

## [0.0.10] - 2026-10-18

### Changed
- Reverted experimental in-memory provider caching in the video player per feedback, ensuring fresh and reliable manifest loading across sessions.

### Fixed
- **Fullscreen Video Sizing**: Fixed videos rendering as a small box at the top of the screen in fullscreen mode on high-resolution displays (e.g. 1440p) by overriding Discourse core's `.cooked video` `max-height: 500px` restriction with full viewport scaling (`100vw`/`100vh`) and centered `object-fit: contain`.
- **Android Firefox Fullscreen Reset**: Fixed video pausing and restarting from 0:00 when entering fullscreen on Android Firefox by disabling `forceLandscapeOnFullscreen` and `enableFullscreenOnRotation` (preventing device orientation lock crashes).
- **Playback Timeline Restoration**: Added automatic playback state and timestamp preservation during fullscreen transitions to recover smoothly if a mobile browser drops or reloads the media pipeline.

---

## [0.0.9] - 2026-10-17

### Added
- **Security & Secret Masking**: Added `secret: true` to `video_stream_api_token` and `video_stream_bunny_api_key` in site settings to mask sensitive credentials in the Discourse admin UI and protect staff action logs.
- **Worker Hang & Latency Protection**: Configured connection (`5s`) and read (`15s`) timeouts across all Faraday HTTP requests (Cloudflare & Bunny) to prevent Puma/Unicorn worker thread exhaustion during external API slowdowns.
- **Input Sanitization**: Sanitized video titles and live stream names against ASCII control characters and enforced a 255-character length limit.
- **Error Handling Hardening**: Protected API response parsing against HTML/non-JSON CDN error pages to prevent unhandled parser exceptions.
- **DOM Injection Safety**: Switched player error container rendering from `innerHTML` template strings to safe DOM manipulation (`textContent`).

---

## [0.0.8] - 2026-10-17

### Changed
- **Clean Video Embed BBCode**: Removed the `provider` attribute from generated composer BBCode (`[video-stream id="..."][/video-stream]`), keeping post markup clean, concise, and infrastructure-agnostic while preserving automatic provider detection.

---

## [0.0.7] - 2026-10-16

### Added
- **Dual-Provider Simultaneous Playback**: Supported simultaneous playback of videos hosted on both Cloudflare Stream and Bunny.net Stream regardless of which provider is currently active in the site settings.
- **Multi-Source Manifest Fallback**: Shaka Player dynamically attempts candidate manifest sources across configured services and automatically updates poster thumbnails to match the working stream.

---

## [0.0.6] - 2026-10-16

### Added
- Pre-signed client handshake via `/video-stream/prepare-upload.json` supplying `AuthorizationSignature`, `AuthorizationExpire`, `LibraryId`, and `VideoId` headers to `tus-js-client`.

### Fixed
- **Bunny Direct TUS Upload**: Fixed 400/404 errors and 0-byte video entries on Bunny.net by establishing proper pre-signed authentication headers directly on client-side uploads.

---

## [0.0.5] - 2026-10-15

### Added
- **Bunny.net Stream Integration**: Added full support for Bunny.net Stream alongside Cloudflare Stream.
- **Provider Selector**: Added `video_stream_provider` setting with conditional admin UI visibility for provider-specific credentials (Cloudflare Account ID / API Token vs. Bunny Library ID / Hostname / API Key).
- Backend services and routes supporting Bunny video upload and live stream creation.

---

## [0.0.4] - 2026-10-14

### Changed
- Moved the "Keep original file name" configuration exclusively to the Discourse Admin plugin settings panel (`video_stream_keep_original_name`).

### Removed
- Removed the duplicate "Keep original file name" checkbox from the composer video upload modal to simplify the upload experience.

---

## [0.0.3] - 2026-10-14

### Added
- Added an optional "Keep original file name" checkbox in the video upload modal (default off) allowing users to preserve original filenames on Cloudflare Stream.

---

## [0.0.2] - 2026-10-13

### Added
- Added `video_stream_max_duration` setting in Discourse Admin to customize maximum video duration limits (replacing the hardcoded 300-second limit).

---

## [0.0.1] - 2026-10-12

### Added
- Initial release of `discourse-video-stream`.
- Cloudflare Stream integration with resumable client-side video uploads using `tus-js-client`.
- Custom BBCode format `[video-stream id="..."][/video-stream]`.
- Shaka Player UI integration with quality resolution switching and playback speed controls.
- Automatic interception of native video uploads exceeding configured size thresholds.
- Live stream creation modal with RTMPS server credentials and stream key generation.

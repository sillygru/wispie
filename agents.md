# Agent Documentation - wispie Music Player

Local-first Flutter music player (plus a YouTube Music front end). Riverpod 3, `just_audio`, two SQLite files, MVVM/Repository.

## Critical Rules

- **No git write commands.** NEVER run `git checkout`, `git reset`, `git revert`, `git clean`, or any file/branch-discarding operation. Parallel agents work on different files at the same time and destructive git ops destroy their work. Read-only git (`git status`, `git diff`, `git log`) is fine.
- **No building.** Do not run `flutter build` or `flutter run` unless explicitly requested.
- **No emojis** in code, comments, or messages.
- **Client backend belongs in Rust.** Follow [Feature ownership](#feature-ownership) when adding or changing a feature. Keep Dart adapters thin and remove replaced Dart backend implementations after their temporary parity probes pass.
- **No hardcoded user-facing strings.** Every string shown to the user (labels, titles, tooltips, messages, dialogs, semantics labels) must be added to `lib/l10n/app_en.arb` and read through the generated localizations, never inlined in widgets or services. This applies to every new feature and any UI change you touch.
- **English ARB only.** Add and edit strings in `lib/l10n/app_en.arb` only (the `template-arb-file` in `l10n.yaml`). Leave every other `lib/l10n/app_*.arb` file alone unless the user asks for that locale. Enumerate the current ARB files instead of assuming a fixed locale list.
- **ARB descriptions.** Always add a meaningful `@key` description for every user-facing string in `app_en.arb`, explaining its code/UI context. Descriptions belong only in `app_en.arb`; never add `@key` description entries to translated ARB files.
- **Write in the user's language.** If the user is writing in a non-English language, also add the new keys to that language's ARB file, translated into it. If no file for it exists yet, that is the one deliberate case for adding a locale: start `lib/l10n/app_<tag>.arb` from `app_en.arb` with matching keys plus its own `languageNativeName` (nothing else needs wiring; the generated locale list picks it up). Keys stay identical to the template and the template stays English. Only do this for languages the user actually speaks or asks for.
- **`filename` is the primary key for all user data.** Never change this (see Architecture).
- **Comments**: minimal, explain _why_ not _what_. No "// added this" style comments. Keep them short and concise: one or two lines, never a wall of text or a paragraph restating the code.
- **Before finishing any code change:** `dart format .` then `flutter analyze --no-pub`, both clean.

## Testing Policy

NEVER write unit tests after you write code.

- Highly prefer E2E tests as the sole testing mechanism. Use them to verify complex features work. At the end of E2E tests, produce a verifiable and repeatable artifact.
- If you must test a system in isolation, FIRST write all the ways it could fail, THEN write the code.

There are no unit tests in this repo. Do not add `test/` files, `*_test.dart`, or Go `_test.go` files. Verify by running the app end to end and leaving a repeatable artifact.

Probes are temporary files. Write one under `temp/` (gitignored), run it, and delete it; never commit a probe and never add one to `tool/`. A probe runs with `dart run temp/<name>.dart`, prints one line per check, writes its result under `build/`, and exits non-zero on regression. A ported backend implementation is deleted only after its temporary parity probe passes, so no probe is retained as a fallback.

## Verification

CI (`.github/workflows/flutter_tests.yml`; `.github/workflows/server_tests.yml` runs the Go server's checks) gates on, in this order:

```bash
dart format --set-exit-if-changed .   # runs on third_party/ too (~400 files incl. build/)
flutter analyze                       # analysis_options.yaml excludes third_party + platform dirs
```

Note the local Flutter is 3.47.2 while the analyze workflow pins 3.44.2 and the build workflow pins 3.47.2.

`dart format .` walks `build/` (gitignored) and can warn about package resolution there; harmless.

Editing an ARB file is only half the change: run `flutter gen-l10n` afterwards. The generated `lib/l10n/app_localizations*.dart` are committed, so the ARB plus its regenerated files belong in the same commit, and `flutter analyze` fails on a key that was added but never generated.

## Architecture

### Feature ownership

| Feature | Rust core | Flutter or platform code |
| --- | --- | --- |
| Library and user data | SQLite schemas, migrations, queries, and mutations. Library scanning, metadata and content identity, filename-based rename and recovery, search indexing and ranking, favorites, playlists, merged tracks, and queue snapshots. | Folder selection, storage grants and bookmarks, app directory lookup, and binding results to Riverpod and widgets. |
| Playback | Smart Shuffle scoring, queue edits and persistence, merged-version selection, and listening-event rules and aggregation. | Playback engine and plugins, live queue reconciliation with the engine, playhead smoothing, fades and gaps, volume, sleep timers, audio sessions, media controls, background playback, and video drift correction. |
| Media and lyrics | Tag and cover extraction, decoding and analysis, waveform and beat data, decode scheduling, lyric parsing and timing math, and translation provider requests, response parsing, batching, and lyric reassembly. | Platform-only codec and FFmpeg calls, player surfaces, visualizers and spectrum animation, per-frame lyric highlighting, and timing editor controls. |
| Networking and accounts | Provider request and response rules, authentication and signing, cookie import parsing, retry and fallback decisions, and feed ranking. This includes YouTube catalogue and stream resolution. | HTTP I/O, socket lifetimes and cancellation, WebView sign-in, the platform cookie jar, and secure storage. |
| Sync | Registration and recovery exchanges, cryptography, changeset capture and application, conflict resolution, transfer state and checkpoints. | Transport, secure storage, access to platform preferences, lifecycle triggers, and progress reporting. |
| Cache and backup | Cache versions, keys, filenames and budgets, waveform cache writes, eviction and rename rules, backup formats and restore order, and automatic backup eligibility and retention. | Platform paths and permissions, job scheduling, file pickers and share sheets, and notification-cover prefetch order. |
| Presentation and settings | Domain settings and their import and sync rules. Return values and stable identifiers that the UI can render. | UI state, navigation, settings search, animation, accessibility, and localized labels, including missing album and artist names. |

Use Dart for Flutter UI and plugin adapters. Use the platform SDK language for OS integration that requires native code. For features that span both columns, pass platform inputs to Rust and execute the returned operations in the adapter. Keep decisions that affect persisted data, protocol behavior, or the rules of the music library in the core. The Go server in `server/` has its own boundary.

### Two generations of layout (mid-migration)

Legacy: `lib/models/`, `lib/services/`, `lib/providers/`, `lib/theme/`. Newer: `lib/data/`, `lib/domain/`, `lib/presentation/`. Prefer the newer layers for new code, but don't bulk-relocate existing files as a side effect of unrelated work. `lib/domain/services/` holds adapters to the Rust core and Flutter-free client helpers.

### `filename` is the primary key for user data

Every user-data table (`favorite`, `suggestless`, `hidden`, `playlist_song`, `merged_song`, `recommendation_*`, `cover_miss`) keys on the song's **filename**, not a path or synthetic id. Renaming a file outside the app orphans its stats. Merged songs map several filenames to one group id (`AudioPlayerManager._getMergedSiblings`). A merge group is a queue-builder relation only: the queue treats its members as one track so it never schedules two versions, while favourites, play counts, playlist membership and every other per-song signal stay independent.

### Databases

`DatabaseService` (`lib/services/database_service.dart`, `.instance`) owns `wispie_stats.db` (play sessions/events) and `wispie_data.db` (library, playlists, favorites, merged groups, queue snapshots).

Schema and the upgrade ladder are canonical in `rust/wispie_core/src/db.rs`: `DATA_TABLES` / `DATA_INDEXES` (and the `STATS_` equivalents) for fresh creates, plus one `if from < N` block per historical version inside `upgrade()`. Versions are `STATS_VERSION` / `DATA_VERSION`, stamped as `PRAGMA user_version`. Adding a table or column means touching the create path and adding a ladder step; never rewrite an existing step, since a file on some device is sitting at that version. `lib/data/rust/native_database.dart` is the sqflite-shaped adapter every repository talks to. `PRAGMA foreign_keys` stays off: sqflite never enabled it either, and the `REFERENCES` clauses are documentation. Enforcing them aborts a sync apply that deletes a parent row whose local children still exist, and turns every parent `DELETE` into a cascade that skips the tombstones the app writes for the children.

### Playback

`AudioPlayerManager` (~3900 lines) wraps `just_audio` + `just_audio_background` and coordinates the live queue, fades, volume, and stats reporting. Rust owns the shared queue, shuffle, and listening rules. Hot-path state is exposed via `ValueNotifier`s rather than Riverpod, deliberately, to keep rebuilds narrow — don't convert those to providers. Queue mutations serialize through `_queueMutationChain`; keep new queue mutations on that chain.

Linux/Windows swap in `just_audio_media_kit` (see the `isMediaKitDesktop` branch in `main.dart`); they have no `audio_session`/`audio_service` implementation. SQLite needs no per-platform setup: the core links its own copy.

### Shuffle

Rust owns candidate scoring, selection, and smart weights. `lib/domain/services/shuffle_selector.dart` and `smart_weights.dart` adapt Dart models and user settings to the core. Smart is the only mode: the personality picker and its legacy options are gone, and `ShuffleConfig.fromJson` simply ignores their saved keys. The Familiar to Discover slider (`ShuffleConfig.discoveryLevel`) is the only user-facing knob.

### State management

Riverpod 3 `Notifier`/`AsyncNotifier`. `lib/providers/providers.dart` (~2200 lines) is the hub. Derived data belongs in a `Provider` over `songsProvider` + `userDataProvider`, not a duplicated cache.

### Library scanning

`ScannerService` drives the native core (`lib/services/scanner_service.dart` → `lib/data/rust/`): a fast scan writes minimal rows, then metadata enrichment and cover extraction in throttled batches, all on Rust worker threads. `lib/domain/services/media_formats.dart` is the one list of playable extensions — `rust/wispie_core/src/formats.rs` mirrors it, and the scanner, the storage probe and the folder reader all ask it. Video thumbnails go through `FFmpegService`, which is platform-channel and main-thread only. `rust/wispie_core/src/decode_gate.rs` serializes full-file decodes. The adapter in `lib/services/media_decode_gate.dart` acquires a slot before invoking a decoder and releases it afterward.

Sidecar lyrics (`<song>.lrc` / `<song>.ttml`) are discovered by the same walk: `rust/wispie_core/src/lyrics_files.rs` matches on the song's stem, prefers `.lrc` over `.ttml`, converts TTML to LRC, and reports every match so the picker can list them all. The scan marks a row `has_lyrics` from a sidecar, the search index indexes its text, and bulk rename moves the files with the song. Adding a lyrics folder is optional (settings → library → music folders).

### Networking

Use `SharedHttpClient.instance` for pooled outbound HTTP. Keep provider request planning, response interpretation, and retry decisions in Rust. The Dart transport executes the requests and manages sockets. Secrets arrive via `--dart-define`: `TELEMETRY_SECRET` (plus `WISPIE_MUSIC_UTILS_BASE_URL` for the music API).

The YouTube account has no OAuth client and no API quota: it signs InnerTube requests with the user's own web-session cookies (`SAPISIDHASH` over `SAPISID`, implemented in `rust/wispie_core/src/youtube_session.rs`). Sign-in is a WebView on Google's own page (`flutter_inappwebview`), which reads the HttpOnly cookies from the platform store that no JavaScript could see. Google blocks its login form in embedded browsers on some platforms — on macOS it answers "this browser or app may not be secure" almost every time — and Linux has no WebView plugin, so importing a `Cookie` header, `cookies.txt` or cookie JSON is the path that always works; the screen detects the block page and offers the import directly. The WebView UA must match its engine (Safari UA on Apple platforms, Chrome-family on Chromium), because a Chrome UA over WebKit is itself a block signal. `flutter_inappwebview` is CocoaPods-only on macOS, so that platform runs Flutter's mixed mode: `macos/Podfile` stays committed next to the Swift Packages, and `.github/workflows/build.yml` installs the pods before building. Cookies live in secure storage, never in settings, and are dropped on sign-out along with the WebView jar. Response shape is parsed by walking the JSON, not by hardcoding containers, because YouTube reshuffles them: every reader (tracks, containers, account playlists, headers, sort chips, continuations, the import planner) lives in `rust/wispie_core/src/youtube.rs` behind the `youtube` command, and the Dart functions of the same name in `youtube_library.dart` are thin wrappers. Request policy lives in `youtube_http.rs` and `youtube_stream.rs`. Dart sends requests and connects the core to the platform cookie store and response cache.

The same client also reads the **catalogue**, not just the account: `musicSearchAll` keeps the album, playlist and artist rows a search page returns (browse ids starting `MPRE`, `VL`, `UC`), `album()` and `artist()` browse one of them, and an artist page's own sort chips (`parseMusicSortOptions`, which matches any `*sortFilterButton*` node and keeps its label) are sent back as `params`, so most-popular and release-date ordering come from YouTube instead of being guessed out of bylines. `OnlineMusicService` maps all of it to `OnlineTrack` / `OnlineCollection`, which is what the online tab, `youtube_collection_screen.dart` and `youtube_artist_screen.dart` draw. The listener's own feed is ranked in `rust/wispie_core/src/music_feed.rs` behind the `music_feed` command: the taste snapshot, the candidate cleanup (noise markers, placeholder bylines, duration window) and the ordering that lets this device's history outrank the account's shelves. `youtube_music_feed.dart` keeps the models and the same function names as thin wrappers.

Data policy that is easy to regress: catalogue rows ask for a 320-wide still (`upscaleThumbnailUrl(url, size: 320)`), and `CoverPath.renditionUrl` then picks the rendition the drawing box actually needs in *both* directions — a 52dp tile never downloads a 480px or 1280px still, a full-size cover still upgrades. Don't reintroduce a 720 default in a parser. The artwork providers answer in four different shapes, so their rules live in `rust/wispie_core/src/online_meta.rs` behind the `online_meta` command: query cleanup, the Deezer/iTunes/music-utils parsing, the Last.fm page scrape, the thumbnail upgrades and the candidate dedupe order. `online_metadata_service.dart` executes requests and manages in-memory state using request and pacing rules from Rust. `PassiveArtFetcherService` caps a passive art sweep at 80 keys per launch (an explicit fetch stays uncapped), so a first open over a large library is not hundreds of image downloads. Streamed audio fills `OnlineAudioCache` once, so replaying a track costs no network.

## Settings invariants

Adding a settings key means editing `StorageService._settingsKeys` **and** claiming it in `importableSettingsKeys` or `identitySettingsKeys`. Adding a searchable settings row means a `SettingsDestination` in `lib/presentation/screens/settings_registry.dart` plus a matching `searchId:` in the screen.

## UI / Design Standard

- Vibrant color blocking; high-contrast solid fills in large blocks.
- No borders or outlines for separation. Use color blocking, whitespace, layout geometry.
- No gradients for chrome, fills, or text. Gradients are allowed only for cover-art-derived backdrops, legibility scrims, and edge fades (`lib/presentation/cover_gradient/`, `app_screen_header`'s scroll scrim, `components/progressive_edge_fade.dart`).
- Design tokens first: never hardcode hex or pixel sizes. `lib/presentation/tokens/player_tokens.dart` is the source of truth for spacing/radii/motion; `app_tokens.dart` aliases it and adds foreground/status colors; `app_icons.dart` holds icons. Reach for the shared components in `lib/presentation/components/` (`app_surface`, `app_list_row`, `app_chip`, `app_dialog`, `app_sheet`, `app_feedback`) instead of hand-rolling a row or dialog.
- Surface colours come from `context.palette` (`tokens/app_palette.dart`), which derives page, panel, sheet and ink from the cover accent. Never mix a surface colour in a widget. A page coloured by its own cover wraps itself in `AppTheme.forAccent`.
- Solid controls and selected chips are off-white `ink`; the accent is for active text and small marks. The playing row is accent text only, never a filled box.
- Shared kit: `app_round_button`, `app_action_tile`, `selection_marks`, `app_search_field`, `app_section_header` (`large` for content headings), `cover_mosaic`, `library_list_bar`, `player_page_header`, `heading_tabs`, `play_shuffle_row`. Add to these before writing a private copy in a screen.
- The waveform seek bar belongs to the player's cover and lyrics; the queue page has none, and everywhere else uses a thin line.
- Motion: deliberate, token-driven durations and curves (`AppTokens.cStandard`, `dFast`, …). `MotionPolicy.of(context)` is the one read for reduced motion; duration tokens live in `PlayerTokens`/`MotionTokens`.
- Feedback and scroll chrome are shared, not per screen: `appSnack(...)`/`AppToasts` is the only snackbar path, and `MotionScrollBehavior` (`lib/presentation/motion/motion_physics.dart`) wraps every scrollable in `AppScrollbar`. Don't hand-roll a `showSnackBar` or a `Scrollbar`.
- Semantic widgets (`ListTile`, `IconButton`), proper labels, managed focus.
- `UnifiedPlayerScreen` picks one of two player designs around three panes (`lib/presentation/screens/player/`: lyrics / now-playing / queue). Keep chrome out of the panes. On phones both designs use `player_stage.dart`: one page whose pieces exist once and travel between the cover, the lyrics and the queue. `player_stage_layout.dart` places every piece for any mix of the three and only repaints, so nothing may be laid out per frame. Open a pane through `PlayerShellState.goToPane`, never by driving its controllers; moves are springs and must stay interruptible.
- Pages open with `context.pushApp` or `AppPageRoute`, never `MaterialPageRoute`. Each shell tab has its own navigator (`routes/shell_tab_navigator.dart`); a page that implements `ShellPage` opens inside it, under the dock, and any other page covers the shell. Sheets use the root navigator.
- On phones YouTube is the second page of the library tab (`screens/library_hub.dart`), not a dock destination. Wide windows keep it in the rail.
- On phones, album, artist and playlist pages are built from `cover_gradient/phone_detail.dart`; wide layouts keep their own body in `gradient_detail_screen.dart`.
- Theme changes land in one frame. Do not animate a `Theme` or an inherited accent: every step rebuilds the whole screen. Fade a backdrop instead (`AmbientLayer`).
- Shell tabs stay mounted. Keep their wrapper widgets the same whether active or not, or the page is rebuilt from scratch on every switch.
- Icons are drawn by `AppIcon` from cached paths. Never use the package's `HugeIcon`, which reparses an SVG for each colour.

Before returning UI code: no borders used for separation, no gradients outside the allowed cases, all styling from tokens, animations deliberate.

## Release

`git tag v2.4.0-release && git push origin v2.4.0-release` (the version in `pubspec.yaml`) triggers `release-draft.yml`, which reuses a successful `ci-builds.yml` run for the tagged commit when possible and otherwise builds all eight release assets (Android arm64 + armv7, Linux x86_64 AppImage, unsigned iOS IPA, macOS arm64 + x64, Windows portable + setup), then creates a **private draft** release for manual review. Write the release description in `packaging/release-notes/v<version>.md` before tagging; the workflow uses it as the draft body and titles the draft `Wispie v<version>`. The desktop client reads its version from `pubspec.yaml` too. Keep the existing artifact names and ordering. The jobs in `build.yml` package `wispie_desktop` on native Linux, Windows, and macOS runners. Android and iOS build with Flutter.

## Quick Reference

| Concern | File |
| --- | --- |
| Playback | `lib/services/audio_player_manager.dart` |
| Library state | `lib/providers/providers.dart` -> `songsProvider` |
| User data | `lib/providers/user_data_provider.dart` |
| Schema + migrations | `rust/wispie_core/src/db.rs` |
| Database access | `lib/services/database_service.dart` |
| Search | `lib/domain/services/search_service.dart` |
| Library logic | `lib/services/library_logic.dart` |
| Track numbers for sorting | `lib/services/track_positions.dart` |
| Scanning | `lib/services/scanner_service.dart` |
| Shuffle | `lib/domain/services/shuffle_selector.dart` |
| Player UI shell | `lib/presentation/screens/unified_player_screen.dart` |
| YouTube catalogue (search, album, artist) | `lib/domain/services/youtube_library.dart` |
| YouTube playback resolution | `lib/services/youtube_service.dart` |
| Online catalogue -> UI models | `lib/services/online_music_service.dart` |
| Online tab | `lib/presentation/screens/online_screen.dart` |
| Album / playlist / artist screens | `lib/presentation/screens/youtube_collection_screen.dart`, `youtube_artist_screen.dart` |
| Settings registry | `lib/presentation/screens/settings_registry.dart` |
| Temporary probes | `temp/*.dart` (gitignored, deleted after use) |
| Shared components | `lib/presentation/components/` |
| Design tokens | `lib/presentation/tokens/` |

### Structure

```
lib/
├── main.dart        # entrypoint, platform branch, service init order
├── services/        # legacy layer + platform channels, FFmpeg, scanning
├── providers/       # Riverpod state
├── models/          # core entities (song, playlist, queue item)
├── domain/          # models, value objects, and core adapters
├── data/            # database bindings and repositories
└── presentation/    # screens/ (player/ subdir), widgets/, components/, tokens/, routes/
server/              # self-hostable Go sync server (stores opaque encrypted blobs)
tool/                # rust build script + icon generator
temp/                # throwaway parity probes, never committed
third_party/         # vendored deps, wired via dependency_overrides
```

## Rust desktop (GPUI)

The desktop-only client lives in `rust/wispie_desktop/` and links directly to
`wispie_core` in the same Cargo workspace. Keep GPUI and desktop audio
dependencies in the desktop crate. The workspace defaults to `wispie_core`
so Flutter's Rust build commands keep targeting the core.

From the repository root:

```sh
cargo run --locked --manifest-path rust/Cargo.toml -p wispie_desktop
cargo clippy --locked --manifest-path rust/Cargo.toml -p wispie_desktop --all-targets -- -D warnings
```

Use a recent stable Rust toolchain. macOS uses Xcode and its command-line tools.
Linux needs the GPUI Wayland or X11 build dependencies and the ALSA development
library. Windows uses the MSVC toolchain.

When the desktop needs a rule `wispie_core` already implements (sorting, grouping,
ranking, shuffle, search, anything Flutter also reaches through the core), call the core,
adding a typed API there if only a JSON command exists. Don't write a second copy in the
desktop crate; keep only GPUI and desktop audio code there.

The desktop client uses `wispie_core::Library::open_local` to open
`wispie_data.db` and `wispie_stats.db` in Flutter's existing Documents-based
`wispie/` directory. On macOS, prefer the existing
`com.sillygru.wispie` sandbox library when present. Run the shared SQLite
schema upgrades and writes in place. A fresh install creates the databases
in Documents. Favorites use the shared filename-based mutation and sync
stamping. Music folders added through the picker, window state, and volume
persist in Flutter's desktop preference store. Saved folders are browsed
alongside the shared SQLite library.

Append `-- --check-library` to open the library and print the resolved path and
counts. This uses the same schema upgrades as launching the app. Append
`-- --folder /path/to/music` to browse a folder for the current session. Desktop
UI strings use the `desktop*` entries in `lib/l10n/app_en.arb`, generated into
Rust constants by the desktop crate's build script.

Desktop sync (`src/sync/`) shares the database and the `sync_*` preferences with
the Flutter app, so both must agree on their names and types. The account key and
tokens live only in the system keychain (`src/secrets.rs`), with no plaintext
fallback; each app has its own entry. Steps, retries, crypto and record rules come
from `wispie_core` (`sync_workflow`, `sync_transport`, `sync_crypto`,
`Library::sync_*`). Network work runs through `http::worker`, never on GPUI's
background threads. To test it, run two instances with separate `HOME`s against
`server/` on localhost.

## Rust core (`rust/`)

The implementation lives in `rust/wispie_core/`. The Dart bindings in
`lib/data/rust/` call the core through the C ABI.

Player ticks and animation updates stay in Dart. Resolve lyric timings in Rust
when the lyrics change, then read those timings in Dart for highlighting. Cover
rendition selection uses a dedicated ABI entry point for frequent calls.
Use the existing command or typed Rust API when extending a workflow.

### Build

```bash
dart run tool/rust/build.dart host          # this machine, for probes
dart run tool/rust/build.dart android arm64-v8a
dart run tool/rust/build.dart apple macos   # universal .a plus link xcconfig
dart run tool/rust/build.dart apple ios
dart run tool/rust/build.dart linux
dart run tool/rust/build.dart windows
```

`flutter build linux/windows` runs the matching command through CMake, Android
through the Gradle `buildRustCore` task, and CI runs the Apple ones before
`flutter build`. A local Android/Linux/Windows build therefore needs a Rust
toolchain too. The Apple xcconfig uses `-force_load`, not `-l`: Dart looks the
symbols up at runtime, so a plain `-l` lets the linker drop the archive member
and the app ships without a core.

### Checks: no full compilation

Treat `cargo check` as the Rust equivalent of `flutter analyze`: run that, not a
release build. **Do not run `cargo build --release` or any cross-target build
unless the task actually needs the artifact** (a probe that loads it, a packaging
fix). Those compile the whole dependency tree and take minutes.

```bash
dart run tool/rust/build.dart check   # fmt --check, clippy -D warnings, check
```

`cargo fmt --all` before finishing. CI runs the same three checks in
`rust_checks.yml`, so a clippy warning fails the build.

### Invariants

- `rust/wispie_core/src/formats.rs` mirrors `media_formats.dart` and
  `Song.videoExtensions`.
- The wire format is additive. Adding a JSON field is fine, changing or removing
  one is not: bump `ABI_VERSION` (Rust) and `WispieCore.abiVersion` (Dart) together.
- No panic may cross the FFI boundary. Per-file work is wrapped in `catch_unwind`.
- Covers are content-addressed (`c_<sha1>`) and written atomically, which is why
  the Rust path needs no file locks. Existing caches depend on that hash.

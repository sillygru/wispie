use std::{env, fs, path::PathBuf};

/// The release number from `pubspec.yaml`, without its channel and build suffixes.
fn app_version() -> String {
    let source = "../../pubspec.yaml";
    println!("cargo:rerun-if-changed={source}");
    let pubspec = fs::read_to_string(source).expect("read Wispie's pubspec");
    let version = pubspec
        .lines()
        .find_map(|line| line.strip_prefix("version:"))
        .expect("version in pubspec.yaml")
        .trim();
    let end = version.find(['-', '+']).unwrap_or(version.len());
    version[..end].to_owned()
}

fn main() {
    let version = app_version();
    let source = "../../lib/l10n/app_en.arb";
    println!("cargo:rerun-if-changed={source}");
    let arb = fs::read_to_string(source).expect("read Wispie's English ARB");
    let labels: serde_json::Map<String, serde_json::Value> =
        serde_json::from_str(&arb).expect("parse Wispie's English ARB");
    let mut generated = String::new();

    for (key, value) in labels {
        let key = match key.as_str() {
            "actionCancel" => "Cancel",
            "aboutVersion" => "AppVersion",
            "libraryAll" => "SearchAll",
            "gradientDetailSongs" => "SearchSongs",
            "searchFilterArtists" => "SearchArtists",
            "gradientDetailAlbums" => "SearchAlbums",
            "profileShuffleSection" => "Shuffle",
            "profileSmart" => "SmartShuffle",
            "profileFamiliar" => "ShuffleFamiliar",
            "profileDiscover" => "ShuffleDiscover",
            "profileFamiliarToDiscover" => "ShuffleDiscovery",
            "playbackShuffleRecentTitle" => "ShuffleRecent",
            "playbackShuffleRecentSubtitle" => "ShuffleRecentDescription",
            "playbackShuffleSpacingTitle" => "ShuffleSpacing",
            "playbackShuffleSpacingSubtitle" => "ShuffleSpacingDescription",
            "transportRepeatOff" => "RepeatOff",
            "transportRepeatAll" => "RepeatAll",
            "transportRepeatOne" => "RepeatOne",
            "historyDayToday" => "Today",
            "historyDayYesterday" => "Yesterday",
            "actionSearch" => "SearchAction",
            "metadataTitleLabel" => "TrackTitle",
            "metadataArtistLabel" => "TrackArtist",
            "metadataAlbumArtistLabel" => "MetadataAlbumArtist",
            "metadataGenreLabel" => "MetadataGenre",
            "metadataReleaseDateLabel" => "MetadataDate",
            "metadataReleaseDateHint" => "MetadataDateHint",
            "metadataReleaseDateInvalid" => "MetadataDateInvalid",
            "metadataTrackNumberLabel" => "MetadataTrack",
            "metadataDiscNumberLabel" => "MetadataDisc",
            "metadataPositionHint" => "MetadataPositionHint",
            "metadataPositionInvalid" => "MetadataPositionInvalid",
            "metadataNoOnlineMatch" => "MetadataNoMatch",
            "lyricsFindTitle" => "FindLyrics",
            "lyricsFindOnline" => "FindLyricsOnline",
            "lyricsNoResults" => "LyricsNoResults",
            "lyricsSearchFailed" => "LyricsSearchFailed",
            "lyricsPlainText" => "LyricsPlainText",
            "lyricsBadgeWordSync" => "LyricsBadgeWord",
            "lyricsBadgeLineSync" => "LyricsBadgeLine",
            "lyricsBadgePlain" => "LyricsBadgePlain",
            "lyricsBadgeInstrumental" => "LyricsBadgeInstrumental",
            "lyricsTimingTitle" => "LyricsTiming",
            "lyricsTimingReset" => "LyricsTimingReset",
            "lyricsTimingSeconds" => "LyricsTimingSeconds",
            "storageSizeKb" => "SizeKb",
            "storageSizeMb" => "SizeMb",
            "storageSizeGb" => "SizeGb",
            "bulkSelectAll" => "SelectAll",
            "songMenuTasteMatch" => "InfoTaste",
            "songMenuPercent" => "InfoPercent",
            "songMenuStatCompletion" => "InfoHeard",
            "songMenuStatSkips" => "InfoSkipped",
            "songMenuNever" => "InfoNever",
            "songMenuRank" => "InfoRank",
            "songMenuFactFormat" => "InfoFormat",
            "songMenuFactAdded" => "InfoAdded",
            "songMenuFactGenre" => "InfoGenre",
            "songMenuFactLyrics" => "InfoLyrics",
            "songMenuFactYes" => "InfoLyricsAvailable",
            "songMenuFactNo" => "InfoLyricsNone",
            "actionCreate" => "Create",
            "actionDelete" => "Delete",
            "actionChange" => "Change",
            "setupContinue" => "Continue",
            "settingsPageSyncTitle" => "Sync",
            // For controls only the Flutter app has.
            "syncSignedIn"
            | "syncConnected"
            | "syncLogOutAndChange"
            | "syncMergeDeviceHint"
            | "syncChangeServer"
            | "syncChangeServerHint"
            | "syncChangeServerBody"
            | "syncOverwriteCloudCheckbox"
            | "syncReplaceDeviceCheckbox"
            | "syncAuthUnexpectedError"
            | "syncPhaseSigningIn"
            | "syncPhaseError"
            | "syncServerUrl"
            | "syncResetDefault" => continue,
            // The sync wording is the Flutter app's, so both clients describe one feature alike.
            sync if sync.starts_with("sync") => sync,
            // Mix names are saved into the shared database, so both clients use one string.
            mix if mix.starts_with("recommendationMix") => &mix["recommendation".len()..],
            _ => match key.strip_prefix("desktop") {
                Some(key) => key,
                None => continue,
            },
        };
        let Some(value) = value.as_str() else {
            continue;
        };
        let mut name = String::new();
        for (index, ch) in key.chars().enumerate() {
            if index > 0 && ch.is_ascii_uppercase() {
                name.push('_');
            }
            name.push(ch.to_ascii_uppercase());
        }
        let value = if name == "APP_VERSION" {
            value.replace("{version}", &version)
        } else {
            value.to_owned()
        };
        generated.push_str(&format!("pub const {name}: &str = {value:?};\n"));
    }

    let output = PathBuf::from(env::var_os("OUT_DIR").expect("Cargo output directory"));
    fs::write(output.join("labels.rs"), generated).expect("generate desktop labels");

    // GPUI loads icon resource 1 for the taskbar and every window.
    println!("cargo:rerun-if-changed=wispie.rc");
    println!("cargo:rerun-if-changed=../../windows/runner/resources/app_icon.ico");
    if env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("windows") {
        embed_resource::compile("wispie.rc", embed_resource::NONE)
            .manifest_optional()
            .expect("embed the Windows app icon");
    }
}

use std::{env, fs, path::PathBuf};

fn main() {
    let source = "../../lib/l10n/app_en.arb";
    println!("cargo:rerun-if-changed={source}");
    let arb = fs::read_to_string(source).expect("read Wispie's English ARB");
    let labels: serde_json::Map<String, serde_json::Value> =
        serde_json::from_str(&arb).expect("parse Wispie's English ARB");
    let mut generated = String::new();

    for (key, value) in labels {
        let key = match key.as_str() {
            "actionCancel" => "Cancel",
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

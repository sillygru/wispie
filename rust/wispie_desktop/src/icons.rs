use std::borrow::Cow;

use gpui::{AssetSource, Result, SharedString};
use gpui_component::Icon;

// Hugeicons stroke-rounded paths used by Flutter's AppIcons.
macro_rules! icons {
    ($($icon:ident => $path:literal),+ $(,)?; $($served:literal),* $(,)?) => {
        #[derive(Clone, Copy)]
        pub enum Glyph { $($icon),+ }

        impl Glyph {
            pub fn icon(self) -> Icon {
                Icon::empty().path(match self { $(Self::$icon => $path),+ })
            }
        }

        impl AssetSource for DesktopAssets {
            fn load(&self, path: &str) -> Result<Option<Cow<'static, [u8]>>> {
                Ok(match path {
                    $($path => Some(Cow::Borrowed(include_bytes!(concat!("../", $path)))),)+
                    $($served => Some(Cow::Borrowed(include_bytes!(concat!("../", $served)))),)*
                    _ => None,
                })
            }

            fn list(&self, prefix: &str) -> Result<Vec<SharedString>> {
                Ok([$($path),+ $(, $served)*].into_iter()
                    .filter(|path| path.starts_with(prefix))
                    .map(SharedString::from)
                    .collect())
            }
        }
    };
}

pub struct DesktopAssets;

icons! {
    Play => "icons/play.svg",
    Pause => "icons/pause.svg",
    Previous => "icons/previous.svg",
    Next => "icons/next.svg",
    Favorite => "icons/favorite.svg",
    FavoriteFilled => "icons/favorite-filled.svg",
    VolumeHigh => "icons/volume-high.svg",
    VolumeLow => "icons/volume-low.svg",
    VolumeOff => "icons/volume-off.svg",
    Settings => "icons/settings.svg",
    Library => "icons/library.svg",
    Music => "icons/music.svg",
    Album => "icons/album.svg",
    Lyrics => "icons/lyrics.svg",
    Panel => "icons/panel.svg",
    Queue => "icons/queue.svg",
    Playlist => "icons/playlist.svg",
    Folder => "icons/folder.svg",
    FolderAdd => "icons/folder-add.svg",
    Refresh => "icons/refresh.svg",
    Cloud => "icons/cloud.svg",
    Search => "icons/search.svg",
    ArrowUp => "icons/arrow-up.svg",
    ArrowDown => "icons/arrow-down.svg",
    ArrowRight => "icons/arrow-right.svg",
    ArrowLeft => "icons/arrow-left.svg",
    Home => "icons/home.svg",
    Artist => "icons/artist.svg",
    Remove => "icons/remove.svg",
    Shuffle => "icons/shuffle.svg",
    Sort => "icons/sort.svg",
    SortAscending => "icons/sort-ascending.svg",
    Stats => "icons/stats.svg",
    Clock => "icons/clock.svg",
    Calendar => "icons/calendar.svg",
    Layout => "icons/layout.svg",
    Discover => "icons/discover.svg",
    Delete => "icons/delete.svg",
    Add => "icons/plus.svg",
    Check => "icons/check.svg",
    ChevronRight => "icons/chevron-right.svg",
    Hide => "icons/hide.svg",
    BrokenHeart => "icons/broken-heart.svg",
    Repeat => "icons/repeat.svg",
    RepeatOne => "icons/repeat-one.svg",
    Timer => "icons/timer.svg",
    Edit => "icons/edit.svg",
    History => "icons/history.svg",
    Merge => "icons/merge.svg",
    Info => "icons/info.svg",
    Star => "icons/star.svg",
    StarFilled => "icons/star-filled.svg",
    Close => "icons/close.svg",
    Tune => "icons/tune.svg",
    Minus => "icons/minus.svg",
    Image => "icons/image.svg",
    Crop => "icons/crop.svg",
    Download => "icons/download.svg",
    GlobalSearch => "icons/global-search.svg";
    // The dropdown caret, which gpui-component loads by name, as it does the close icon.
    "icons/chevron-down.svg",
}

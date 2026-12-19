use std::borrow::Cow;

use gpui::{AssetSource, Result, SharedString};
use gpui_component::Icon;

// Hugeicons stroke-rounded paths used by Flutter's AppIcons.
macro_rules! icons {
    ($($icon:ident => $path:literal),+ $(,)?) => {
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
                    _ => None,
                })
            }

            fn list(&self, prefix: &str) -> Result<Vec<SharedString>> {
                Ok([$($path),+].into_iter()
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
    Streak => "icons/streak.svg",
    Calendar => "icons/calendar.svg",
    Layout => "icons/layout.svg",
    Plays => "icons/plays.svg",
    Skip => "icons/skip.svg",
    Discover => "icons/discover.svg",
}

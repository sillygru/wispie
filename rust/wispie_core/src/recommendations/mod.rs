//! Personal recommendation mixes. `db::mixes` loads the library and the history and
//! writes the playlists; this module only decides what goes in each mix.

mod engine;
mod graph;
mod profile;

pub use engine::Engine;
pub(crate) use profile::{Catalog, CatalogTrack, Profile};

use serde::Deserialize;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Recommendation {
    /// The best of everything for this listener right now, on Home.
    QuickPicks,
    /// What has been on heavy rotation the last few weeks.
    OnRepeat,
    /// The songs that have lasted, with the ones now skipped left out.
    TopHits,
    /// New additions ranked by how well they fit the listener.
    FreshFinds,
    /// Long-loved songs that have not come up in a month or more.
    ForgottenFavorites,
    /// Songs heard once or twice that deserve another go.
    QuickRefresh,
    /// Unheard songs that sit close to the listener's taste.
    DeepCuts,
    /// A rotating artist of the day plus the artists played alongside them.
    ArtistMix,
    /// What this listener reaches for at this time of day.
    RightNow,
    /// More like the last listening session.
    KeepGoing,
}

#[derive(Deserialize)]
pub struct RecommendationRefresh {
    pub now: f64,
    pub updated: Option<f64>,
    #[serde(default)]
    pub empty: bool,
    #[serde(default)]
    pub force: bool,
    #[serde(default)]
    pub pinned: bool,
    #[serde(default)]
    pub playing: bool,
    #[serde(default)]
    pub removed: bool,
    /// Minutes east of UTC, for the mixes tied to the time of day.
    #[serde(default)]
    pub offset_minutes: i32,
}

const HOUR: f64 = 3600.0;
const DAY: f64 = 86_400.0;

impl Recommendation {
    /// Every mix, in the order they are built: the ones that define a listener's
    /// core go first, so the discovery mixes can steer around what they took.
    pub const ALL: [Self; 10] = [
        Self::QuickPicks,
        Self::OnRepeat,
        Self::TopHits,
        Self::ArtistMix,
        Self::KeepGoing,
        Self::RightNow,
        Self::ForgottenFavorites,
        Self::FreshFinds,
        Self::QuickRefresh,
        Self::DeepCuts,
    ];

    /// The playlist id the mix is stored under.
    pub fn id(self) -> &'static str {
        match self {
            Self::QuickPicks => "quick_picks",
            Self::OnRepeat => "on_repeat",
            Self::TopHits => "top_hits",
            Self::FreshFinds => "fresh_finds",
            Self::ForgottenFavorites => "forgotten_favorites",
            Self::QuickRefresh => "quick_refresh",
            Self::DeepCuts => "deep_cuts",
            Self::ArtistMix => "artist_mix",
            Self::RightNow => "right_now",
            Self::KeepGoing => "keep_going",
        }
    }

    pub fn from_id(id: &str) -> Option<Self> {
        Self::ALL.into_iter().find(|kind| kind.id() == id)
    }

    /// Whether this mix should be rebuilt now.
    pub fn is_due(self, refresh: &RecommendationRefresh) -> bool {
        if refresh.removed || refresh.pinned || refresh.playing {
            return false;
        }
        if refresh.force || refresh.empty {
            return true;
        }
        let Some(updated) = refresh.updated else {
            return true;
        };
        let age = refresh.now - updated;
        match self {
            // Follows the listener's latest session, so it goes stale within hours.
            Self::KeepGoing => age > 3.0 * HOUR,
            // Rebuilt as the day moves from night to morning to afternoon to evening.
            Self::RightNow => {
                let offset = refresh.offset_minutes as f64 * 60.0;
                age > DAY
                    || (age > 10.0 * 60.0
                        && engine::daypart_at(updated, offset)
                            != engine::daypart_at(refresh.now, offset))
            }
            _ => age > DAY,
        }
    }
}

//! A track similarity graph over shared artist, related artists, album, genre, co-play
//! and the listener's own playlists. Propagating seed weights through it answers
//! "what else here is like the songs this listener already chose".

/// Indexed track features, all as slots into the graph's buckets.
pub(super) struct Node {
    pub artist: usize,
    pub album: Option<usize>,
    pub genres: Vec<usize>,
    pub playlists: Vec<usize>,
}

pub(super) struct Graph {
    pub nodes: Vec<Node>,
    pub artists: Vec<Vec<usize>>,
    pub albums: Vec<Vec<usize>>,
    pub genres: Vec<Vec<usize>>,
    pub playlists: Vec<Vec<usize>>,
    /// track -> (track, 0..1), from listens that followed each other in a session.
    pub co_play: Vec<Vec<(usize, f64)>>,
    /// artist -> (artist, 0..1), the same at artist level.
    pub artist_co_play: Vec<Vec<(usize, f64)>>,
}

/// How much each kind of likeness counts. Channels with no signal in this library
/// drop out and the rest share their weight.
const ARTIST: f64 = 0.28;
const RELATED_ARTIST: f64 = 0.14;
const ALBUM: f64 = 0.10;
const GENRE: f64 = 0.14;
const CO_PLAY: f64 = 0.22;
const PLAYLIST: f64 = 0.12;

impl Graph {
    /// 0..1 likeness of every track to the weighted seeds. A track's own seed weight
    /// never counts toward itself, so a seed scores only by what it shares with others.
    pub fn propagate(&self, seeds: &[f64]) -> Vec<f64> {
        let count = self.nodes.len();
        if count == 0 || seeds.iter().all(|seed| *seed <= 0.0) {
            return vec![0.0; count];
        }
        let artist_sum = bucket_sums(&self.artists, seeds);
        let album_sum = bucket_sums(&self.albums, seeds);
        let genre_sum = bucket_sums(&self.genres, seeds);
        let playlist_sum = bucket_sums(&self.playlists, seeds);
        let artist_level: Vec<f64> = artist_sum
            .iter()
            .zip(&self.artists)
            .map(|(sum, members)| sum / (members.len().max(1) as f64).sqrt())
            .collect();
        let mut related_level = vec![0.0; self.artists.len()];
        for (source, targets) in self.artist_co_play.iter().enumerate() {
            if artist_level[source] <= 0.0 {
                continue;
            }
            for &(target, weight) in targets {
                related_level[target] += weight * artist_level[source];
            }
        }
        let mut co = vec![0.0; count];
        for (source, targets) in self.co_play.iter().enumerate() {
            if seeds[source] <= 0.0 {
                continue;
            }
            for &(target, weight) in targets {
                co[target] += weight * seeds[source];
            }
        }

        let leave_out = |sum: f64, size: usize, own: f64| -> f64 {
            ((sum - own).max(0.0)) / (size.max(1) as f64).sqrt()
        };
        let mut channels = [
            (ARTIST, vec![0.0; count]),
            (RELATED_ARTIST, vec![0.0; count]),
            (ALBUM, vec![0.0; count]),
            (GENRE, vec![0.0; count]),
            (CO_PLAY, co),
            (PLAYLIST, vec![0.0; count]),
        ];
        for (index, node) in self.nodes.iter().enumerate() {
            let own = seeds[index].max(0.0);
            channels[0].1[index] = leave_out(
                artist_sum[node.artist],
                self.artists[node.artist].len(),
                own,
            );
            channels[1].1[index] = related_level[node.artist];
            if let Some(album) = node.album {
                channels[2].1[index] = leave_out(album_sum[album], self.albums[album].len(), own);
            }
            if !node.genres.is_empty() {
                // The best shared genre leads; the average keeps one stray tag from
                // carrying a song that is otherwise far from the seeds.
                let values: Vec<f64> = node
                    .genres
                    .iter()
                    .map(|&genre| leave_out(genre_sum[genre], self.genres[genre].len(), own))
                    .collect();
                let best = values.iter().copied().fold(0.0, f64::max);
                let mean = values.iter().sum::<f64>() / values.len() as f64;
                channels[3].1[index] = 0.6 * best + 0.4 * mean;
            }
            channels[5].1[index] = node
                .playlists
                .iter()
                .map(|&playlist| {
                    leave_out(playlist_sum[playlist], self.playlists[playlist].len(), own)
                })
                .fold(0.0, f64::max);
        }

        let mut total_weight = 0.0;
        let mut out = vec![0.0; count];
        for (weight, values) in &mut channels {
            let peak = values.iter().copied().fold(0.0, f64::max);
            if peak <= 0.0 {
                continue;
            }
            total_weight += *weight;
            for (slot, value) in out.iter_mut().zip(values.iter()) {
                // Square root flattens the long tail so a strong second channel can
                // lift a song a single dominant channel missed.
                *slot += *weight * (value / peak).sqrt();
            }
        }
        if total_weight > 0.0 {
            for slot in &mut out {
                *slot /= total_weight;
            }
        }
        out
    }

    /// Weight of the co-play edge from `from` to `to`, either direction.
    pub fn co_play_between(&self, from: usize, to: usize) -> f64 {
        let find = |a: usize, b: usize| {
            self.co_play[a]
                .iter()
                .find(|(target, _)| *target == b)
                .map_or(0.0, |(_, weight)| *weight)
        };
        find(from, to).max(find(to, from))
    }

    pub fn artists_related(&self, from: usize, to: usize) -> f64 {
        let find = |a: usize, b: usize| {
            self.artist_co_play[a]
                .iter()
                .find(|(target, _)| *target == b)
                .map_or(0.0, |(_, weight)| *weight)
        };
        find(from, to).max(find(to, from))
    }

    pub fn share_genre(&self, a: usize, b: usize) -> bool {
        self.nodes[a]
            .genres
            .iter()
            .any(|genre| self.nodes[b].genres.contains(genre))
    }
}

fn bucket_sums(buckets: &[Vec<usize>], seeds: &[f64]) -> Vec<f64> {
    buckets
        .iter()
        .map(|members| members.iter().map(|&index| seeds[index].max(0.0)).sum())
        .collect()
}

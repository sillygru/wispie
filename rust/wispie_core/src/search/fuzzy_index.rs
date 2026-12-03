use std::collections::HashMap;

use crate::model::FuzzyField;

use super::words;

const FIELDS: [FuzzyField; 3] = [FuzzyField::Songs, FuzzyField::Artists, FuzzyField::Albums];
const MAX_EDITS: usize = 2;
const MISS: u8 = (MAX_EDITS + 1) as u8;

#[derive(Default)]
pub(super) struct FuzzyIndex {
    words: Vec<(Box<[u16]>, usize)>,
    tracks: Vec<[Option<Box<[usize]>>; 3]>,
}

impl FuzzyIndex {
    pub(super) fn new<S: AsRef<str>>(fields: impl IntoIterator<Item = [S; 3]>) -> Self {
        let mut lexicon: HashMap<Box<[u16]>, usize> = HashMap::new();
        let tracks = fields
            .into_iter()
            .map(|fields| {
                fields.map(|text| {
                    let text = text.as_ref();
                    (!text.is_empty()).then(|| {
                        words(text)
                            .map(|word| {
                                let id = lexicon.len();
                                *lexicon.entry(word.encode_utf16().collect()).or_insert(id)
                            })
                            .collect()
                    })
                })
            })
            .collect();
        let mut words: Vec<_> = lexicon.into_iter().collect();
        words.sort_unstable_by(|a, b| a.0.cmp(&b.0));
        Self { words, tracks }
    }

    pub(super) fn query<'a>(&self, tokens: impl IntoIterator<Item = &'a str>) -> FuzzyQuery<'_> {
        FuzzyQuery {
            index: self,
            costs: tokens
                .into_iter()
                .map(|token| self.word_costs(token))
                .collect(),
        }
    }

    fn word_costs(&self, token: &str) -> Vec<u8> {
        let token: Vec<_> = token.encode_utf16().collect();
        let len = token.len();
        let mut costs = vec![MISS; self.words.len()];
        if len <= 3 {
            let start = self
                .words
                .partition_point(|(word, _)| word.as_ref() < &token);
            for (_, id) in self.words[start..]
                .iter()
                .take_while(|(word, _)| word.starts_with(&token))
            {
                costs[*id] = 0;
            }
            return costs;
        }

        let limit = if len <= 7 { 1 } else { MAX_EDITS };
        let mut rows = vec![DistanceRow::EMPTY; len + 1];
        for (i, value) in rows[0].values.iter_mut().enumerate().take(limit + 1) {
            *value = i as u8;
        }
        let mut previous = &[][..];
        let mut at = 0;
        while let Some((word, id)) = self.words.get(at) {
            let head = &word[..len.min(word.len())];
            let common = head
                .iter()
                .zip(previous)
                .take_while(|(a, b)| a == b)
                .count();
            let mut used = common;
            for depth in common + 1..=head.len() {
                rows[depth] = distance_row(&rows, head, &token, depth, limit);
                used = depth;
                if rows[depth]
                    .values
                    .iter()
                    .all(|&value| value as usize > limit)
                {
                    break;
                }
            }
            if rows[used]
                .values
                .iter()
                .all(|&value| value as usize > limit)
            {
                // All words with this prefix would reproduce the same failed row.
                let rejected = &head[..used];
                at += 1 + self.words[at + 1..]
                    .partition_point(|(word, _)| word.starts_with(rejected));
                previous = &rejected[..used - 1];
                continue;
            }

            costs[*id] = rows[used].get(len);
            previous = head;
            at += 1;
        }
        costs
    }
}

pub(super) struct FuzzyQuery<'a> {
    index: &'a FuzzyIndex,
    costs: Vec<Vec<u8>>,
}

impl FuzzyQuery<'_> {
    pub(super) fn matches<'a>(
        &'a self,
        fields: [bool; 3],
        include: impl Fn(usize) -> bool + 'a,
    ) -> impl Iterator<Item = (usize, FuzzyField, usize)> + 'a {
        self.index
            .tracks
            .iter()
            .enumerate()
            .filter_map(move |(index, track)| {
                if !include(index) {
                    return None;
                }
                FIELDS
                    .into_iter()
                    .zip(fields)
                    .zip(track)
                    .find_map(|((field, enabled), words)| {
                        if !enabled {
                            return None;
                        }
                        let words = words.as_deref()?;
                        let cost = self.costs.iter().try_fold(0, |sum, costs| {
                            let best = words.iter().map(|&id| costs[id]).min().unwrap_or(MISS);
                            (best < MISS).then_some(sum + best as usize)
                        })?;
                        Some((index, field, cost * 10 + field.rank() as usize))
                    })
            })
    }
}

// Banded optimal string alignment over UTF-16, matching Flutter's edit rules.
#[derive(Clone, Copy)]
struct DistanceRow {
    start: usize,
    values: [u8; 2 * MAX_EDITS + 1],
}

impl DistanceRow {
    const EMPTY: Self = Self {
        start: 0,
        values: [MISS; 2 * MAX_EDITS + 1],
    };

    fn get(self, column: usize) -> u8 {
        column
            .checked_sub(self.start)
            .and_then(|offset| self.values.get(offset))
            .copied()
            .unwrap_or(MISS)
    }
}

fn distance_row(
    rows: &[DistanceRow],
    word: &[u16],
    token: &[u16],
    depth: usize,
    limit: usize,
) -> DistanceRow {
    let start = depth.saturating_sub(limit);
    let mut row = DistanceRow {
        start,
        ..DistanceRow::EMPTY
    };
    for column in start..=(depth + limit).min(token.len()) {
        let previous = rows[depth - 1];
        let value = if column == 0 {
            depth as u8
        } else {
            let substitution =
                previous.get(column - 1) + u8::from(word[depth - 1] != token[column - 1]);
            let mut best = substitution
                .min(previous.get(column) + 1)
                .min(row.get(column - 1) + 1);
            if depth >= 2
                && column >= 2
                && word[depth - 1] == token[column - 2]
                && word[depth - 2] == token[column - 1]
            {
                best = best.min(rows[depth - 2].get(column - 2) + 1);
            }
            best
        };
        row.values[column - start] = if value as usize <= limit { value } else { MISS };
    }
    row
}

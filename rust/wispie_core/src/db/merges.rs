use std::collections::HashSet;

use rusqlite::{params, Connection, OptionalExtension, TransactionBehavior};

use super::{
    cleanup_single_song_groups, clear_tombstone, local_timestamp, read_rows, tombstone, Library,
};

/// Versions of one song that share a single place in shuffle.
#[derive(Clone, Debug)]
pub struct MergeGroup {
    pub id: String,
    /// The version shuffle always picks, if one was chosen.
    pub preferred: Option<String>,
    pub filenames: Vec<String>,
}

impl Library {
    pub fn merge_groups(&self) -> Result<Vec<MergeGroup>, String> {
        let mut groups: Vec<MergeGroup> = Vec::new();
        for row in read_rows(
            &self.data,
            "SELECT g.id, g.priority_filename, m.filename FROM merged_song_group g
             JOIN merged_song m ON m.group_id = g.id ORDER BY g.id, m.added_at, m.filename",
            [],
        )? {
            let (Some(id), Some(filename)) = (row["id"].as_str(), row["filename"].as_str()) else {
                continue;
            };
            if groups.last().is_none_or(|group| group.id != id) {
                groups.push(MergeGroup {
                    id: id.to_owned(),
                    preferred: row["priority_filename"].as_str().map(str::to_owned),
                    filenames: Vec::new(),
                });
            }
            if let Some(group) = groups.last_mut() {
                group.filenames.push(filename.to_owned());
            }
        }
        groups.retain(|group| group.filenames.len() > 1);
        Ok(groups)
    }

    /// Merges each set of songs. A song that already has versions brings all of them along, so
    /// merging never breaks up a group.
    pub fn merge_songs(&mut self, sets: &[Vec<String>]) -> Result<(), String> {
        let now = local_timestamp();
        self.edit_merges(|db, hlc| sets.iter().try_for_each(|set| merge(db, set, hlc, now)))
    }

    /// Takes songs out of their groups. A group left with one song goes too.
    pub fn unmerge_songs(&mut self, filenames: &[String]) -> Result<(), String> {
        self.edit_merges(|db, hlc| {
            for filename in filenames {
                run(
                    db,
                    "DELETE FROM merged_song WHERE filename = ?1",
                    [filename],
                )?;
                tombstone(db, "merged_songs", filename, hlc)?;
                run(
                    db,
                    "UPDATE merged_song_group SET priority_filename = NULL, hlc = ?2, dirty = 1
                     WHERE priority_filename = ?1",
                    params![filename, hlc],
                )?;
            }
            cleanup_single_song_groups(db, hlc)
        })
    }

    pub fn set_preferred_version(
        &mut self,
        group: &str,
        filename: Option<&str>,
    ) -> Result<(), String> {
        self.edit_merges(|db, hlc| {
            run(
                db,
                "UPDATE merged_song_group SET priority_filename = ?1, hlc = ?2, dirty = 1
                 WHERE id = ?3",
                params![filename, hlc, group],
            )
        })
    }

    /// Runs one edit with a clock later than anything synced into these tables.
    fn edit_merges(
        &mut self,
        edit: impl FnOnce(&Connection, i64) -> Result<(), String>,
    ) -> Result<(), String> {
        let transaction = self
            .data
            .transaction_with_behavior(TransactionBehavior::Immediate)
            .map_err(|error| error.to_string())?;
        let last: i64 = transaction
            .query_row(
                "SELECT MAX(
                    COALESCE((SELECT MAX(hlc) FROM merged_song), 0),
                    COALESCE((SELECT MAX(hlc) FROM merged_song_group), 0),
                    COALESCE((SELECT MAX(hlc) FROM sync_tombstone
                              WHERE entity IN ('merged_songs', 'merged_groups')), 0))",
                [],
                |row| row.get(0),
            )
            .map_err(|error| error.to_string())?;
        crate::hlc::observe(last);
        edit(&transaction, crate::hlc::now())?;
        transaction.commit().map_err(|error| error.to_string())
    }
}

fn run(db: &Connection, sql: &str, args: impl rusqlite::Params) -> Result<(), String> {
    db.execute(sql, args)
        .map(drop)
        .map_err(|error| format!("merged songs: {error}"))
}

fn merge(db: &Connection, set: &[String], hlc: i64, now: f64) -> Result<(), String> {
    let mut seen = HashSet::new();
    let set: Vec<&String> = set.iter().filter(|name| seen.insert(*name)).collect();
    if set.len() < 2 {
        return Err("need at least 2 songs to merge".into());
    }
    let mut groups: Vec<String> = Vec::new();
    for filename in &set {
        let group: Option<String> = db
            .query_row(
                "SELECT m.group_id FROM merged_song m
                 JOIN merged_song_group g ON g.id = m.group_id WHERE m.filename = ?1",
                [filename],
                |row| row.get(0),
            )
            .optional()
            .map_err(|error| format!("merged songs: {error}"))?;
        groups.extend(group.filter(|group| !groups.contains(group)));
    }
    let target = if groups.is_empty() {
        let id = crate::helpers::uuid_v4()?;
        run(
            db,
            "INSERT INTO merged_song_group (id, priority_filename, created_at, hlc, dirty)
             VALUES (?1, NULL, ?2, ?3, 1)",
            params![id, now, hlc],
        )?;
        id
    } else {
        groups.remove(0)
    };
    for group in &groups {
        run(
            db,
            "UPDATE merged_song SET group_id = ?1, hlc = ?2, dirty = 1 WHERE group_id = ?3",
            params![target, hlc, group],
        )?;
        run(db, "DELETE FROM merged_song_group WHERE id = ?1", [group])?;
        tombstone(db, "merged_groups", group, hlc)?;
    }
    for filename in set {
        run(
            db,
            "INSERT INTO merged_song (filename, group_id, added_at, hlc, dirty)
             VALUES (?1, ?2, ?3, ?4, 1)
             ON CONFLICT (filename) DO UPDATE SET group_id = excluded.group_id,
                 added_at = excluded.added_at, hlc = excluded.hlc, dirty = 1
             WHERE group_id IS NOT excluded.group_id",
            params![filename, target, now, hlc],
        )?;
        clear_tombstone(db, "merged_songs", filename)?;
    }
    Ok(())
}

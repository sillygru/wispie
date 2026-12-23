//! The dialog that edits a song's tags, cover and filename.

use std::{path::PathBuf, sync::Arc};

use gpui::{
    AppContext, Context, Entity, FontWeight, IntoElement, ObjectFit, PathPromptOptions, Render,
    RenderImage, Subscription, Task, WeakEntity, Window, div, img, prelude::*, px, rgb,
};
use gpui_component::{
    Disableable, WindowExt,
    input::{Input, InputEvent, InputState},
};
use wispie_core::{
    LibraryTrack,
    song_edit::{
        CoverEdit, MetadataMatch, SongEdit, SongEditError, SongTags, cover_jpeg, cover_preview,
        read_song_tags, song_cover, trimmed_cover, usable_cover,
    },
};

use super::{Desktop, Glyph, color, glyph, icon_button, labels, meta_line, pill_button};
use crate::{http, library::local_path, song_editor};

const WIDTH: f32 = 640.0;
const EDGE: f32 = 32.0;
/// The dialog's title, footer and padding, plus the margins around it.
const CHROME: f32 = 260.0;
const MIN_BODY: f32 = 240.0;
const MAX_BODY: f32 = 470.0;
const COVER: f32 = 168.0;
const COVER_PIXELS: u32 = 384;
const THUMB: f32 = 44.0;
const THUMB_PIXELS: u32 = 96;

const FIELDS: [(&str, &str); 8] = [
    (labels::TRACK_TITLE, ""),
    (labels::TRACK_ARTIST, ""),
    (labels::ALBUM, ""),
    (labels::METADATA_ALBUM_ARTIST, ""),
    (labels::METADATA_GENRE, ""),
    (labels::METADATA_DATE, labels::METADATA_DATE_HINT),
    (labels::METADATA_TRACK, labels::METADATA_POSITION_HINT),
    (labels::METADATA_DISC, labels::METADATA_POSITION_HINT),
];
/// Fields that sit beside the cover; the rest go below it in pairs.
const BESIDE_COVER: usize = 3;

fn values(tags: &SongTags) -> [&str; FIELDS.len()] {
    [
        &tags.title,
        &tags.artist,
        &tags.album,
        &tags.album_artist,
        &tags.genre,
        &tags.date,
        &tags.track,
        &tags.disc,
    ]
}

/// A cover's file and how it looks.
#[derive(Clone)]
struct Cover {
    bytes: Arc<Vec<u8>>,
    image: Arc<RenderImage>,
}

impl Cover {
    fn new(bytes: Vec<u8>, edge: u32) -> Result<Self, String> {
        let mut pixels =
            cover_preview(&bytes, edge).ok_or_else(|| labels::METADATA_COVER_ERROR.to_owned())?;
        // RenderImage wants BGRA.
        for pixel in pixels.pixels_mut() {
            pixel.0.swap(0, 2);
        }
        Ok(Self {
            bytes: Arc::new(bytes),
            image: Arc::new(RenderImage::new([image::Frame::new(pixels)])),
        })
    }
}

struct Match {
    found: MetadataMatch,
    cover: Option<Cover>,
    _cover: Option<Task<()>>,
}

enum Results {
    Searching(#[allow(dead_code, reason = "Dropping the task ends the search")] Task<()>),
    Found(Vec<Match>),
}

pub(crate) struct SongEditorView {
    app: WeakEntity<Desktop>,
    track: LibraryTrack,
    path: PathBuf,
    fields: [Entity<InputState>; FIELDS.len()],
    stem: Entity<InputState>,
    /// The tags in the file; `None` until they are read.
    before: Option<SongTags>,
    cover: Option<Cover>,
    cover_changed: bool,
    results: Option<Results>,
    error: Option<String>,
    saving: bool,
    cover_task: Option<Task<()>>,
    _loading: Task<()>,
    _subscriptions: Vec<Subscription>,
}

impl SongEditorView {
    pub fn open(track: LibraryTrack, window: &mut Window, cx: &mut Context<Desktop>) {
        let Some(path) = local_path(&track.path) else {
            return;
        };
        let app = cx.weak_entity();
        // The dialog opens once this update has finished with the app.
        window.defer(cx, move |window, cx| {
            let view = cx.new(|cx| Self::new(app, track, path, window, cx));
            window.open_dialog(cx, move |dialog, window, _| {
                dialog
                    .title(labels::EDIT_METADATA)
                    .w(px(
                        WIDTH.min(f32::from(window.viewport_size().width) - EDGE * 2.0)
                    ))
                    .bg(rgb(color::surface()))
                    .border_0()
                    .child(view.clone())
            });
        });
    }

    fn new(
        app: WeakEntity<Desktop>,
        track: LibraryTrack,
        path: PathBuf,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> Self {
        let stem = path
            .file_stem()
            .unwrap_or_default()
            .to_string_lossy()
            .into_owned();
        let fields = FIELDS
            .map(|(_, hint)| cx.new(|cx| InputState::new(window, cx).placeholder(hint.to_owned())));
        // A song without a title goes by its filename.
        fields[0].update(cx, |input, cx| {
            input.set_placeholder(stem.clone(), window, cx)
        });
        let stem = cx.new(|cx| InputState::new(window, cx).default_value(stem));
        let subscriptions = fields
            .iter()
            .chain([&stem])
            .map(|input| {
                cx.subscribe_in(input, window, |this, _, event: &InputEvent, window, cx| {
                    if matches!(event, InputEvent::PressEnter { .. }) {
                        this.save(window, cx);
                    }
                })
            })
            .collect();
        cx.on_release(|this, cx| {
            for image in this.images() {
                cx.drop_image(image, None);
            }
        })
        .detach();

        let source = path.clone();
        let stored = track.cover.as_deref().and_then(local_path);
        let read = cx.background_spawn(async move {
            let tags = read_song_tags(&source)?;
            let cover = song_cover(&source, stored.as_deref())
                .and_then(|bytes| Cover::new(bytes, COVER_PIXELS).ok());
            Ok::<_, String>((tags, cover))
        });
        let loading = cx.spawn_in(window, async move |this, cx| {
            let read = read.await;
            let _ = this.update_in(cx, |this, window, cx| {
                match read {
                    Ok((tags, cover)) => {
                        for (input, value) in this.fields.iter().zip(values(&tags)) {
                            let value = value.to_owned();
                            input.update(cx, |input, cx| input.set_value(value, window, cx));
                        }
                        this.fields[0].update(cx, |input, cx| input.focus(window, cx));
                        this.before = Some(tags);
                        this.cover = cover;
                    }
                    Err(error) => {
                        this.error = Some(format!("{} {error}", labels::METADATA_READ_ERROR));
                    }
                }
                cx.notify();
            });
        });
        Self {
            app,
            track,
            path,
            fields,
            stem,
            before: None,
            cover: None,
            cover_changed: false,
            results: None,
            error: None,
            saving: false,
            cover_task: None,
            _loading: loading,
            _subscriptions: subscriptions,
        }
    }

    fn images(&self) -> Vec<Arc<RenderImage>> {
        let matches = match &self.results {
            Some(Results::Found(matches)) => matches.as_slice(),
            _ => &[],
        };
        matches
            .iter()
            .filter_map(|found| found.cover.as_ref())
            .chain(&self.cover)
            .map(|cover| cover.image.clone())
            .collect()
    }

    fn tags(&self, cx: &Context<Self>) -> SongTags {
        let [title, artist, album, album_artist, genre, date, track, disc] = self
            .fields
            .each_ref()
            .map(|input| input.read(cx).value().trim().to_owned());
        SongTags {
            title,
            artist,
            album,
            album_artist,
            genre,
            date,
            track,
            disc,
        }
    }

    fn ready(&self) -> bool {
        self.before.is_some() && !self.saving && self.cover_task.is_none()
    }

    fn save(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        let Some(before) = self.before.clone().filter(|_| self.ready()) else {
            return;
        };
        let edit = SongEdit {
            stem: self.stem.read(cx).value().trim().to_owned(),
            before,
            after: self.tags(cx),
            cover: match &self.cover {
                _ if !self.cover_changed => CoverEdit::Keep,
                Some(cover) => CoverEdit::Replace(cover.bytes.to_vec()),
                None => CoverEdit::Remove,
            },
        };
        let (track, path) = (self.track.clone(), self.path.clone());
        let saved = self
            .app
            .update(cx, |app, cx| app.edit_song(track, path, edit, cx))
            .ok()
            .flatten();
        cx.notify();
        let Some(saved) = saved else {
            self.error = Some(labels::METADATA_BUSY.to_owned());
            return;
        };
        self.error = None;
        self.saving = true;
        cx.spawn_in(window, async move |this, cx| {
            let Ok(result) = saved.await else {
                return;
            };
            let _ = this.update_in(cx, |this, window, cx| {
                this.saving = false;
                match result {
                    Ok(_) => window.close_dialog(cx),
                    Err(error) => this.error = Some(message(error)),
                }
                cx.notify();
            });
        })
        .detach();
    }

    fn set_cover(&mut self, cover: Option<Cover>, cx: &mut Context<Self>) {
        self.cover_changed = true;
        if let Some(old) = std::mem::replace(&mut self.cover, cover) {
            cx.drop_image(old.image, None);
        }
        cx.notify();
    }

    /// Replaces the cover with what `work` returns.
    fn make_cover(
        &mut self,
        work: impl Future<Output = Result<Option<Vec<u8>>, String>> + 'static,
        cx: &mut Context<Self>,
    ) {
        self.error = None;
        self.cover_task = Some(cx.spawn(async move |this, cx| {
            let made = match work.await {
                Ok(Some(bytes)) => cx
                    .background_spawn(async move { Cover::new(usable_cover(bytes)?, COVER_PIXELS) })
                    .await
                    .map(Some),
                Ok(None) => Ok(None),
                Err(error) => Err(error),
            };
            let _ = this.update(cx, |this, cx| {
                this.cover_task = None;
                match made {
                    Ok(Some(cover)) => this.set_cover(Some(cover), cx),
                    Ok(None) => {}
                    Err(error) => this.report_cover(&error),
                }
                cx.notify();
            });
        }));
        cx.notify();
    }

    fn report_cover(&mut self, error: &str) {
        self.error = Some(if error == labels::METADATA_COVER_ERROR {
            error.to_owned()
        } else {
            format!("{} {error}", labels::METADATA_COVER_ERROR)
        });
    }

    fn choose_cover(&mut self, cx: &mut Context<Self>) {
        let selection = cx.prompt_for_paths(PathPromptOptions {
            files: true,
            directories: false,
            multiple: false,
            prompt: Some(labels::METADATA_COVER_CHANGE.into()),
        });
        let executor = cx.background_executor().clone();
        self.make_cover(
            async move {
                let paths = selection
                    .await
                    .map_err(|error| error.to_string())?
                    .map_err(|error| error.to_string())?;
                let Some(path) = paths.and_then(|paths| paths.into_iter().next()) else {
                    return Ok(None);
                };
                executor
                    .spawn(async move { std::fs::read(path) })
                    .await
                    .map(Some)
                    .map_err(|error| error.to_string())
            },
            cx,
        );
    }

    fn trim_cover(&mut self, cx: &mut Context<Self>) {
        let Some(cover) = self.cover.clone() else {
            return;
        };
        let trimmed = cx.background_spawn(async move { trimmed_cover(&cover.bytes).map(Some) });
        self.make_cover(trimmed, cx);
    }

    fn export_cover(&mut self, cx: &mut Context<Self>) {
        let Some(cover) = self.cover.clone() else {
            return;
        };
        let directory = dirs::picture_dir()
            .or_else(dirs::home_dir)
            .unwrap_or_default();
        let name = format!(
            "{}_cover.jpg",
            self.path.file_stem().unwrap_or_default().to_string_lossy()
        );
        let path = cx.prompt_for_new_path(&directory, Some(&name));
        cx.spawn(async move |this, cx| {
            let Ok(Ok(Some(path))) = path.await else {
                return;
            };
            let written = cx
                .background_spawn(async move {
                    let bytes = cover_jpeg(&cover.bytes)?;
                    std::fs::write(path, bytes).map_err(|error| error.to_string())
                })
                .await;
            let _ = this.update(cx, |this, cx| {
                if let Err(error) = written {
                    this.report_cover(&error);
                }
                cx.notify();
            });
        })
        .detach();
    }

    fn set_results(&mut self, results: Option<Results>, cx: &mut Context<Self>) {
        if let Some(Results::Found(matches)) = std::mem::replace(&mut self.results, results) {
            for cover in matches.into_iter().filter_map(|found| found.cover) {
                cx.drop_image(cover.image, None);
            }
        }
        cx.notify();
    }

    fn search(&mut self, cx: &mut Context<Self>) {
        self.error = None;
        let tags = self.tags(cx);
        let title = if tags.title.is_empty() {
            self.stem.read(cx).value().to_string()
        } else {
            tags.title
        };
        let searching = cx.spawn(async move |this, cx| {
            let found = http::worker(move || song_editor::search(&title, &tags.artist)).await;
            let _ = this.update(cx, |this, cx| match found {
                Ok(found) if !found.is_empty() => {
                    let matches = found
                        .into_iter()
                        .enumerate()
                        .map(|(index, found)| Match {
                            _cover: found
                                .cover_url
                                .clone()
                                .map(|url| Self::load_match_cover(index, url, cx)),
                            found,
                            cover: None,
                        })
                        .collect();
                    this.set_results(Some(Results::Found(matches)), cx);
                }
                Ok(_) => {
                    this.error = Some(labels::METADATA_NO_MATCH.to_owned());
                    this.set_results(None, cx);
                }
                Err(error) => {
                    this.error = Some(format!("{} {error}", labels::METADATA_SEARCH_ERROR));
                    this.set_results(None, cx);
                }
            });
        });
        self.set_results(Some(Results::Searching(searching)), cx);
    }

    fn load_match_cover(index: usize, url: String, cx: &Context<Self>) -> Task<()> {
        cx.spawn(async move |this, cx| {
            let cover =
                http::worker(move || Cover::new(song_editor::download_cover(&url)?, THUMB_PIXELS))
                    .await;
            let _ = this.update(cx, |this, cx| {
                if let (Ok(cover), Some(Results::Found(matches))) = (cover, &mut this.results) {
                    matches[index].cover = Some(cover);
                    cx.notify();
                }
            });
        })
    }

    /// Fills the form from a match, or takes nothing but its cover.
    fn use_match(
        &mut self,
        index: usize,
        cover_only: bool,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        let Some(Results::Found(matches)) = &self.results else {
            return;
        };
        let Some(Match { found, cover, .. }) = matches.get(index) else {
            return;
        };
        let (found, cover) = (found.clone(), cover.clone());
        if !cover_only {
            // What the provider does not know stays as it is.
            for (input, value) in self.fields.iter().zip(values(&found.tags)) {
                if !value.is_empty() {
                    let value = value.to_owned();
                    input.update(cx, |input, cx| input.set_value(value, window, cx));
                }
            }
        }
        if let Some(cover) = cover {
            self.make_cover(async move { Ok(Some(cover.bytes.to_vec())) }, cx);
        } else if let Some(url) = found.cover_url {
            self.make_cover(
                http::worker(move || song_editor::download_cover(&url).map(Some)),
                cx,
            );
        }
        self.set_results(None, cx);
    }

    fn cover_column(&self, cx: &Context<Self>) -> gpui::Div {
        let has_cover = self.cover.is_some();
        let locked = !self.ready();
        div()
            .w(px(COVER))
            .flex_none()
            .flex()
            .flex_col()
            .gap_2()
            .child(cover_tile(self.cover.as_ref(), COVER))
            .child(
                div()
                    .flex()
                    .justify_between()
                    .child(
                        icon_button("cover-change", Glyph::Image, labels::METADATA_COVER_CHANGE)
                            .disabled(locked)
                            .on_click(cx.listener(|this, _, _, cx| this.choose_cover(cx))),
                    )
                    .child(
                        icon_button("cover-trim", Glyph::Crop, labels::METADATA_COVER_TRIM)
                            .disabled(locked || !has_cover)
                            .on_click(cx.listener(|this, _, _, cx| this.trim_cover(cx))),
                    )
                    .child(
                        icon_button(
                            "cover-export",
                            Glyph::Download,
                            labels::METADATA_COVER_EXPORT,
                        )
                        .disabled(locked || !has_cover)
                        .on_click(cx.listener(|this, _, _, cx| this.export_cover(cx))),
                    )
                    .child(
                        icon_button("cover-remove", Glyph::Delete, labels::METADATA_COVER_REMOVE)
                            .disabled(locked || !has_cover)
                            .on_click(cx.listener(|this, _, _, cx| this.set_cover(None, cx))),
                    ),
            )
    }

    fn form(&self, cx: &Context<Self>) -> gpui::Div {
        let locked = self.before.is_none() || self.saving;
        let input = |index: usize| {
            field(
                FIELDS[index].0,
                Input::new(&self.fields[index]).disabled(locked),
            )
        };
        let pair = |left: usize| {
            div()
                .flex()
                .gap_3()
                .child(input(left))
                .child(input(left + 1))
        };
        let extension = self
            .path
            .extension()
            .map(|extension| format!(".{}", extension.to_string_lossy()))
            .unwrap_or_default();
        div()
            .flex()
            .flex_col()
            .gap_3()
            .child(
                div().flex().gap_5().child(self.cover_column(cx)).child(
                    div()
                        .flex_1()
                        .min_w_0()
                        .flex()
                        .flex_col()
                        .gap_3()
                        .children((0..BESIDE_COVER).map(input)),
                ),
            )
            .child(pair(3))
            .child(
                div()
                    .flex()
                    .gap_3()
                    .child(input(5))
                    .child(input(6))
                    .child(input(7)),
            )
            .child(field(
                labels::METADATA_FILENAME,
                Input::new(&self.stem)
                    .disabled(locked)
                    .suffix(div().text_color(rgb(color::DIM)).child(extension)),
            ))
    }

    fn match_row(
        &self,
        index: usize,
        item: &Match,
        cx: &Context<Self>,
    ) -> impl IntoElement + use<> {
        let tags = &item.found.tags;
        div()
            .id(("metadata-match", index))
            .w_full()
            .flex_none()
            .px_3()
            .py_2()
            .rounded_lg()
            .flex()
            .items_center()
            .gap_3()
            .cursor_pointer()
            .hover(|row| row.bg(rgb(color::hover())))
            .child(cover_tile(item.cover.as_ref(), THUMB))
            .child(
                div()
                    .flex_1()
                    .min_w_0()
                    .flex()
                    .flex_col()
                    .gap_0p5()
                    .child(
                        div()
                            .truncate()
                            .text_sm()
                            .font_weight(FontWeight::SEMIBOLD)
                            .child(tags.title.clone()),
                    )
                    .child(
                        div()
                            .truncate()
                            .text_xs()
                            .text_color(rgb(color::MUTED))
                            .child(meta_line(&[&tags.artist, &tags.album, &tags.date])),
                    ),
            )
            .child(
                div()
                    .flex_none()
                    .text_xs()
                    .text_color(rgb(color::DIM))
                    .child(item.found.source.clone()),
            )
            .children(item.found.cover_url.is_some().then(|| {
                gpui_component::button::Button::new(("match-cover", index))
                    .icon(glyph(Glyph::Image))
                    .tooltip(labels::METADATA_COVER_ONLY)
                    .map(gpui_component::button::ButtonVariants::ghost)
                    .on_click(cx.listener(move |this, _, window, cx| {
                        cx.stop_propagation();
                        this.use_match(index, true, window, cx);
                    }))
            }))
            .on_click(cx.listener(move |this, _, window, cx| {
                this.use_match(index, false, window, cx);
            }))
    }

    fn footer(&self, cx: &Context<Self>) -> gpui::Div {
        let footer = div().flex().items_center().gap_2();
        if self.results.is_some() {
            return footer.child(
                pill_button("metadata-back", Glyph::ArrowLeft, labels::BACK, false)
                    .bg(rgb(color::raised()))
                    .on_click(cx.listener(|this, _, _, cx| this.set_results(None, cx))),
            );
        }
        let ready = self.ready();
        footer
            .child(
                pill_button(
                    "metadata-online",
                    Glyph::GlobalSearch,
                    labels::METADATA_FIND_ONLINE,
                    false,
                )
                .bg(rgb(color::raised()))
                .when(!ready, |button| button.opacity(0.4))
                .on_click(cx.listener(move |this, _, _, cx| {
                    if ready {
                        this.search(cx);
                    }
                })),
            )
            .child(
                pill_button("metadata-lyrics", Glyph::Lyrics, labels::FIND_LYRICS, false)
                    .bg(rgb(color::raised()))
                    .on_click(cx.listener(|this, _, window, cx| {
                        let track = this.track.clone();
                        let _ = this
                            .app
                            .update(cx, |app, cx| app.find_lyrics(track, window, cx));
                    })),
            )
            .child(div().flex_1())
            .child(
                pill_button(
                    "metadata-save",
                    Glyph::Check,
                    if self.saving {
                        labels::METADATA_SAVING
                    } else {
                        labels::METADATA_SAVE
                    },
                    true,
                )
                .when(!ready, |button| button.opacity(0.4))
                .on_click(cx.listener(|this, _, window, cx| this.save(window, cx))),
            )
    }
}

fn message(error: SongEditError) -> String {
    match error {
        SongEditError::Date => labels::METADATA_DATE_INVALID.to_owned(),
        SongEditError::Position => labels::METADATA_POSITION_INVALID.to_owned(),
        SongEditError::Filename => labels::METADATA_FILENAME_INVALID.to_owned(),
        SongEditError::FilenameTaken => labels::METADATA_FILENAME_TAKEN.to_owned(),
        SongEditError::Failed(error) => format!("{} {error}", labels::METADATA_SAVE_ERROR),
    }
}

fn field(label: &'static str, input: Input) -> gpui::Div {
    div()
        .flex_1()
        .min_w_0()
        .flex()
        .flex_col()
        .gap_1()
        .child(div().text_xs().text_color(rgb(color::MUTED)).child(label))
        .child(
            input
                .appearance(false)
                .rounded_lg()
                .bg(rgb(color::canvas())),
        )
}

fn cover_tile(cover: Option<&Cover>, edge: f32) -> gpui::Div {
    let tile = div()
        .size(px(edge))
        .flex_none()
        .rounded_lg()
        .overflow_hidden()
        .bg(rgb(color::raised()))
        .flex()
        .items_center()
        .justify_center();
    match cover {
        Some(cover) => tile.child(
            img(cover.image.clone())
                .size_full()
                .rounded_lg()
                .object_fit(ObjectFit::Cover),
        ),
        None => tile.text_color(rgb(color::DIM)).child(glyph(Glyph::Image)),
    }
}

impl Render for SongEditorView {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let height = (f32::from(window.viewport_size().height) - CHROME).clamp(MIN_BODY, MAX_BODY);
        let body = match &self.results {
            None => self.form(cx).into_any_element(),
            Some(Results::Searching(_)) => div()
                .py_8()
                .text_sm()
                .text_center()
                .text_color(rgb(color::MUTED))
                .child(labels::METADATA_SEARCHING)
                .into_any_element(),
            Some(Results::Found(matches)) => div()
                .flex()
                .flex_col()
                .gap_1()
                .children(
                    matches
                        .iter()
                        .enumerate()
                        .map(|(index, item)| self.match_row(index, item, cx)),
                )
                .into_any_element(),
        };
        div()
            .flex()
            .flex_col()
            .gap_4()
            .child(
                div()
                    // Keyed on the view, so matches start from the top.
                    .id(("metadata-body", usize::from(self.results.is_some())))
                    .max_h(px(height))
                    .overflow_y_scroll()
                    .child(body),
            )
            .children(
                self.error
                    .clone()
                    .map(|error| div().text_sm().text_color(rgb(color::DANGER)).child(error)),
            )
            .child(self.footer(cx))
    }
}

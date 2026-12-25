import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_de.dart';
import 'app_localizations_en.dart';
import 'app_localizations_es.dart';
import 'app_localizations_fr.dart';
import 'app_localizations_pt.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
      : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
    delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
  ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('de'),
    Locale('en'),
    Locale('es'),
    Locale('fr'),
    Locale('pt'),
    Locale('pt', 'PT')
  ];

  /// Application name shown in the desktop window and desktop UI.
  ///
  /// In en, this message translates to:
  /// **'Wispie'**
  String get desktopAppName;

  /// Navigation label for the desktop music library.
  ///
  /// In en, this message translates to:
  /// **'Library'**
  String get desktopLibrary;

  /// Navigation label for desktop settings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get desktopSettings;

  /// Error prefix shown by the standalone desktop player when Smart Shuffle cannot order a queue.
  ///
  /// In en, this message translates to:
  /// **'Could not generate the Smart Shuffle queue.'**
  String get desktopShuffleError;

  /// Desktop library filter that shows every track.
  ///
  /// In en, this message translates to:
  /// **'All tracks'**
  String get desktopAllTracks;

  /// Desktop library view containing favorited tracks.
  ///
  /// In en, this message translates to:
  /// **'Favorites'**
  String get desktopFavorites;

  /// Desktop library view listing playlists.
  ///
  /// In en, this message translates to:
  /// **'Playlists'**
  String get desktopPlaylists;

  /// Label for a music folder in the desktop library.
  ///
  /// In en, this message translates to:
  /// **'Music folder'**
  String get desktopFolder;

  /// Heading for the desktop music-folder list.
  ///
  /// In en, this message translates to:
  /// **'Music folders'**
  String get desktopMusicFolders;

  /// Accessible action label for expanding a music folder.
  ///
  /// In en, this message translates to:
  /// **'Expand folder'**
  String get desktopExpandFolder;

  /// Accessible action label for collapsing a music folder.
  ///
  /// In en, this message translates to:
  /// **'Collapse folder'**
  String get desktopCollapseFolder;

  /// Desktop action that removes a folder or track from the library.
  ///
  /// In en, this message translates to:
  /// **'Remove from library'**
  String get desktopRemoveFromLibrary;

  /// Desktop action for opening a music folder.
  ///
  /// In en, this message translates to:
  /// **'Open music folder'**
  String get desktopOpenFolder;

  /// Desktop action that refreshes the library contents.
  ///
  /// In en, this message translates to:
  /// **'Refresh library'**
  String get desktopReload;

  /// Desktop app menu action that exits Wispie.
  ///
  /// In en, this message translates to:
  /// **'Quit Wispie'**
  String get desktopQuit;

  /// Placeholder in the desktop catalogue search box.
  ///
  /// In en, this message translates to:
  /// **'Search library'**
  String get desktopSearch;

  /// Tooltip on a desktop search result showing the lyric line that matched the query.
  ///
  /// In en, this message translates to:
  /// **'Includes “{line}”'**
  String desktopSearchLyricsIncludes(String line);

  /// Column heading for a track name in the desktop library.
  ///
  /// In en, this message translates to:
  /// **'Track'**
  String get desktopTrack;

  /// Column heading for an artist name in the desktop library.
  ///
  /// In en, this message translates to:
  /// **'Artist'**
  String get desktopArtist;

  /// Column heading for an album name in the desktop library.
  ///
  /// In en, this message translates to:
  /// **'Album'**
  String get desktopAlbum;

  /// Column heading for track duration in the desktop library.
  ///
  /// In en, this message translates to:
  /// **'Time'**
  String get desktopTime;

  /// Heading for the desktop now-playing panel.
  ///
  /// In en, this message translates to:
  /// **'Now playing'**
  String get desktopNowPlaying;

  /// Empty-state message when desktop playback is idle.
  ///
  /// In en, this message translates to:
  /// **'Nothing playing'**
  String get desktopNothingPlaying;

  /// Empty-state prompt asking the listener to choose a track.
  ///
  /// In en, this message translates to:
  /// **'Choose a track to start listening.'**
  String get desktopPickTrack;

  /// Heading for the desktop upcoming queue.
  ///
  /// In en, this message translates to:
  /// **'Up next'**
  String get desktopQueue;

  /// Heading for lyrics in the desktop player panel.
  ///
  /// In en, this message translates to:
  /// **'Lyrics'**
  String get desktopLyrics;

  /// Status shown while the desktop app looks up lyrics.
  ///
  /// In en, this message translates to:
  /// **'Looking for lyrics…'**
  String get desktopLyricsLoading;

  /// Empty-state message when lyrics are unavailable on desktop.
  ///
  /// In en, this message translates to:
  /// **'No lyrics found for this track.'**
  String get desktopLyricsUnavailable;

  /// Accessible action label for showing the now-playing panel.
  ///
  /// In en, this message translates to:
  /// **'Show now playing panel'**
  String get desktopShowPlayerPanel;

  /// Accessible action label for hiding the now-playing panel.
  ///
  /// In en, this message translates to:
  /// **'Hide now playing panel'**
  String get desktopHidePlayerPanel;

  /// Empty-state message for the desktop playback queue.
  ///
  /// In en, this message translates to:
  /// **'No tracks queued'**
  String get desktopQueueEmpty;

  /// Accessible action label that starts or resumes playback.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get desktopPlay;

  /// Accessible action label that pauses playback.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get desktopPause;

  /// Accessible action label that plays the previous track.
  ///
  /// In en, this message translates to:
  /// **'Previous'**
  String get desktopPrevious;

  /// Accessible action label that plays the next track.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get desktopNext;

  /// Accessible label for the desktop volume control.
  ///
  /// In en, this message translates to:
  /// **'Volume'**
  String get desktopVolume;

  /// Accessible action label that mutes desktop audio.
  ///
  /// In en, this message translates to:
  /// **'Mute'**
  String get desktopMute;

  /// Accessible action label that restores desktop audio.
  ///
  /// In en, this message translates to:
  /// **'Unmute'**
  String get desktopUnmute;

  /// Empty-state message when no desktop music folders have been added.
  ///
  /// In en, this message translates to:
  /// **'No music folders added.'**
  String get desktopNoMusicFolders;

  /// Status shown while the desktop library is loading.
  ///
  /// In en, this message translates to:
  /// **'Loading music…'**
  String get desktopLoading;

  /// Empty-state guidance shown when the desktop library has no music folders.
  ///
  /// In en, this message translates to:
  /// **'Your library is empty. Open a music folder to start listening.'**
  String get desktopNoLibrary;

  /// Empty-state message for a desktop library section with no tracks.
  ///
  /// In en, this message translates to:
  /// **'No tracks here yet.'**
  String get desktopNoTracks;

  /// Empty-state message when desktop search finds no matching tracks.
  ///
  /// In en, this message translates to:
  /// **'No matching tracks.'**
  String get desktopNoResults;

  /// Error shown when the desktop app cannot open the library.
  ///
  /// In en, this message translates to:
  /// **'Could not open the Wispie library.'**
  String get desktopLibraryError;

  /// Error shown when the desktop app cannot locate the Documents folder.
  ///
  /// In en, this message translates to:
  /// **'Could not locate the Documents folder.'**
  String get desktopDocumentsUnavailable;

  /// Desktop song menu action that moves or inserts a track after the current track.
  ///
  /// In en, this message translates to:
  /// **'Play next'**
  String get desktopPlayNext;

  /// Desktop song menu action that appends a track to the playback queue.
  ///
  /// In en, this message translates to:
  /// **'Add to queue'**
  String get desktopAddToQueue;

  /// Desktop Up next panel action, as a row hover button tooltip and context menu item, that moves an upcoming track to play right after the current one.
  ///
  /// In en, this message translates to:
  /// **'Move to top'**
  String get desktopMoveToTop;

  /// Desktop queue panel tooltip for the button that removes every upcoming track, leaving the current track playing.
  ///
  /// In en, this message translates to:
  /// **'Clear queue'**
  String get desktopClearQueue;

  /// Desktop tooltip for the Play button above a track list, which replaces the queue with the listed tracks in their shown order.
  ///
  /// In en, this message translates to:
  /// **'Play in order'**
  String get desktopPlayInOrder;

  /// Desktop Up next panel action, as a row hover button tooltip and context menu item, that removes an upcoming track from the queue.
  ///
  /// In en, this message translates to:
  /// **'Remove from queue'**
  String get desktopRemoveFromQueue;

  /// Desktop song submenu that lists playlists available for the selected track.
  ///
  /// In en, this message translates to:
  /// **'Add to playlist'**
  String get desktopAddToPlaylist;

  /// Final entry in the desktop Add to playlist submenu that opens the playlist creation dialog.
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get desktopNewPlaylist;

  /// Title and confirmation action for creating a playlist with the selected desktop track.
  ///
  /// In en, this message translates to:
  /// **'Create playlist'**
  String get desktopCreatePlaylist;

  /// Label and placeholder for the playlist name input in the desktop creation dialog.
  ///
  /// In en, this message translates to:
  /// **'Playlist name'**
  String get desktopPlaylistName;

  /// Desktop song menu toggle that reduces a track’s weight in Smart Shuffle.
  ///
  /// In en, this message translates to:
  /// **'Suggest less'**
  String get desktopSuggestLess;

  /// Tooltip on the broken heart in a desktop song row for a suggest-less track; clicking it returns the track to its normal Smart Shuffle weight.
  ///
  /// In en, this message translates to:
  /// **'Suggest more'**
  String get desktopSuggestMore;

  /// Desktop song menu and confirmation action that permanently deletes the selected music file.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get desktopDeleteTrack;

  /// Confirmation shown before hiding a desktop track. The title is the selected track’s display name.
  ///
  /// In en, this message translates to:
  /// **'Hide “{title}” from the library? It will be excluded from future Smart Shuffle sessions.'**
  String desktopHideTrackWarning(String title);

  /// Confirmation shown before deleting the actual desktop music file. The title is the selected track’s display name.
  ///
  /// In en, this message translates to:
  /// **'Permanently delete “{title}” from this device? This cannot be undone.'**
  String desktopDeleteTrackWarning(String title);

  /// Error shown when a desktop song menu action fails.
  ///
  /// In en, this message translates to:
  /// **'Could not update the track.'**
  String get desktopSongActionError;

  /// Desktop action that adds a track to favorites.
  ///
  /// In en, this message translates to:
  /// **'Favorite'**
  String get desktopFavorite;

  /// Desktop action that removes a track from favorites.
  ///
  /// In en, this message translates to:
  /// **'Unfavorite'**
  String get desktopUnfavorite;

  /// Error shown when the desktop app cannot update favorites.
  ///
  /// In en, this message translates to:
  /// **'Could not update favorites.'**
  String get desktopFavoriteError;

  /// Error shown when the desktop app cannot open a music folder.
  ///
  /// In en, this message translates to:
  /// **'Could not open the music folder.'**
  String get desktopFolderError;

  /// Error shown when desktop settings cannot be accessed.
  ///
  /// In en, this message translates to:
  /// **'Could not access Wispie settings.'**
  String get desktopSettingsError;

  /// Error shown when the desktop app cannot play a track.
  ///
  /// In en, this message translates to:
  /// **'Could not play this track.'**
  String get desktopPlaybackError;

  /// Error shown when the saved desktop queue cannot be restored.
  ///
  /// In en, this message translates to:
  /// **'Could not restore the listening queue.'**
  String get desktopQueueRestoreError;

  /// Error shown when the desktop queue cannot be saved.
  ///
  /// In en, this message translates to:
  /// **'Could not save the listening queue.'**
  String get desktopQueueSaveError;

  /// Error shown when seeking to a position in the current track fails.
  ///
  /// In en, this message translates to:
  /// **'This track could not be moved to that position.'**
  String get desktopSeekError;

  /// Error shown when desktop listening history cannot be saved.
  ///
  /// In en, this message translates to:
  /// **'Could not save listening history.'**
  String get desktopStatsError;

  /// Plural count of tracks in the desktop library; {count} is the number of tracks.
  ///
  /// In en, this message translates to:
  /// **'{count} tracks'**
  String desktopTracksCount(int count);

  /// Singular track count shown in the desktop library.
  ///
  /// In en, this message translates to:
  /// **'1 track'**
  String get desktopTrackCountOne;

  /// Button in the desktop Find lyrics dialog that saves the selected lyrics for the track.
  ///
  /// In en, this message translates to:
  /// **'Use these lyrics'**
  String get desktopLyricsUse;

  /// Button in the desktop Find lyrics dialog that drops the lyrics picked earlier and goes back to the ones that came with the track.
  ///
  /// In en, this message translates to:
  /// **'Use original lyrics'**
  String get desktopLyricsUseOriginal;

  /// Shown in the desktop Find lyrics dialog while providers are being asked.
  ///
  /// In en, this message translates to:
  /// **'Searching for lyrics…'**
  String get desktopLyricsSearching;

  /// Prefix of the desktop error shown when picked lyrics cannot be saved.
  ///
  /// In en, this message translates to:
  /// **'Could not save lyrics.'**
  String get desktopLyricsSaveError;

  /// Prefix of the desktop error shown when a track's lyric timing cannot be saved.
  ///
  /// In en, this message translates to:
  /// **'Could not save lyric timing.'**
  String get desktopLyricsTimingError;

  /// Short hint in the desktop lyric timing bar while the lyrics are not shifted: clicking a line times the lyrics to it. Must fit in about 25 characters.
  ///
  /// In en, this message translates to:
  /// **'Click the line being sung'**
  String get desktopLyricsTimingHint;

  /// Tooltip on the button that closes the desktop lyric timing bar.
  ///
  /// In en, this message translates to:
  /// **'Finish timing'**
  String get desktopLyricsTimingClose;

  /// Preview text in the desktop Find lyrics dialog for a record without words.
  ///
  /// In en, this message translates to:
  /// **'This record is marked as instrumental. Using it shows no lyrics for this track.'**
  String get desktopLyricsInstrumental;

  /// Toggle label for following the current playback position in lyrics.
  ///
  /// In en, this message translates to:
  /// **'Follow'**
  String get desktopFollowLyrics;

  /// Tooltip on the desktop buttons that open the full-window lyrics view.
  ///
  /// In en, this message translates to:
  /// **'Full-screen lyrics'**
  String get desktopFullScreenLyrics;

  /// Tooltip on the desktop button that leaves the full-window lyrics view and returns to the library.
  ///
  /// In en, this message translates to:
  /// **'Close full-screen lyrics'**
  String get desktopCloseFullScreenLyrics;

  /// Desktop settings switch that estimates word-by-word timing for lyrics that are only timed by line.
  ///
  /// In en, this message translates to:
  /// **'Simulate word sync'**
  String get desktopSimulateWordLyrics;

  /// Explanation under the desktop Simulate word sync switch in settings.
  ///
  /// In en, this message translates to:
  /// **'Highlight line-synced lyrics word by word using estimated timing.'**
  String get desktopSimulateWordLyricsDescription;

  /// Desktop sidebar and page title for the home screen with the now-playing spotlight and library shelves.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get desktopHome;

  /// Desktop sidebar label, page title and home shelf heading for the grid of albums.
  ///
  /// In en, this message translates to:
  /// **'Albums'**
  String get desktopAlbums;

  /// Desktop sidebar label, page title and home shelf heading for the grid of artists.
  ///
  /// In en, this message translates to:
  /// **'Artists'**
  String get desktopArtists;

  /// Small label above a playlist's name on the desktop playlist page.
  ///
  /// In en, this message translates to:
  /// **'Playlist'**
  String get desktopPlaylist;

  /// Desktop link beside a home shelf heading that opens the full page for that shelf.
  ///
  /// In en, this message translates to:
  /// **'See all'**
  String get desktopSeeAll;

  /// Tooltip on the desktop top bar button that returns to the previous page.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get desktopBack;

  /// Empty state on the desktop Albums page when no track has album metadata or the search matches none.
  ///
  /// In en, this message translates to:
  /// **'No albums here yet.'**
  String get desktopNoAlbums;

  /// Empty state on the desktop Artists page when no track has artist metadata or the search matches none.
  ///
  /// In en, this message translates to:
  /// **'No artists here yet.'**
  String get desktopNoArtists;

  /// Singular album count on a desktop artist page or card.
  ///
  /// In en, this message translates to:
  /// **'1 album'**
  String get desktopAlbumCountOne;

  /// Plural album count on a desktop artist page or card; {count} is the number of albums.
  ///
  /// In en, this message translates to:
  /// **'{count} albums'**
  String desktopAlbumsCount(int count);

  /// Singular artist count under the desktop Artists page title.
  ///
  /// In en, this message translates to:
  /// **'1 artist'**
  String get desktopArtistCountOne;

  /// Plural artist count under the desktop Artists page title; {count} is the number of artists.
  ///
  /// In en, this message translates to:
  /// **'{count} artists'**
  String desktopArtistsCount(int count);

  /// Total running time in minutes on a desktop album or playlist header; {count} is the number of minutes.
  ///
  /// In en, this message translates to:
  /// **'{count} min'**
  String desktopMinutes(int count);

  /// Desktop settings section heading for choosing what the sidebar and home screen list.
  ///
  /// In en, this message translates to:
  /// **'Sidebar and Home'**
  String get desktopSidebarAndHome;

  /// Desktop settings column caption above the switches that show an automatic playlist in the sidebar.
  ///
  /// In en, this message translates to:
  /// **'Sidebar'**
  String get desktopSidebar;

  /// Desktop settings switch title that shows or hides the music folders section in the sidebar.
  ///
  /// In en, this message translates to:
  /// **'Music folders in sidebar'**
  String get desktopShowMusicFolders;

  /// Explanation under the desktop settings switch for the sidebar music folders section.
  ///
  /// In en, this message translates to:
  /// **'List your music folders under the playlists in the sidebar.'**
  String get desktopShowMusicFoldersDescription;

  /// Desktop settings row title above the list of generated playlists (Quick Picks, Top Hits, and so on) that can be hidden one by one.
  ///
  /// In en, this message translates to:
  /// **'Automatic playlists'**
  String get desktopAutoPlaylists;

  /// Explanation under the desktop settings automatic playlists title; each playlist row has a sidebar switch and a home switch.
  ///
  /// In en, this message translates to:
  /// **'Choose where each generated playlist appears.'**
  String get desktopAutoPlaylistsDescription;

  /// Shown in desktop settings in place of the automatic playlists explanation when the library has no generated playlists.
  ///
  /// In en, this message translates to:
  /// **'No automatic playlists yet.'**
  String get desktopNoAutoPlaylists;

  /// Tooltip on the desktop button that opens the song order menu on track lists.
  ///
  /// In en, this message translates to:
  /// **'Sort'**
  String get desktopSort;

  /// Desktop song order menu item that sorts songs by title.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get desktopSortTitle;

  /// Desktop song order menu item that sorts songs by artist, then title.
  ///
  /// In en, this message translates to:
  /// **'Artist'**
  String get desktopSortArtist;

  /// Desktop song order menu item that sorts songs by album.
  ///
  /// In en, this message translates to:
  /// **'Album'**
  String get desktopSortAlbum;

  /// Heading over the sort keys in the desktop song order menu.
  ///
  /// In en, this message translates to:
  /// **'Sort by'**
  String get desktopSortBy;

  /// Heading over the ascending and descending choices in the desktop song order menu.
  ///
  /// In en, this message translates to:
  /// **'Order'**
  String get desktopSortOrder;

  /// Desktop song order menu item that sorts songs by when they joined the library.
  ///
  /// In en, this message translates to:
  /// **'Date added'**
  String get desktopSortDateAdded;

  /// Desktop song order menu item that sorts songs by their release date; undated songs go last.
  ///
  /// In en, this message translates to:
  /// **'Release date'**
  String get desktopSortReleaseDate;

  /// Desktop song order menu item that sorts songs by how often they were played.
  ///
  /// In en, this message translates to:
  /// **'Play count'**
  String get desktopSortPlayCount;

  /// Desktop song order menu item that sorts songs by when they were last played.
  ///
  /// In en, this message translates to:
  /// **'Last played'**
  String get desktopSortLastPlayed;

  /// Desktop song order menu item that ranks songs by the listener's taste, the same model Smart Shuffle uses. Has no direction.
  ///
  /// In en, this message translates to:
  /// **'Recommended'**
  String get desktopSortRecommended;

  /// Desktop song order menu direction for title, artist and album sorts, alphabetical.
  ///
  /// In en, this message translates to:
  /// **'A to Z'**
  String get desktopSortAToZ;

  /// Desktop song order menu direction for title, artist and album sorts, reverse alphabetical.
  ///
  /// In en, this message translates to:
  /// **'Z to A'**
  String get desktopSortZToA;

  /// Desktop song order menu direction for date sorts (date added, release date, last played).
  ///
  /// In en, this message translates to:
  /// **'Oldest first'**
  String get desktopSortOldest;

  /// Desktop song order menu direction for date sorts (date added, release date, last played).
  ///
  /// In en, this message translates to:
  /// **'Newest first'**
  String get desktopSortNewest;

  /// Desktop song order menu direction for the play count sort, least played first.
  ///
  /// In en, this message translates to:
  /// **'Fewest plays first'**
  String get desktopSortFewestPlays;

  /// Desktop song order menu direction for the play count sort, most played first.
  ///
  /// In en, this message translates to:
  /// **'Most plays first'**
  String get desktopSortMostPlays;

  /// Printed before the error when the desktop app fails to sort a song list; the list stays in its previous order.
  ///
  /// In en, this message translates to:
  /// **'Could not sort songs:'**
  String get desktopSortError;

  /// Desktop settings row title for the song order used on every track list.
  ///
  /// In en, this message translates to:
  /// **'Sort songs by'**
  String get desktopSortSongs;

  /// Explanation under the desktop settings song order row.
  ///
  /// In en, this message translates to:
  /// **'Applies to every song list except playlists and albums, which keep their own order. Search results stay ranked by relevance.'**
  String get desktopSortSongsDescription;

  /// Desktop sidebar navigation label for the listening stats page.
  ///
  /// In en, this message translates to:
  /// **'Stats'**
  String get desktopStats;

  /// Small uppercase caption above the title of the desktop listening stats page.
  ///
  /// In en, this message translates to:
  /// **'Listening stats'**
  String get desktopStatsEyebrow;

  /// Large title of the desktop listening stats page.
  ///
  /// In en, this message translates to:
  /// **'Your listening'**
  String get desktopStatsTitle;

  /// Desktop stats range selector option covering the last 7 days.
  ///
  /// In en, this message translates to:
  /// **'7 days'**
  String get desktopStatsRangeWeek;

  /// Desktop stats range selector option covering the last 30 days.
  ///
  /// In en, this message translates to:
  /// **'30 days'**
  String get desktopStatsRangeMonth;

  /// Desktop stats range selector option covering the last 3 months.
  ///
  /// In en, this message translates to:
  /// **'3 months'**
  String get desktopStatsRangeQuarter;

  /// Desktop stats range selector option covering the last 365 days.
  ///
  /// In en, this message translates to:
  /// **'Year'**
  String get desktopStatsRangeYear;

  /// Desktop stats range selector option covering every recorded play.
  ///
  /// In en, this message translates to:
  /// **'All time'**
  String get desktopStatsRangeAllTime;

  /// Desktop stats hero caption naming the selected 7 day range.
  ///
  /// In en, this message translates to:
  /// **'Last 7 days'**
  String get desktopStatsRangeWeekTitle;

  /// Desktop stats hero caption naming the selected 30 day range.
  ///
  /// In en, this message translates to:
  /// **'Last 30 days'**
  String get desktopStatsRangeMonthTitle;

  /// Desktop stats hero caption naming the selected 3 month range.
  ///
  /// In en, this message translates to:
  /// **'Last 3 months'**
  String get desktopStatsRangeQuarterTitle;

  /// Desktop stats hero caption naming the selected one year range.
  ///
  /// In en, this message translates to:
  /// **'Last year'**
  String get desktopStatsRangeYearTitle;

  /// Desktop stats hero caption naming the all time range.
  ///
  /// In en, this message translates to:
  /// **'All time'**
  String get desktopStatsRangeAllTimeTitle;

  /// Caption over the large listening time figure in the desktop stats hero block.
  ///
  /// In en, this message translates to:
  /// **'Time listened'**
  String get desktopStatsTimeListened;

  /// Desktop stats hero line; {count} is the number of days in the range with any listening.
  ///
  /// In en, this message translates to:
  /// **'{count} days with music on'**
  String desktopStatsActiveDays(int count);

  /// Desktop stats hero line when exactly one day in the range had listening.
  ///
  /// In en, this message translates to:
  /// **'1 day with music on'**
  String get desktopStatsActiveDayOne;

  /// Desktop stats hero comparison when this range had more listening time than the equally long range before it; {percent} is the increase.
  ///
  /// In en, this message translates to:
  /// **'{percent}% more than the period before'**
  String desktopStatsTrendUp(int percent);

  /// Desktop stats hero comparison when this range had less listening time than the equally long range before it; {percent} is the decrease.
  ///
  /// In en, this message translates to:
  /// **'{percent}% less than the period before'**
  String desktopStatsTrendDown(int percent);

  /// Desktop stats hero comparison when listening time barely changed from the equally long range before it.
  ///
  /// In en, this message translates to:
  /// **'About the same as the period before'**
  String get desktopStatsTrendSame;

  /// Desktop stats tile caption for the number of plays in the range.
  ///
  /// In en, this message translates to:
  /// **'Plays'**
  String get desktopStatsPlays;

  /// Desktop stats tile caption for the number of tracks skipped in the range.
  ///
  /// In en, this message translates to:
  /// **'Skips'**
  String get desktopStatsSkips;

  /// Detail under the desktop stats skips tile; {percent} is the share of started tracks that were skipped.
  ///
  /// In en, this message translates to:
  /// **'{percent}% of starts'**
  String desktopStatsSkipRate(int percent);

  /// Desktop stats tile caption for how many distinct tracks were played in the range.
  ///
  /// In en, this message translates to:
  /// **'Different tracks'**
  String get desktopStatsTracks;

  /// Desktop stats tile caption for the current run of consecutive days with listening.
  ///
  /// In en, this message translates to:
  /// **'Day streak'**
  String get desktopStatsStreak;

  /// Detail under the desktop stats streak tile; {count} is the longest run of consecutive listening days ever.
  ///
  /// In en, this message translates to:
  /// **'Best: {count} days'**
  String desktopStatsStreakBest(int count);

  /// Desktop stats section heading over the listening time chart.
  ///
  /// In en, this message translates to:
  /// **'Over time'**
  String get desktopStatsOverTime;

  /// Desktop stats section heading over the hour and weekday charts.
  ///
  /// In en, this message translates to:
  /// **'When you listen'**
  String get desktopStatsWhen;

  /// Desktop stats card title for the chart of listening per hour of the day.
  ///
  /// In en, this message translates to:
  /// **'By hour of day'**
  String get desktopStatsByHour;

  /// Desktop stats card title for the chart of listening per weekday.
  ///
  /// In en, this message translates to:
  /// **'By day of week'**
  String get desktopStatsByWeekday;

  /// Detail on a desktop stats rhythm card; {when} is the busiest hour or weekday.
  ///
  /// In en, this message translates to:
  /// **'Peak: {when}'**
  String desktopStatsPeak(String when);

  /// Morning clock hour on the desktop stats charts; {hour} is 1 to 12.
  ///
  /// In en, this message translates to:
  /// **'{hour} AM'**
  String desktopStatsHourAm(int hour);

  /// Afternoon or evening clock hour on the desktop stats charts; {hour} is 1 to 12.
  ///
  /// In en, this message translates to:
  /// **'{hour} PM'**
  String desktopStatsHourPm(int hour);

  /// Short weekday name on the desktop stats weekday chart.
  ///
  /// In en, this message translates to:
  /// **'Mon'**
  String get desktopStatsMonday;

  /// Short weekday name on the desktop stats weekday chart.
  ///
  /// In en, this message translates to:
  /// **'Tue'**
  String get desktopStatsTuesday;

  /// Short weekday name on the desktop stats weekday chart.
  ///
  /// In en, this message translates to:
  /// **'Wed'**
  String get desktopStatsWednesday;

  /// Short weekday name on the desktop stats weekday chart.
  ///
  /// In en, this message translates to:
  /// **'Thu'**
  String get desktopStatsThursday;

  /// Short weekday name on the desktop stats weekday chart.
  ///
  /// In en, this message translates to:
  /// **'Fri'**
  String get desktopStatsFriday;

  /// Short weekday name on the desktop stats weekday chart.
  ///
  /// In en, this message translates to:
  /// **'Sat'**
  String get desktopStatsSaturday;

  /// Short weekday name on the desktop stats weekday chart.
  ///
  /// In en, this message translates to:
  /// **'Sun'**
  String get desktopStatsSunday;

  /// Desktop stats section heading over the top tracks, artists and albums.
  ///
  /// In en, this message translates to:
  /// **'Your top'**
  String get desktopStatsTop;

  /// Desktop stats tab and list title for the most played tracks.
  ///
  /// In en, this message translates to:
  /// **'Tracks'**
  String get desktopStatsTopTracks;

  /// Desktop stats tab and list title for the most played artists.
  ///
  /// In en, this message translates to:
  /// **'Artists'**
  String get desktopStatsTopArtists;

  /// Desktop stats tab and list title for the most played albums.
  ///
  /// In en, this message translates to:
  /// **'Albums'**
  String get desktopStatsTopAlbums;

  /// Desktop stats section heading over the smaller derived figures.
  ///
  /// In en, this message translates to:
  /// **'Highlights'**
  String get desktopStatsHighlights;

  /// Desktop stats highlight caption for the share of the library played in the range.
  ///
  /// In en, this message translates to:
  /// **'Library explored'**
  String get desktopStatsLibraryExplored;

  /// Detail under the desktop stats library explored figure; {count} tracks played out of {total} in the library.
  ///
  /// In en, this message translates to:
  /// **'{count} of {total} tracks'**
  String desktopStatsLibraryExploredDetail(int count, int total);

  /// Desktop stats highlight caption for the share of plays that were favorited tracks.
  ///
  /// In en, this message translates to:
  /// **'From your favorites'**
  String get desktopStatsFavoriteShare;

  /// Detail under the desktop stats favorites figure; {count} is how many plays were favorited tracks.
  ///
  /// In en, this message translates to:
  /// **'{count} favorite plays'**
  String desktopStatsFavoriteShareDetail(int count);

  /// Desktop stats highlight caption for the average time heard per play.
  ///
  /// In en, this message translates to:
  /// **'Average listen'**
  String get desktopStatsAverageListen;

  /// Detail under the desktop stats average listen figure.
  ///
  /// In en, this message translates to:
  /// **'Per play, skips included'**
  String get desktopStatsAverageListenDetail;

  /// Desktop stats highlight caption for the average listening time on days with any listening.
  ///
  /// In en, this message translates to:
  /// **'On an active day'**
  String get desktopStatsPerDay;

  /// Detail under the desktop stats per active day figure.
  ///
  /// In en, this message translates to:
  /// **'Days with no music left out'**
  String get desktopStatsPerDayDetail;

  /// Shown on the desktop stats page while the play log is being summarised.
  ///
  /// In en, this message translates to:
  /// **'Reading your listening history'**
  String get desktopStatsLoading;

  /// Title on the desktop stats page when nothing has been played.
  ///
  /// In en, this message translates to:
  /// **'No listening history yet'**
  String get desktopStatsEmptyTitle;

  /// Message on the desktop stats page when nothing has been played.
  ///
  /// In en, this message translates to:
  /// **'Play something and your listening habits will show up here.'**
  String get desktopStatsEmpty;

  /// Placeholder in a desktop stats chart or list when the selected range has no plays.
  ///
  /// In en, this message translates to:
  /// **'Nothing played in this range'**
  String get desktopStatsNoListening;

  /// Shown before the error when the desktop stats page fails to read the play log.
  ///
  /// In en, this message translates to:
  /// **'Could not load your stats:'**
  String get desktopInsightsError;

  /// Desktop play count for a ranked track, artist or album; {count} is the number of plays.
  ///
  /// In en, this message translates to:
  /// **'{count} plays'**
  String desktopPlaysCount(int count);

  /// Desktop play count when there was exactly one play.
  ///
  /// In en, this message translates to:
  /// **'1 play'**
  String get desktopPlayCountOne;

  /// Compact desktop listening time with hours and minutes.
  ///
  /// In en, this message translates to:
  /// **'{hours}h {minutes}m'**
  String desktopDurationHoursMinutes(int hours, int minutes);

  /// Compact desktop listening time in whole hours.
  ///
  /// In en, this message translates to:
  /// **'{hours}h'**
  String desktopDurationHours(int hours);

  /// Compact desktop listening time under an hour.
  ///
  /// In en, this message translates to:
  /// **'{minutes}m'**
  String desktopDurationMinutes(int minutes);

  /// Compact desktop listening time under a minute.
  ///
  /// In en, this message translates to:
  /// **'{seconds}s'**
  String desktopDurationSeconds(int seconds);

  /// Desktop settings category subtitle for Smart Shuffle.
  ///
  /// In en, this message translates to:
  /// **'How shuffle picks what plays next'**
  String get desktopSettingsShuffleSummary;

  /// Desktop settings category subtitle for lyrics.
  ///
  /// In en, this message translates to:
  /// **'How synced lyrics move'**
  String get desktopSettingsLyricsSummary;

  /// Desktop settings category subtitle for sidebar and Home visibility.
  ///
  /// In en, this message translates to:
  /// **'What the sidebar and Home show'**
  String get desktopSettingsLayoutSummary;

  /// Desktop settings category subtitle for the library.
  ///
  /// In en, this message translates to:
  /// **'Folders, song order and what to leave out'**
  String get desktopSettingsLibrarySummary;

  /// Desktop settings category subtitle for sync.
  ///
  /// In en, this message translates to:
  /// **'Your library on every device, encrypted'**
  String get desktopSettingsSyncSummary;

  /// Desktop sync error when a server reply is malformed.
  ///
  /// In en, this message translates to:
  /// **'The server sent an answer this app does not understand.'**
  String get desktopSyncBadResponse;

  /// Desktop sync error when the server refuses without saying why; {status} is an HTTP status code.
  ///
  /// In en, this message translates to:
  /// **'The server answered with error {status}.'**
  String desktopSyncServerError(Object status);

  /// Desktop sync error for a server address that cannot be parsed.
  ///
  /// In en, this message translates to:
  /// **'That is not a valid server address.'**
  String get desktopSyncBadServerUrl;

  /// Desktop sync error when a public server address uses http.
  ///
  /// In en, this message translates to:
  /// **'Public servers need https. Plain http only works on a private network.'**
  String get desktopSyncInsecureUrl;

  /// Desktop sync error when the server no longer accepts the saved session.
  ///
  /// In en, this message translates to:
  /// **'Your session has ended. Log out and log in again.'**
  String get desktopSyncSessionExpired;

  /// Desktop sync error when the address answers but is something else.
  ///
  /// In en, this message translates to:
  /// **'That server is not a Wispie sync server.'**
  String get desktopSyncNotWispie;

  /// Desktop sync sign-in error for a username the server would refuse.
  ///
  /// In en, this message translates to:
  /// **'Use 3 to 32 letters, digits, dots, dashes or underscores.'**
  String get desktopSyncBadUsername;

  /// Desktop sync sign-in error for a short password.
  ///
  /// In en, this message translates to:
  /// **'Use at least 10 characters.'**
  String get desktopSyncPasswordShort;

  /// Desktop sync sign-in error for a password on the common list.
  ///
  /// In en, this message translates to:
  /// **'That password is too common.'**
  String get desktopSyncPasswordCommon;

  /// Desktop sync error when registration is closed.
  ///
  /// In en, this message translates to:
  /// **'This server is not taking new accounts.'**
  String get desktopSyncRegistrationClosed;

  /// Desktop sync error when a sync runs before the first setup.
  ///
  /// In en, this message translates to:
  /// **'Finish setting up sync on this device first.'**
  String get desktopSyncNotReady;

  /// Desktop sync error when the server state is older than one already seen.
  ///
  /// In en, this message translates to:
  /// **'The server went back to an older state. Sync stopped to protect your data.'**
  String get desktopSyncRolledBack;

  /// Desktop sync error when uploads kept losing to other devices.
  ///
  /// In en, this message translates to:
  /// **'Other devices kept changing the cloud. Try again in a moment.'**
  String get desktopSyncCloudBusy;

  /// Desktop sync error when downloaded data fails to decrypt.
  ///
  /// In en, this message translates to:
  /// **'The cloud data could not be decrypted with this account\'s key.'**
  String get desktopSyncUnreadable;

  /// Desktop error when secrets cannot be saved or read; {error} is the system's own message.
  ///
  /// In en, this message translates to:
  /// **'The system keychain is not available: {error}'**
  String desktopKeychainError(Object error);

  /// Shown on the desktop sync page while the saved account loads.
  ///
  /// In en, this message translates to:
  /// **'Checking your account...'**
  String get desktopSyncLoading;

  /// Shown on the desktop sync page when changes arrived during a sync.
  ///
  /// In en, this message translates to:
  /// **'Another sync will follow'**
  String get desktopSyncQueued;

  /// Desktop sync page subtitle of the change password row.
  ///
  /// In en, this message translates to:
  /// **'Your recovery key keeps working. Other devices have to log in again.'**
  String get desktopSyncChangePasswordHint;

  /// Desktop settings readout when the Smart Shuffle slider leans toward familiar songs.
  ///
  /// In en, this message translates to:
  /// **'Mostly songs you love'**
  String get desktopShuffleLeanFamiliar;

  /// Desktop settings readout when the Smart Shuffle slider sits in the middle.
  ///
  /// In en, this message translates to:
  /// **'A balanced mix'**
  String get desktopShuffleBalanced;

  /// Desktop settings readout when the Smart Shuffle slider leans toward discovery.
  ///
  /// In en, this message translates to:
  /// **'Mostly songs you rarely hear'**
  String get desktopShuffleLeanDiscover;

  /// Desktop settings library summary caption for the number of tracks.
  ///
  /// In en, this message translates to:
  /// **'Tracks'**
  String get desktopTracks;

  /// Desktop settings library pane heading over the song order setting.
  ///
  /// In en, this message translates to:
  /// **'Song order'**
  String get desktopSongOrder;

  /// Desktop settings layout pane heading over the automatic playlist visibility switches.
  ///
  /// In en, this message translates to:
  /// **'Playlists'**
  String get desktopVisibility;

  /// Title of the playback category in the desktop settings.
  ///
  /// In en, this message translates to:
  /// **'Playback'**
  String get desktopPlayback;

  /// Line under the desktop settings' Playback category.
  ///
  /// In en, this message translates to:
  /// **'Fades, gaps and pausing'**
  String get desktopSettingsPlaybackSummary;

  /// Heading over the desktop settings for how one track leads into the next.
  ///
  /// In en, this message translates to:
  /// **'Between tracks'**
  String get desktopBetweenTracks;

  /// Desktop setting: how long a track's ending takes to fade away.
  ///
  /// In en, this message translates to:
  /// **'Fade out'**
  String get desktopFadeOut;

  /// Explains the desktop fade out setting.
  ///
  /// In en, this message translates to:
  /// **'Ease tracks over 30 seconds down as they end.'**
  String get desktopFadeOutDescription;

  /// Desktop setting: how long a track's beginning takes to reach full volume.
  ///
  /// In en, this message translates to:
  /// **'Fade in'**
  String get desktopFadeIn;

  /// Explains the desktop fade in setting.
  ///
  /// In en, this message translates to:
  /// **'Ease each track up as it starts.'**
  String get desktopFadeInDescription;

  /// Desktop setting: length of the silence between two tracks.
  ///
  /// In en, this message translates to:
  /// **'Gap'**
  String get desktopGap;

  /// Explains the desktop gap setting; a gap and track fades switch each other off.
  ///
  /// In en, this message translates to:
  /// **'Silence before the next track. Replaces fading.'**
  String get desktopGapDescription;

  /// Heading over the desktop settings for easing the volume when playback is started or paused.
  ///
  /// In en, this message translates to:
  /// **'Play and pause'**
  String get desktopPlayAndPause;

  /// Desktop setting: how long the volume takes to rise when playback resumes.
  ///
  /// In en, this message translates to:
  /// **'Fade on play'**
  String get desktopPlayFade;

  /// Explains the desktop fade on play setting.
  ///
  /// In en, this message translates to:
  /// **'Ease the volume up when you resume a track.'**
  String get desktopPlayFadeDescription;

  /// Desktop setting: how long the volume takes to drop when playback is paused.
  ///
  /// In en, this message translates to:
  /// **'Fade on pause'**
  String get desktopPauseFade;

  /// Explains the desktop fade on pause setting.
  ///
  /// In en, this message translates to:
  /// **'Ease the volume down when you pause.'**
  String get desktopPauseFadeDescription;

  /// Desktop switch: pause playback when the volume reaches zero.
  ///
  /// In en, this message translates to:
  /// **'Pause when muted'**
  String get desktopPauseOnMute;

  /// Explains the desktop pause when muted switch.
  ///
  /// In en, this message translates to:
  /// **'Pause the track when the volume reaches zero.'**
  String get desktopPauseOnMuteDescription;

  /// Desktop switch: resume a track that muting paused.
  ///
  /// In en, this message translates to:
  /// **'Resume when unmuted'**
  String get desktopResumeOnUnmute;

  /// Explains the desktop resume when unmuted switch.
  ///
  /// In en, this message translates to:
  /// **'Carry on once the volume is turned back up.'**
  String get desktopResumeOnUnmuteDescription;

  /// Shown beside a desktop length slider that is set to zero, such as a fade.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get desktopOff;

  /// Tooltip of the desktop transport's sleep timer button and heading of its menu.
  ///
  /// In en, this message translates to:
  /// **'Sleep timer'**
  String get desktopSleepTimer;

  /// Desktop sleep timer submenu listing lengths of time.
  ///
  /// In en, this message translates to:
  /// **'Stop after time'**
  String get desktopSleepAfterTime;

  /// Desktop sleep timer submenu listing numbers of tracks.
  ///
  /// In en, this message translates to:
  /// **'Stop after tracks'**
  String get desktopSleepAfterTracks;

  /// Desktop sleep timer option that stops once the current track ends.
  ///
  /// In en, this message translates to:
  /// **'Stop after this track'**
  String get desktopSleepAfterTrack;

  /// Desktop sleep timer submenu listing how long to repeat the current track before stopping.
  ///
  /// In en, this message translates to:
  /// **'Loop this track for'**
  String get desktopSleepLoop;

  /// Desktop sleep timer option: a timed stop waits for the playing track to end.
  ///
  /// In en, this message translates to:
  /// **'Let the last track finish'**
  String get desktopSleepFinishTrack;

  /// Cancels the running desktop sleep timer.
  ///
  /// In en, this message translates to:
  /// **'Cancel timer'**
  String get desktopSleepCancel;

  /// Time left on the desktop sleep timer; {count} is whole minutes, rounded up.
  ///
  /// In en, this message translates to:
  /// **'Stops in {count} min'**
  String desktopSleepStopsIn(int count);

  /// Desktop sleep timer status when the current track is the last.
  ///
  /// In en, this message translates to:
  /// **'Stops after this track'**
  String get desktopSleepStopsAfterTrack;

  /// Desktop sleep timer status; {count} is the number of tracks left, counting the current one, and is at least 2.
  ///
  /// In en, this message translates to:
  /// **'Stops after {count} tracks'**
  String desktopSleepStopsAfterTracks(int count);

  /// Button over the desktop queue that smart-shuffles the upcoming tracks.
  ///
  /// In en, this message translates to:
  /// **'Shuffle up next'**
  String get desktopShuffleQueue;

  /// Button and heading for the desktop list of queues played before.
  ///
  /// In en, this message translates to:
  /// **'Queue history'**
  String get desktopQueueHistory;

  /// Shown in place of the desktop queue history when it is empty.
  ///
  /// In en, this message translates to:
  /// **'Queues you play will show up here.'**
  String get desktopQueueHistoryEmpty;

  /// Button that deletes every queue in the desktop queue history.
  ///
  /// In en, this message translates to:
  /// **'Clear queue history'**
  String get desktopClearQueueHistory;

  /// Replaces what is up next with a queue from the desktop queue history.
  ///
  /// In en, this message translates to:
  /// **'Play after this track'**
  String get desktopPlayAfterCurrent;

  /// Deletes one queue from the desktop queue history.
  ///
  /// In en, this message translates to:
  /// **'Delete from history'**
  String get desktopDeleteQueue;

  /// Sidebar entry and title of the desktop page listing recent listens.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get desktopHistory;

  /// Shown on the desktop history page when nothing has been played.
  ///
  /// In en, this message translates to:
  /// **'Tracks you play will show up here.'**
  String get desktopHistoryEmpty;

  /// Marks a play on the desktop history page that was not skipped.
  ///
  /// In en, this message translates to:
  /// **'Listened'**
  String get desktopHistoryListened;

  /// Marks a play on the desktop history page that was skipped early.
  ///
  /// In en, this message translates to:
  /// **'Skipped'**
  String get desktopHistorySkipped;

  /// Prefix of the error shown when the desktop app cannot read past queues or listens; details follow.
  ///
  /// In en, this message translates to:
  /// **'Could not load your history.'**
  String get desktopHistoryError;

  /// Logged by the desktop app when a queue could not be written to the history; details follow.
  ///
  /// In en, this message translates to:
  /// **'Could not save the queue history.'**
  String get desktopHistorySaveError;

  /// Desktop playlist menu item, and title and button of its dialog.
  ///
  /// In en, this message translates to:
  /// **'Rename playlist'**
  String get desktopRenamePlaylist;

  /// Desktop playlist menu item, and title and button of its confirmation.
  ///
  /// In en, this message translates to:
  /// **'Delete playlist'**
  String get desktopDeletePlaylist;

  /// Desktop confirmation before deleting a playlist; {name} is the playlist's name.
  ///
  /// In en, this message translates to:
  /// **'Delete “{name}”? Its tracks stay in your library.'**
  String desktopDeletePlaylistWarning(String name);

  /// Prefix of the error shown when renaming or deleting a desktop playlist fails; details follow.
  ///
  /// In en, this message translates to:
  /// **'Could not update the playlist.'**
  String get desktopPlaylistError;

  /// Desktop song menu item that takes the song out of the open playlist.
  ///
  /// In en, this message translates to:
  /// **'Remove from playlist'**
  String get desktopRemoveFromPlaylist;

  /// Desktop song menu item that starts selecting songs, beginning with this one.
  ///
  /// In en, this message translates to:
  /// **'Select'**
  String get desktopSelect;

  /// How many songs are selected in a desktop song list.
  ///
  /// In en, this message translates to:
  /// **'{count} selected'**
  String desktopSelectedCount(String count);

  /// Tooltip of the button that ends selecting songs in a desktop song list.
  ///
  /// In en, this message translates to:
  /// **'Clear selection'**
  String get desktopClearSelection;

  /// Button that opens the menu of actions for the selected songs on desktop.
  ///
  /// In en, this message translates to:
  /// **'Actions'**
  String get desktopActions;

  /// Tooltip of the button that plays the songs selected in a desktop song list.
  ///
  /// In en, this message translates to:
  /// **'Play selected'**
  String get desktopPlaySelected;

  /// Desktop confirmation before hiding the selected songs from the library.
  ///
  /// In en, this message translates to:
  /// **'Hide {count} tracks from the library? The files stay on this device.'**
  String desktopHideTracksWarning(String count);

  /// Desktop confirmation before deleting the files of the selected songs.
  ///
  /// In en, this message translates to:
  /// **'Permanently delete {count} tracks from this device? This cannot be undone.'**
  String desktopDeleteTracksWarning(String count);

  /// Prefix of the error shown when deleting several files on desktop fails part way; details follow.
  ///
  /// In en, this message translates to:
  /// **'Some tracks could not be deleted.'**
  String get desktopDeleteTracksError;

  /// Desktop action that groups the selected songs as versions of one song.
  ///
  /// In en, this message translates to:
  /// **'Merge versions'**
  String get desktopMergeVersions;

  /// Desktop song menu submenu listing the other versions a song is merged with.
  ///
  /// In en, this message translates to:
  /// **'Versions'**
  String get desktopVersions;

  /// Heading in the desktop versions submenu, above the versions; the checked one is the one shuffle always picks.
  ///
  /// In en, this message translates to:
  /// **'Shuffle prefers'**
  String get desktopPreferredVersion;

  /// Desktop action that takes one song out of its merged group.
  ///
  /// In en, this message translates to:
  /// **'Unmerge this track'**
  String get desktopUnmerge;

  /// Desktop action that breaks up a merged group.
  ///
  /// In en, this message translates to:
  /// **'Unmerge all'**
  String get desktopUnmergeAll;

  /// Prefix of the error shown when merging or unmerging songs fails on desktop; details follow.
  ///
  /// In en, this message translates to:
  /// **'Could not update merged tracks.'**
  String get desktopMergeError;

  /// Desktop page title, and tooltip on the All tracks button that opens it, for songs grouped as versions of one another.
  ///
  /// In en, this message translates to:
  /// **'Merged tracks'**
  String get desktopMergedTracks;

  /// Explanation under the title of the desktop merged tracks page.
  ///
  /// In en, this message translates to:
  /// **'Versions of a song share one place in shuffle. Favorites and plays stay separate.'**
  String get desktopMergedTracksDescription;

  /// Heading over the existing groups on the desktop merged tracks page.
  ///
  /// In en, this message translates to:
  /// **'Merged'**
  String get desktopMergedGroups;

  /// Heading over groups of songs that look like versions of one another on the desktop merged tracks page.
  ///
  /// In en, this message translates to:
  /// **'Suggestions'**
  String get desktopMergeSuggestions;

  /// Empty state of the desktop merged tracks page.
  ///
  /// In en, this message translates to:
  /// **'No versions to show. Select tracks in any list to merge them.'**
  String get desktopMergesEmpty;

  /// Shown on the desktop merged tracks page while the library is searched for versions of the same song.
  ///
  /// In en, this message translates to:
  /// **'Looking for versions…'**
  String get desktopMergesLoading;

  /// Button that merges one suggested group of songs on desktop.
  ///
  /// In en, this message translates to:
  /// **'Merge'**
  String get desktopMerge;

  /// Button that merges every suggested group of songs on desktop.
  ///
  /// In en, this message translates to:
  /// **'Merge all'**
  String get desktopMergeAll;

  /// Desktop confirmation before merging every suggested group.
  ///
  /// In en, this message translates to:
  /// **'Merge all {count} suggestions? You can unmerge any of them later.'**
  String desktopMergeAllWarning(String count);

  /// Tooltip of the star that makes shuffle always pick this version of a merged song on desktop.
  ///
  /// In en, this message translates to:
  /// **'Prefer in shuffle'**
  String get desktopPreferVersion;

  /// Tooltip of the filled star that lets shuffle pick any version of a merged song again on desktop.
  ///
  /// In en, this message translates to:
  /// **'Stop preferring'**
  String get desktopStopPreferringVersion;

  /// Shown in place of the artist when a merged song's file is not in the desktop library.
  ///
  /// In en, this message translates to:
  /// **'Not in this library'**
  String get desktopMissingTrack;

  /// Caption under the shift in the desktop lyric timing bar when lyrics are shown earlier than their file says.
  ///
  /// In en, this message translates to:
  /// **'Lyrics show sooner'**
  String get desktopLyricsTimingSooner;

  /// Caption under the shift in the desktop lyric timing bar when lyrics are shown later than their file says.
  ///
  /// In en, this message translates to:
  /// **'Lyrics show later'**
  String get desktopLyricsTimingLater;

  /// Tooltip on the minus button of the desktop lyric timing bar.
  ///
  /// In en, this message translates to:
  /// **'Show lyrics sooner'**
  String get desktopLyricsTimingShowSooner;

  /// Tooltip on the plus button of the desktop lyric timing bar.
  ///
  /// In en, this message translates to:
  /// **'Show lyrics later'**
  String get desktopLyricsTimingShowLater;

  /// Desktop song menu item and dialog title for editing a song's tags, cover and filename.
  ///
  /// In en, this message translates to:
  /// **'Edit metadata'**
  String get desktopEditMetadata;

  /// Label of the filename field in the desktop metadata editor. The extension is shown beside the field.
  ///
  /// In en, this message translates to:
  /// **'Filename'**
  String get desktopMetadataFilename;

  /// Button that writes the changes in the desktop metadata editor to the file.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get desktopMetadataSave;

  /// Label of the save button in the desktop metadata editor while the file is written.
  ///
  /// In en, this message translates to:
  /// **'Saving…'**
  String get desktopMetadataSaving;

  /// Button in the desktop metadata editor that looks up tags and covers online.
  ///
  /// In en, this message translates to:
  /// **'Find online'**
  String get desktopMetadataFindOnline;

  /// Shown in the desktop metadata editor while online providers are asked.
  ///
  /// In en, this message translates to:
  /// **'Searching for matches…'**
  String get desktopMetadataSearching;

  /// Prefix of the error when no online metadata provider answered the desktop metadata editor; details follow.
  ///
  /// In en, this message translates to:
  /// **'Could not search for matches.'**
  String get desktopMetadataSearchError;

  /// Prefix of the error when the desktop metadata editor cannot open a file; details follow.
  ///
  /// In en, this message translates to:
  /// **'Could not read this file\'s tags.'**
  String get desktopMetadataReadError;

  /// Prefix of the error when the desktop metadata editor fails to write; details follow.
  ///
  /// In en, this message translates to:
  /// **'Could not save the changes.'**
  String get desktopMetadataSaveError;

  /// Shown in the desktop metadata editor when saving is not possible because the library is loading or being changed.
  ///
  /// In en, this message translates to:
  /// **'The library is busy. Try again in a moment.'**
  String get desktopMetadataBusy;

  /// Shown in the desktop metadata editor when the new filename cannot be used.
  ///
  /// In en, this message translates to:
  /// **'Enter a filename without slashes or a leading dot.'**
  String get desktopMetadataFilenameInvalid;

  /// Shown in the desktop metadata editor when a rename would clash with another track.
  ///
  /// In en, this message translates to:
  /// **'Another track in your library uses this filename.'**
  String get desktopMetadataFilenameTaken;

  /// Tooltip on the button of an online match in the desktop metadata editor that takes its cover but not its tags.
  ///
  /// In en, this message translates to:
  /// **'Use only this cover'**
  String get desktopMetadataCoverOnly;

  /// Tooltip on the button that picks an image file as the cover in the desktop metadata editor.
  ///
  /// In en, this message translates to:
  /// **'Choose cover'**
  String get desktopMetadataCoverChange;

  /// Tooltip on the button that cleans up the cover in the desktop metadata editor.
  ///
  /// In en, this message translates to:
  /// **'Trim borders and crop to a square'**
  String get desktopMetadataCoverTrim;

  /// Tooltip on the button that saves the cover as an image file from the desktop metadata editor.
  ///
  /// In en, this message translates to:
  /// **'Export cover'**
  String get desktopMetadataCoverExport;

  /// Tooltip on the button that removes the cover in the desktop metadata editor.
  ///
  /// In en, this message translates to:
  /// **'Remove cover'**
  String get desktopMetadataCoverRemove;

  /// Prefix of the error when a cover cannot be read, downloaded or exported in the desktop metadata editor; details follow.
  ///
  /// In en, this message translates to:
  /// **'Could not use this cover.'**
  String get desktopMetadataCoverError;

  /// Desktop song menu item and dialog title for a song's file details and listening stats.
  ///
  /// In en, this message translates to:
  /// **'Song info'**
  String get desktopSongInfo;

  /// Prefix of the error in the desktop song info dialog; details follow.
  ///
  /// In en, this message translates to:
  /// **'Could not read all of this track\'s details.'**
  String get desktopSongInfoError;

  /// Label of the file path in the desktop song info dialog.
  ///
  /// In en, this message translates to:
  /// **'Location'**
  String get desktopInfoPath;

  /// Label of the song's duration in the desktop song info dialog.
  ///
  /// In en, this message translates to:
  /// **'Length'**
  String get desktopInfoLength;

  /// Label of the file size in the desktop song info dialog.
  ///
  /// In en, this message translates to:
  /// **'Size'**
  String get desktopInfoSize;

  /// Audio sample rate in the desktop song info dialog.
  ///
  /// In en, this message translates to:
  /// **'{rate} kHz'**
  String desktopSampleRate(String rate);

  /// Audio bitrate in the desktop song info dialog.
  ///
  /// In en, this message translates to:
  /// **'{rate} kbps'**
  String desktopBitrate(String rate);

  /// Heading of the desktop settings that keep some files out of the library.
  ///
  /// In en, this message translates to:
  /// **'Filters'**
  String get desktopLibraryFilters;

  /// Desktop setting that lists video files in the library.
  ///
  /// In en, this message translates to:
  /// **'Include videos'**
  String get desktopIncludeVideos;

  /// Explanation of the desktop setting that lists video files.
  ///
  /// In en, this message translates to:
  /// **'List video files alongside your music. Only their sound plays.'**
  String get desktopIncludeVideosDescription;

  /// Desktop setting for the smallest file listed in the library.
  ///
  /// In en, this message translates to:
  /// **'Smallest file'**
  String get desktopMinFileSize;

  /// Explanation of the desktop setting for the smallest file listed.
  ///
  /// In en, this message translates to:
  /// **'Leave out files smaller than this.'**
  String get desktopMinFileSizeDescription;

  /// Desktop setting for the shortest song listed in the library.
  ///
  /// In en, this message translates to:
  /// **'Shortest track'**
  String get desktopMinDuration;

  /// Explanation of the desktop setting for the shortest song listed.
  ///
  /// In en, this message translates to:
  /// **'Leave out tracks shorter than this.'**
  String get desktopMinDurationDescription;

  /// Value of a desktop library filter that leaves nothing out.
  ///
  /// In en, this message translates to:
  /// **'No limit'**
  String get desktopNoLimit;

  /// Language label shared by the language picker row/sheet and the settings group header
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get settingsLanguageTitle;

  /// Language picker option that uses the device language instead of a fixed app language
  ///
  /// In en, this message translates to:
  /// **'Follow system language'**
  String get settingsLanguageSystem;

  /// Name of this language written in this language, shown untranslated in the language picker so speakers can find their own language. Do not translate into another language.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get languageNativeName;

  /// Settings label shared by the settings hub, profile entries, app drawer, and restore dialog section
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// Subtitle for the Library settings page entry
  ///
  /// In en, this message translates to:
  /// **'Folders, filters, scanning'**
  String get settingsPageLibrarySubtitle;

  /// Playback title shared by the settings hub entry, the Playback screen app bar, and the song menu section
  ///
  /// In en, this message translates to:
  /// **'Playback'**
  String get settingsPagePlaybackTitle;

  /// Subtitle for the Playback settings page entry
  ///
  /// In en, this message translates to:
  /// **'Transitions, fades, audio'**
  String get settingsPagePlaybackSubtitle;

  /// Lyrics title shared by the settings hub entry, the Lyrics screen, search filter chips, and the player pane tab
  ///
  /// In en, this message translates to:
  /// **'Lyrics'**
  String get settingsPageLyricsTitle;

  /// Subtitle for the Lyrics settings page entry
  ///
  /// In en, this message translates to:
  /// **'Word sync, translation, sidebar'**
  String get settingsPageLyricsSubtitle;

  /// Appearance title shared by the settings hub entry and the Appearance screen app bar
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get settingsPageAppearanceTitle;

  /// Subtitle for the Appearance settings page entry
  ///
  /// In en, this message translates to:
  /// **'Now playing, motion, app icon'**
  String get settingsPageAppearanceSubtitle;

  /// Title of the Home and Navigation settings page
  ///
  /// In en, this message translates to:
  /// **'Home & Navigation'**
  String get settingsPageHomeNavigationTitle;

  /// Subtitle for the Home and Navigation settings page entry
  ///
  /// In en, this message translates to:
  /// **'Home sections, lists, quick actions'**
  String get settingsPageHomeNavigationSubtitle;

  /// Title of the Online (YouTube) settings page
  ///
  /// In en, this message translates to:
  /// **'Online'**
  String get settingsPageOnlineTitle;

  /// Subtitle for the Online settings page entry
  ///
  /// In en, this message translates to:
  /// **'YouTube catalogue and account'**
  String get settingsPageOnlineSubtitle;

  /// Settings group label for the YouTube catalogue options
  ///
  /// In en, this message translates to:
  /// **'YouTube'**
  String get onlineSettingsGroup;

  /// Label of the switch that turns the online catalogue on or off
  ///
  /// In en, this message translates to:
  /// **'YouTube'**
  String get settingsYoutubeEnabledTitle;

  /// Explains what the YouTube switch controls
  ///
  /// In en, this message translates to:
  /// **'Show the YouTube tab and play music from YouTube. Turning this off removes it entirely.'**
  String get settingsYoutubeEnabledSubtitle;

  /// Subtitle of the row that opens the YouTube account screen
  ///
  /// In en, this message translates to:
  /// **'Sign in to import your playlists'**
  String get settingsYoutubeAccountSubtitle;

  /// Search keywords for the Online settings entries
  ///
  /// In en, this message translates to:
  /// **'youtube,online,streaming,account,import'**
  String get settingsKwOnline;

  /// Title of the Sync settings page
  ///
  /// In en, this message translates to:
  /// **'Sync'**
  String get settingsPageSyncTitle;

  /// Subtitle for the Sync settings page entry
  ///
  /// In en, this message translates to:
  /// **'Encrypted cross-device sync'**
  String get settingsPageSyncSubtitle;

  /// Title of the Backup and Restore settings page
  ///
  /// In en, this message translates to:
  /// **'Backup & Restore'**
  String get settingsPageBackupRestoreTitle;

  /// Subtitle for the Backup and Restore settings page entry
  ///
  /// In en, this message translates to:
  /// **'Export, import, automatic backups'**
  String get settingsPageBackupRestoreSubtitle;

  /// Storage title shared by the settings hub entries and the restore dialog section
  ///
  /// In en, this message translates to:
  /// **'Storage'**
  String get settingsPageStorageTitle;

  /// Subtitle for the Storage settings page entry
  ///
  /// In en, this message translates to:
  /// **'Disk usage, indexes, caches'**
  String get settingsPageStorageSubtitle;

  /// Title of the About settings page
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get settingsPageAboutTitle;

  /// Subtitle for the About settings page entry
  ///
  /// In en, this message translates to:
  /// **'Version, updates, release notes'**
  String get settingsPageAboutSubtitle;

  /// Label for cancel button in dialogs and sheets
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get actionCancel;

  /// Label for create button in playlist and dialog actions
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get actionCreate;

  /// Label for done or confirm button
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get actionDone;

  /// Label for change action such as password
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get actionChange;

  /// Delete label shared by song menus, bulk selection, quick actions, and destructive dialogs
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get actionDelete;

  /// Hide label shared by bulk selection and quick actions
  ///
  /// In en, this message translates to:
  /// **'Hide'**
  String get actionHide;

  /// Label for permanent delete confirmation
  ///
  /// In en, this message translates to:
  /// **'Delete Permanently'**
  String get actionDeletePermanently;

  /// Tooltip and label for back navigation
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get actionBack;

  /// Label and tooltip for close button
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get actionClose;

  /// Title of the new playlist creation dialog
  ///
  /// In en, this message translates to:
  /// **'New Playlist'**
  String get playlistNewTitle;

  /// Hint text for playlist name fields across the app
  ///
  /// In en, this message translates to:
  /// **'Playlist Name'**
  String get playlistNameHint;

  /// Snackbar shown after a playlist is created
  ///
  /// In en, this message translates to:
  /// **'Created playlist \"{name}\"'**
  String playlistCreated(Object name);

  /// Snackbar shown after removing a song from favorites
  ///
  /// In en, this message translates to:
  /// **'Removed {title} from favorites'**
  String songFavoriteRemoved(Object title);

  /// Snackbar shown after adding a song to favorites
  ///
  /// In en, this message translates to:
  /// **'Added {title} to favorites'**
  String songFavoriteAdded(Object title);

  /// Snackbar shown after marking a song to be suggested more
  ///
  /// In en, this message translates to:
  /// **'Will suggest {title} more often'**
  String songWillSuggestMore(Object title);

  /// Snackbar shown after marking a song to be suggested less
  ///
  /// In en, this message translates to:
  /// **'Will suggest {title} less often'**
  String songWillSuggestLess(Object title);

  /// Snackbar shown after adding a song to the Next Up queue
  ///
  /// In en, this message translates to:
  /// **'Added to Next Up: {title}'**
  String songAddedToNextUp(Object title);

  /// Text shared externally for a song as title by artist
  ///
  /// In en, this message translates to:
  /// **'{title} by {artist}'**
  String songShareText(Object title, Object artist);

  /// Snackbar shown after adding a song to a playlist
  ///
  /// In en, this message translates to:
  /// **'Added to {name}'**
  String songAddedToPlaylist(Object name);

  /// Snackbar shown after removing a song from a playlist
  ///
  /// In en, this message translates to:
  /// **'Removed {title} from playlist'**
  String songRemovedFromPlaylist(Object title);

  /// Snackbar shown after moving a song file to a folder
  ///
  /// In en, this message translates to:
  /// **'Moved {title} to {path}'**
  String songMovedTo(Object title, Object path);

  /// Snackbar shown when moving a song file fails
  ///
  /// In en, this message translates to:
  /// **'Error moving song: {error}'**
  String songMoveError(Object error);

  /// Snackbar shown after removing a song from the library
  ///
  /// In en, this message translates to:
  /// **'Removed {title} from library'**
  String songRemovedFromLibrary(Object title);

  /// Snackbar shown after a song file is deleted
  ///
  /// In en, this message translates to:
  /// **'Deleted {title}'**
  String songDeleted(Object title);

  /// Snackbar shown when deleting a song file fails
  ///
  /// In en, this message translates to:
  /// **'Error deleting file: {error}'**
  String songDeleteError(Object error);

  /// Snackbar shown while searching online for cover art
  ///
  /// In en, this message translates to:
  /// **'Searching Last.fm, Deezer and iTunes for cover art...'**
  String get coverSearching;

  /// Snackbar shown when no cover art is found online
  ///
  /// In en, this message translates to:
  /// **'No missing cover art found online'**
  String get coverNoneFound;

  /// Snackbar shown after cover art is updated
  ///
  /// In en, this message translates to:
  /// **'Updated cover art for \"{title}\" ({source})'**
  String coverUpdated(Object title, Object source);

  /// Snackbar shown when cover art download fails
  ///
  /// In en, this message translates to:
  /// **'Failed to download cover art'**
  String get coverDownloadFailed;

  /// Snackbar shown when fetching cover art errors
  ///
  /// In en, this message translates to:
  /// **'Error fetching cover: {error}'**
  String coverFetchError(Object error);

  /// Fallback album name when the metadata has no album
  ///
  /// In en, this message translates to:
  /// **'Unknown Album'**
  String get metaUnknownAlbum;

  /// Fallback artist name when unknown
  ///
  /// In en, this message translates to:
  /// **'Unknown Artist'**
  String get metaUnknownArtist;

  /// Title and barrier label of the song options menu sheet
  ///
  /// In en, this message translates to:
  /// **'Song options'**
  String get songMenuTitle;

  /// Short label uncovered while swiping a song row to the left, which opens the song options menu
  ///
  /// In en, this message translates to:
  /// **'Menu'**
  String get songSwipeMenu;

  /// Choice in settings for a swipe on a song row that opens the song options menu
  ///
  /// In en, this message translates to:
  /// **'Song Menu'**
  String get songSwipeMenuTitle;

  /// Short label uncovered while swiping a song row, which opens the add to playlist picker
  ///
  /// In en, this message translates to:
  /// **'Playlist'**
  String get songSwipePlaylist;

  /// Play Next label shared by the song menu, bulk selection, quick action bar, and quick actions settings
  ///
  /// In en, this message translates to:
  /// **'Play next'**
  String get songMenuPlayNext;

  /// Add to Playlist label shared by the song menu, heart menu, quick action bar, and quick actions settings
  ///
  /// In en, this message translates to:
  /// **'Add to playlist'**
  String get songMenuAddToPlaylist;

  /// Add to New Playlist label shared by the song menu, heart menu, quick action bar, and quick actions settings
  ///
  /// In en, this message translates to:
  /// **'Add to new playlist'**
  String get songMenuAddToNewPlaylist;

  /// Title of the dialog shown when sharing a large or high-quality audio file.
  ///
  /// In en, this message translates to:
  /// **'Send a smaller copy?'**
  String get audioShareLargeTitle;

  /// Explains in the share dialog why a smaller MP3 copy is offered; count is the number of songs and size is their combined size.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{This file is {size}.} other{These files add up to {size}.}} Large files can be slow to send, and some apps refuse them.'**
  String audioShareLargeBody(int count, String size);

  /// Title of the share-dialog option that sends a smaller MP3 copy.
  ///
  /// In en, this message translates to:
  /// **'Convert to MP3'**
  String get audioShareConvertOption;

  /// Subtitle of the convert-to-MP3 option in the share dialog.
  ///
  /// In en, this message translates to:
  /// **'Much smaller, ready in a moment'**
  String get audioShareConvertOptionHint;

  /// Title of the share-dialog option that sends the file untouched.
  ///
  /// In en, this message translates to:
  /// **'Keep original'**
  String get audioShareOriginalOption;

  /// Subtitle of the keep-original option in the share dialog.
  ///
  /// In en, this message translates to:
  /// **'Full quality, larger file'**
  String get audioShareOriginalOptionHint;

  /// Shown under the indeterminate progress bar before MP3 conversion reports its first progress.
  ///
  /// In en, this message translates to:
  /// **'Getting started…'**
  String get audioSharePreparing;

  /// Percentage label under the MP3 conversion progress bar.
  ///
  /// In en, this message translates to:
  /// **'{percent}%'**
  String audioShareProgress(int percent);

  /// Checkbox that saves the selected audio-sharing action as the default.
  ///
  /// In en, this message translates to:
  /// **'Always do this'**
  String get audioShareRemember;

  /// Button that shares the untouched audio files.
  ///
  /// In en, this message translates to:
  /// **'Share original'**
  String get audioShareOriginal;

  /// Title of the progress dialog shown while encoding audio in memory.
  ///
  /// In en, this message translates to:
  /// **'Converting to MP3'**
  String get audioShareConverting;

  /// Title of the dialog showing the final size after MP3 conversion.
  ///
  /// In en, this message translates to:
  /// **'Ready to share'**
  String get audioShareReady;

  /// Compares the total share size before and after MP3 conversion.
  ///
  /// In en, this message translates to:
  /// **'Original size {original}\nNew size {converted}'**
  String audioShareSizeComparison(String original, String converted);

  /// Title of the fallback dialog when a smaller MP3 could not be made.
  ///
  /// In en, this message translates to:
  /// **'Share the original?'**
  String get audioShareOriginalTitle;

  /// Explains why MP3 conversion was skipped when it would not reduce the share size.
  ///
  /// In en, this message translates to:
  /// **'An MP3 would be as large as the original or larger. You can still share the original.'**
  String get audioShareNoSavings;

  /// Explains a local encoding failure and offers original file sharing.
  ///
  /// In en, this message translates to:
  /// **'The MP3 couldn’t be made. You can still share the original.'**
  String get audioShareConversionFailed;

  /// Snackbar displayed when reading files or opening the system share sheet fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t share the selected audio.'**
  String get audioShareFailed;

  /// Section heading in Library settings for audio sharing preferences.
  ///
  /// In en, this message translates to:
  /// **'Sharing'**
  String get audioShareSettingsGroup;

  /// Title of the Library settings row that chooses the audio-sharing default.
  ///
  /// In en, this message translates to:
  /// **'Audio sharing'**
  String get audioShareSettingsTitle;

  /// Settings search result description for audio-sharing options.
  ///
  /// In en, this message translates to:
  /// **'Choose how to share local audio files'**
  String get audioShareSettingsSubtitle;

  /// Comma-separated search terms that find the audio-sharing preference in Settings.
  ///
  /// In en, this message translates to:
  /// **'share,sharing,mp3,flac,convert,compress,original,file size'**
  String get audioShareSettingsKeywords;

  /// Audio-sharing preference that prompts before sharing large or high-quality audio.
  ///
  /// In en, this message translates to:
  /// **'Ask for large or high-quality audio'**
  String get audioShareModeAsk;

  /// Audio-sharing preference that opens the share sheet with the original files.
  ///
  /// In en, this message translates to:
  /// **'Always share original files'**
  String get audioShareModeOriginal;

  /// Audio-sharing preference that prepares smaller MP3s and shows a size comparison.
  ///
  /// In en, this message translates to:
  /// **'Always convert to MP3 before sharing'**
  String get audioShareModeMp3;

  /// Share label shared by the song menu, bulk selection bar, and quick actions
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get songMenuShare;

  /// Move to Folder label shared by the song menu, quick action bar, and quick actions settings
  ///
  /// In en, this message translates to:
  /// **'Move to folder'**
  String get songMenuMoveToFolder;

  /// Edit Metadata label shared by the song menu, quick action bar, and quick actions settings
  ///
  /// In en, this message translates to:
  /// **'Edit song'**
  String get songMenuEditMetadata;

  /// Action label to remove from favorites
  ///
  /// In en, this message translates to:
  /// **'Remove from favorites'**
  String get songMenuRemoveFavorite;

  /// Action label to add to favorites
  ///
  /// In en, this message translates to:
  /// **'Add to favorites'**
  String get songMenuAddFavorite;

  /// Action label to suggest the song more often again
  ///
  /// In en, this message translates to:
  /// **'Suggest more'**
  String get songMenuSuggestMore;

  /// Suggest Less label shared by the song menu, heart menu, bulk selection, and quick actions settings
  ///
  /// In en, this message translates to:
  /// **'Suggest less'**
  String get songMenuSuggestLess;

  /// Action label to remove song from current playlist
  ///
  /// In en, this message translates to:
  /// **'Remove from this playlist'**
  String get songMenuRemoveFromPlaylist;

  /// Action label to hide song from library
  ///
  /// In en, this message translates to:
  /// **'Remove from library'**
  String get songMenuRemoveFromLibrary;

  /// Snackbar after adding one song to the end of the play queue
  ///
  /// In en, this message translates to:
  /// **'{title} added to the queue'**
  String songAddedToQueue(String title);

  /// Label of the meter in the song options popup's Insights tab showing how strongly the song matches the listener's taste
  ///
  /// In en, this message translates to:
  /// **'taste match'**
  String get songMenuTasteMatch;

  /// A whole-number percentage in the song options popup's Insights tab
  ///
  /// In en, this message translates to:
  /// **'{value}%'**
  String songMenuPercent(int value);

  /// Stat tile label in the song options popup's Insights tab: how many times the song was played
  ///
  /// In en, this message translates to:
  /// **'plays'**
  String get songMenuStatPlays;

  /// Stat tile label in the song options popup's Insights tab: average share of the song listened to before moving on
  ///
  /// In en, this message translates to:
  /// **'heard'**
  String get songMenuStatCompletion;

  /// Stat tile label in the song options popup's Insights tab: share of plays abandoned early
  ///
  /// In en, this message translates to:
  /// **'skipped'**
  String get songMenuStatSkips;

  /// Stat tile label in the song options popup's Insights tab: when the song was last played
  ///
  /// In en, this message translates to:
  /// **'last played'**
  String get songMenuStatLastPlayed;

  /// Last played value in the song options popup when the song has never been played
  ///
  /// In en, this message translates to:
  /// **'Never'**
  String get songMenuNever;

  /// Last played value in the song options popup when the song was played today
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get songMenuToday;

  /// Last played value in the song options popup, counted in days
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Yesterday} other{{count} days ago}}'**
  String songMenuDaysAgo(int count);

  /// Line in the song options popup's Insights tab ranking the song by play count among all library songs
  ///
  /// In en, this message translates to:
  /// **'#{rank}'**
  String songMenuRank(int rank);

  /// File detail label in the song options popup's Insights tab: the file extension, such as FLAC
  ///
  /// In en, this message translates to:
  /// **'Format'**
  String get songMenuFactFormat;

  /// File detail label in the song options popup's Insights tab: when the file was added to the library
  ///
  /// In en, this message translates to:
  /// **'Added'**
  String get songMenuFactAdded;

  /// File detail label in the song options popup's Insights tab: the song's genre tags
  ///
  /// In en, this message translates to:
  /// **'Genre'**
  String get songMenuFactGenre;

  /// File detail label in the song options popup's Insights tab: the folder the file sits in
  ///
  /// In en, this message translates to:
  /// **'Folder'**
  String get songMenuFactFolder;

  /// File detail label in the song options popup's Insights tab: whether the song has lyrics
  ///
  /// In en, this message translates to:
  /// **'Lyrics'**
  String get songMenuFactLyrics;

  /// Value for the Lyrics detail in the song options popup when the song has lyrics
  ///
  /// In en, this message translates to:
  /// **'Available'**
  String get songMenuFactYes;

  /// Value for the Lyrics detail in the song options popup when the song has no lyrics
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get songMenuFactNo;

  /// Button in the song options popup that appends the song to the end of the play queue
  ///
  /// In en, this message translates to:
  /// **'Add to queue'**
  String get songMenuAddToQueue;

  /// Button and page title in the song options popup that shows play stats and file details for the song
  ///
  /// In en, this message translates to:
  /// **'Song info'**
  String get songMenuInfo;

  /// Button and page title in the song options popup that opens less common actions such as editing metadata, moving the file, and deleting it
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get songMenuMore;

  /// Suffix appended to selected count in bulk selection bar
  ///
  /// In en, this message translates to:
  /// **'selected'**
  String get bulkSelected;

  /// Label for select all button in bulk selection bar
  ///
  /// In en, this message translates to:
  /// **'Select all'**
  String get bulkSelectAll;

  /// Label for the bulk selection bar button that replaces Select all once every song in the current list is selected; clears those songs from the selection
  ///
  /// In en, this message translates to:
  /// **'Select none'**
  String get bulkSelectNone;

  /// Favorite label shared by bulk selection and quick actions
  ///
  /// In en, this message translates to:
  /// **'Favorite'**
  String get bulkFavorite;

  /// Label for unfavorite toggle button in bulk selection bar
  ///
  /// In en, this message translates to:
  /// **'Unfavorite'**
  String get bulkUnfavorite;

  /// Snackbar shown after removing songs from favorites in bulk
  ///
  /// In en, this message translates to:
  /// **'Removed {count} songs from favorites'**
  String bulkRemovedFromFavorites(int count);

  /// Snackbar shown after hiding selected songs from the library in bulk
  ///
  /// In en, this message translates to:
  /// **'Removed {count} songs from library'**
  String bulkRemovedFromLibrary(int count);

  /// Snackbar shown after adding songs to favorites in bulk
  ///
  /// In en, this message translates to:
  /// **'Added {count} songs to favorites'**
  String bulkAddedToFavorites(int count);

  /// Label for playlist button in bulk selection bar
  ///
  /// In en, this message translates to:
  /// **'Playlist'**
  String get bulkPlaylist;

  /// Snackbar shown after adding songs to a playlist in bulk
  ///
  /// In en, this message translates to:
  /// **'Added {count} songs to {name}'**
  String bulkAddedToPlaylist(int count, Object name);

  /// Text showing song count when sharing multiple
  ///
  /// In en, this message translates to:
  /// **'{count} songs'**
  String bulkSongsCount(int count);

  /// Label for metadata edit button in bulk selection bar
  ///
  /// In en, this message translates to:
  /// **'Metadata'**
  String get bulkMetadata;

  /// Title of confirm dialog for hiding songs in bulk
  ///
  /// In en, this message translates to:
  /// **'Hide Songs'**
  String get bulkHideTitle;

  /// Body of confirm dialog for hiding songs in bulk
  ///
  /// In en, this message translates to:
  /// **'Hide {count} selected songs from library?'**
  String bulkHideMessage(int count);

  /// Title of the dialog offering to remove selected songs from the library or delete their files
  ///
  /// In en, this message translates to:
  /// **'Delete Songs'**
  String get bulkDeleteChoiceTitle;

  /// Body of the dialog offering to remove selected songs from the library or delete their files
  ///
  /// In en, this message translates to:
  /// **'What would you like to do with {count} selected songs? Removing keeps the files on your device.'**
  String bulkDeleteChoiceMessage(int count);

  /// Snackbar shown after adding songs to queue in bulk
  ///
  /// In en, this message translates to:
  /// **'Added {count} songs to queue'**
  String bulkAddedToQueue(int count);

  /// Label for move to folder button in bulk selection bar
  ///
  /// In en, this message translates to:
  /// **'Move'**
  String get bulkMove;

  /// Snackbar shown after moving songs to a folder in bulk
  ///
  /// In en, this message translates to:
  /// **'Moved {count} songs to {path}'**
  String bulkMovedTo(int count, Object path);

  /// Snackbar shown when moving songs fails in bulk
  ///
  /// In en, this message translates to:
  /// **'Error moving songs: {error}'**
  String bulkMoveError(Object error);

  /// Snackbar shown after toggling suggest more in bulk
  ///
  /// In en, this message translates to:
  /// **'Will suggest {count} songs more'**
  String bulkWillSuggestMore(int count);

  /// Snackbar shown after toggling suggest less in bulk
  ///
  /// In en, this message translates to:
  /// **'Will suggest {count} songs less'**
  String bulkWillSuggestLess(int count);

  /// Queue pane segment for upcoming tracks
  ///
  /// In en, this message translates to:
  /// **'Up Next'**
  String get queueTabUpNext;

  /// Queue pane segment for saved queues
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get queueTabHistory;

  /// Queue row action: move track to the top of upcoming
  ///
  /// In en, this message translates to:
  /// **'Move to top'**
  String get queueActionMoveToTop;

  /// Remove label shared by queue rows, bulk rename token chips, and the home recommendation dialog
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get queueActionRemove;

  /// Queue row menu: open the full song options sheet
  ///
  /// In en, this message translates to:
  /// **'Song options…'**
  String get queueActionSongOptions;

  /// Title of the dialog confirming upcoming queue clear
  ///
  /// In en, this message translates to:
  /// **'Clear Queue?'**
  String get queueClearDialogTitle;

  /// Body of the clear queue confirmation dialog
  ///
  /// In en, this message translates to:
  /// **'This will remove all upcoming songs from the current queue.'**
  String get queueClearDialogMessage;

  /// Destructive confirm button for clearing the queue or history
  ///
  /// In en, this message translates to:
  /// **'Clear All'**
  String get queueClearAll;

  /// Section header for tracks already played in the queue
  ///
  /// In en, this message translates to:
  /// **'Played'**
  String get queueSectionPlayed;

  /// Section header for the current track
  ///
  /// In en, this message translates to:
  /// **'Now playing'**
  String get queueSectionNowPlaying;

  /// Section header for upcoming tracks
  ///
  /// In en, this message translates to:
  /// **'Up next'**
  String get queueSectionUpNext;

  /// Swipe action label: move track to the top of upcoming
  ///
  /// In en, this message translates to:
  /// **'Add to top'**
  String get queueSwipeAddToTop;

  /// Tooltip for the button that reshuffles upcoming tracks
  ///
  /// In en, this message translates to:
  /// **'Shuffle upcoming'**
  String get queueShuffleUpcomingTooltip;

  /// Tooltip for the button that clears upcoming tracks
  ///
  /// In en, this message translates to:
  /// **'Clear upcoming'**
  String get queueClearUpcomingTooltip;

  /// Song count shared by the queue summary, playlist selector, search results, and session cards
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 song} other{{count} songs}}'**
  String queueSongCount(int count);

  /// Appended after the song count with the remaining duration
  ///
  /// In en, this message translates to:
  /// **', {remaining}'**
  String queueRemainingSuffix(String remaining);

  /// Empty state when there are no tracks in the queue
  ///
  /// In en, this message translates to:
  /// **'Queue is empty'**
  String get queueEmpty;

  /// Tooltip for the remove button on an upcoming row
  ///
  /// In en, this message translates to:
  /// **'Remove from queue'**
  String get queueRemoveFromQueueTooltip;

  /// Label under the track title in the undo bar shown after removing a track
  ///
  /// In en, this message translates to:
  /// **'Removed from queue'**
  String get queueRemovedLabel;

  /// Button that restores a just-removed track
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get queueUndo;

  /// Title of the dialog confirming deletion of all saved queues
  ///
  /// In en, this message translates to:
  /// **'Clear History?'**
  String get historyClearDialogTitle;

  /// Body of the clear history confirmation dialog
  ///
  /// In en, this message translates to:
  /// **'This will delete every saved queue snapshot.'**
  String get historyClearDialogMessage;

  /// Snackbar shown after restoring a saved queue
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Restored 1 track} other{Restored {count} tracks}}'**
  String historyRestoredCount(int count);

  /// Error state when saved queues fail to load
  ///
  /// In en, this message translates to:
  /// **'Could not load history'**
  String get historyLoadError;

  /// Empty state title for the history tab
  ///
  /// In en, this message translates to:
  /// **'No past queues'**
  String get historyEmptyTitle;

  /// Empty state body for the history tab
  ///
  /// In en, this message translates to:
  /// **'Queues you play get saved here automatically.'**
  String get historyEmptyMessage;

  /// Header count of saved queues in history
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 saved queue} other{{count} saved queues}}'**
  String historySavedCount(int count);

  /// Trailing action on the history section header
  ///
  /// In en, this message translates to:
  /// **'Clear all'**
  String get historyClearAllTrailing;

  /// Date group header for queues saved today
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get historyDayToday;

  /// Date group header for queues saved yesterday
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get historyDayYesterday;

  /// Date group header for queues saved within the last week
  ///
  /// In en, this message translates to:
  /// **'This week'**
  String get historyDayThisWeek;

  /// Date group header for queues saved within the last month
  ///
  /// In en, this message translates to:
  /// **'This month'**
  String get historyDayThisMonth;

  /// Earlier label shared by queue history day groups and the lyric timing slider
  ///
  /// In en, this message translates to:
  /// **'Earlier'**
  String get historyDayEarlier;

  /// Fallback name for a saved queue that came from shuffle
  ///
  /// In en, this message translates to:
  /// **'Shuffled queue'**
  String get snapshotShuffledQueue;

  /// When a saved queue on Home is from, if that was yesterday
  ///
  /// In en, this message translates to:
  /// **'Yesterday, {time}'**
  String queueSavedYesterday(String time);

  /// Fallback name for a saved queue
  ///
  /// In en, this message translates to:
  /// **'Saved queue'**
  String get snapshotSavedQueue;

  /// Shown when none of a saved queue's tracks exist anymore
  ///
  /// In en, this message translates to:
  /// **'None of these tracks are still in your library.'**
  String get snapshotEmptyTracks;

  /// Count of tracks not shown in an expanded saved queue
  ///
  /// In en, this message translates to:
  /// **'+{count} more'**
  String snapshotMoreHidden(int count);

  /// Count of saved-queue tracks no longer in the library
  ///
  /// In en, this message translates to:
  /// **'{count} missing from library'**
  String snapshotMissingCount(int count);

  /// Separator between metadata items on a single line
  ///
  /// In en, this message translates to:
  /// **', '**
  String get queueMetaSeparator;

  /// Shuffle-and-play button on the song list header
  ///
  /// In en, this message translates to:
  /// **'Shuffle'**
  String get songListShuffle;

  /// Play label shared by the song list header, queue row menu, and floating dock
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get songListPlay;

  /// Pause label shared by song lists, the now playing bar, the floating dock, and calibration
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get songListPause;

  /// Play button label when this list is the current queue but paused
  ///
  /// In en, this message translates to:
  /// **'Resume'**
  String get songListResume;

  /// Tooltip for the cover fetch button on an artist page
  ///
  /// In en, this message translates to:
  /// **'Fetch Artist Cover Online'**
  String get songListFetchArtistCover;

  /// Tooltip for the cover fetch button on an album page
  ///
  /// In en, this message translates to:
  /// **'Fetch Album Cover Online'**
  String get songListFetchAlbumCover;

  /// Tooltip for the cover fetch button on a playlist or other list
  ///
  /// In en, this message translates to:
  /// **'Fetch Cover Online'**
  String get songListFetchCover;

  /// Tooltip for the playlist overflow menu button
  ///
  /// In en, this message translates to:
  /// **'Playlist Options'**
  String get songListPlaylistOptions;

  /// Pick-songs-to-merge title shared by the library, gradient detail, and merged songs screens
  ///
  /// In en, this message translates to:
  /// **'Select Songs to Merge'**
  String get songListSelectSongsToMerge;

  /// Snackbar shared after songs are merged from the song list, gradient detail, or library
  ///
  /// In en, this message translates to:
  /// **'Merged {count} songs'**
  String songListMergedSongs(int count);

  /// Generic "Error: {error}" text shared by merge, indexer, merged-library, folder, and playlist load failures
  ///
  /// In en, this message translates to:
  /// **'Error: {error}'**
  String songListMergeError(Object error);

  /// Tooltip for the merge songs button
  ///
  /// In en, this message translates to:
  /// **'Merge Songs'**
  String get songListMergeSongs;

  /// Empty state when a list has no songs
  ///
  /// In en, this message translates to:
  /// **'No songs in this list'**
  String get songListEmpty;

  /// Generic rename action label
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get actionRename;

  /// Rename Playlist title shared by the song list and playlists screens
  ///
  /// In en, this message translates to:
  /// **'Rename Playlist'**
  String get songListRenamePlaylist;

  /// Title of the delete playlist confirmation
  ///
  /// In en, this message translates to:
  /// **'Delete Playlist'**
  String get songListDeletePlaylist;

  /// Body of the delete playlist confirmation
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete \"{title}\"?'**
  String songListDeletePlaylistConfirm(Object title);

  /// Snackbar while searching online artwork for an artist or album
  ///
  /// In en, this message translates to:
  /// **'Searching online for {name} artwork...'**
  String songListSearchingArtwork(Object name);

  /// Title of the artwork picker for an artist or album
  ///
  /// In en, this message translates to:
  /// **'Select Artwork for {name}'**
  String songListSelectArtwork(Object name);

  /// Artwork picker option to use the default collection artwork
  ///
  /// In en, this message translates to:
  /// **'Use Default Artwork'**
  String get songListUseDefaultArtwork;

  /// Subtitle of the default artwork option
  ///
  /// In en, this message translates to:
  /// **'Remove custom artwork'**
  String get songListRemoveCustomArtwork;

  /// Artwork picker option to pick a local image
  ///
  /// In en, this message translates to:
  /// **'Choose Custom Image'**
  String get songListChooseCustomImage;

  /// Subtitle of the choose custom image option
  ///
  /// In en, this message translates to:
  /// **'Select image from device storage'**
  String get songListSelectFromDevice;

  /// Artwork picker tile title naming the online source
  ///
  /// In en, this message translates to:
  /// **'Artwork from {source}'**
  String songListArtworkFrom(Object source);

  /// Artwork picker message when no online results exist
  ///
  /// In en, this message translates to:
  /// **'No online artwork options found'**
  String get songListNoOnlineArtwork;

  /// Snackbar after restoring the default collection artwork
  ///
  /// In en, this message translates to:
  /// **'Default artwork restored'**
  String get songListDefaultArtworkRestored;

  /// Snackbar after artwork is updated for an artist or album
  ///
  /// In en, this message translates to:
  /// **'Updated artwork for {name}'**
  String songListArtworkUpdated(Object name);

  /// Snackbar while downloading chosen artwork
  ///
  /// In en, this message translates to:
  /// **'Downloading artwork...'**
  String get songListDownloadingArtwork;

  /// Snackbar when downloading chosen artwork fails
  ///
  /// In en, this message translates to:
  /// **'Failed to download artwork'**
  String get songListArtworkDownloadFailed;

  /// Albums label shared by artist detail sections, search filters, and the library albums tab
  ///
  /// In en, this message translates to:
  /// **'Albums'**
  String get gradientDetailAlbums;

  /// Songs label shared by detail sections, search filters, backup diff rows, and session stats
  ///
  /// In en, this message translates to:
  /// **'Songs'**
  String get gradientDetailSongs;

  /// Chip that clears the album filter on an artist page
  ///
  /// In en, this message translates to:
  /// **'Show all'**
  String get gradientDetailShowAll;

  /// Album count shown under the stats on an artist page
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 album} other{{count} albums}}'**
  String gradientDetailAlbumCount(int count);

  /// Title of sync category toggle for play stats
  ///
  /// In en, this message translates to:
  /// **'Play stats'**
  String get syncPlayStats;

  /// Subtitle hint for play stats sync category
  ///
  /// In en, this message translates to:
  /// **'Listening history and play counts'**
  String get syncPlayStatsHint;

  /// Subtitle hint for favorites sync category
  ///
  /// In en, this message translates to:
  /// **'Favorite songs'**
  String get syncFavoritesHint;

  /// Title of sync category toggle for suggest-less songs
  ///
  /// In en, this message translates to:
  /// **'Suggest less'**
  String get syncSuggestLess;

  /// Subtitle hint for suggest-less sync category
  ///
  /// In en, this message translates to:
  /// **'Songs you asked to see less of'**
  String get syncSuggestLessHint;

  /// Title and subtitle of sync category toggle for hidden songs
  ///
  /// In en, this message translates to:
  /// **'Hidden songs'**
  String get syncHiddenSongs;

  /// Subtitle hint for playlists sync category
  ///
  /// In en, this message translates to:
  /// **'All playlists'**
  String get syncPlaylistsHint;

  /// Title of sync category toggle for merged songs
  ///
  /// In en, this message translates to:
  /// **'Merged songs'**
  String get syncMergedSongs;

  /// Subtitle hint for merged songs sync category
  ///
  /// In en, this message translates to:
  /// **'Merged song groups'**
  String get syncMergedSongsHint;

  /// Title of sync category toggle for app settings
  ///
  /// In en, this message translates to:
  /// **'App settings'**
  String get syncAppSettings;

  /// Subtitle hint for app settings sync category
  ///
  /// In en, this message translates to:
  /// **'Theme, playback, and UI preferences'**
  String get syncAppSettingsHint;

  /// Title of sync category toggle for artist art
  ///
  /// In en, this message translates to:
  /// **'Artist art'**
  String get syncArtistArt;

  /// Subtitle hint for artist art sync category
  ///
  /// In en, this message translates to:
  /// **'Online artist cover choices'**
  String get syncArtistArtHint;

  /// Title of sync category toggle for album art
  ///
  /// In en, this message translates to:
  /// **'Album art'**
  String get syncAlbumArt;

  /// Subtitle hint for album art sync category
  ///
  /// In en, this message translates to:
  /// **'Online album cover choices'**
  String get syncAlbumArtHint;

  /// Title of sync category toggle for queue history
  ///
  /// In en, this message translates to:
  /// **'Queue history'**
  String get syncQueueHistory;

  /// Subtitle hint for queue history sync category
  ///
  /// In en, this message translates to:
  /// **'Recently played queues'**
  String get syncQueueHistoryHint;

  /// Title of sync category toggle for the current playback queue
  ///
  /// In en, this message translates to:
  /// **'Current queue'**
  String get syncCurrentQueue;

  /// Subtitle hint for current queue sync category
  ///
  /// In en, this message translates to:
  /// **'Uploaded automatically; downloaded only when you sync manually'**
  String get syncCurrentQueueHint;

  /// Title of switch choosing whether a manual sync replaces the local queue with the cloud queue
  ///
  /// In en, this message translates to:
  /// **'Prefer cloud queue'**
  String get syncPreferCloudQueue;

  /// Subtitle of the prefer cloud queue switch
  ///
  /// In en, this message translates to:
  /// **'On: Sync now replaces this device\'s queue with the cloud queue. Off: this device\'s queue is kept and uploaded.'**
  String get syncPreferCloudQueueHint;

  /// Group header for privacy info in sync settings
  ///
  /// In en, this message translates to:
  /// **'Privacy'**
  String get syncPrivacy;

  /// Title of end-to-end encryption info tile
  ///
  /// In en, this message translates to:
  /// **'End-to-end encrypted'**
  String get syncEncryptedTitle;

  /// Body of end-to-end encryption info tile
  ///
  /// In en, this message translates to:
  /// **'Your data is encrypted on this device before upload. The server only stores ciphertext and cannot read your library, history, or settings.'**
  String get syncEncryptedBody;

  /// Title of recovery key info tile
  ///
  /// In en, this message translates to:
  /// **'Recovery key'**
  String get syncRecoveryKeyTitle;

  /// Body of recovery key info tile
  ///
  /// In en, this message translates to:
  /// **'If you forget your password, only your recovery key can restore access. Nobody else can.'**
  String get syncRecoveryKeyBody;

  /// Group header for account section in sync settings
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get syncAccount;

  /// Fallback title when username missing in account tile
  ///
  /// In en, this message translates to:
  /// **'Signed in'**
  String get syncSignedIn;

  /// Fallback subtitle when server URL missing in account tile
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get syncConnected;

  /// Label for log out button in sync settings
  ///
  /// In en, this message translates to:
  /// **'Log out'**
  String get syncLogOut;

  /// Body of log out confirmation dialog
  ///
  /// In en, this message translates to:
  /// **'Sync stops on this device. Local and cloud data are both kept.'**
  String get syncLogOutBody;

  /// Label for confirm button to log out and change server
  ///
  /// In en, this message translates to:
  /// **'Log out and change'**
  String get syncLogOutAndChange;

  /// Group header for cloud status section
  ///
  /// In en, this message translates to:
  /// **'Cloud'**
  String get syncCloud;

  /// Label for last synced timestamp row
  ///
  /// In en, this message translates to:
  /// **'Last synced'**
  String get syncLastSynced;

  /// Never label shared by the sync status and the auto-delete-backups option
  ///
  /// In en, this message translates to:
  /// **'Never'**
  String get syncNever;

  /// Label showing used vs total cloud quota
  ///
  /// In en, this message translates to:
  /// **'{used} of {quota} used'**
  String syncUsedOfQuota(Object used, Object quota);

  /// Relative time label for just now
  ///
  /// In en, this message translates to:
  /// **'Just now'**
  String get syncJustNow;

  /// Relative time label for minutes ago
  ///
  /// In en, this message translates to:
  /// **'{count}m ago'**
  String syncMinutesAgo(int count);

  /// Relative time label for hours ago
  ///
  /// In en, this message translates to:
  /// **'{count}h ago'**
  String syncHoursAgo(int count);

  /// Relative time label for days ago
  ///
  /// In en, this message translates to:
  /// **'{count}d ago'**
  String syncDaysAgo(int count);

  /// Title of auto sync toggle
  ///
  /// In en, this message translates to:
  /// **'Auto sync'**
  String get syncAutoSync;

  /// Subtitle hint for auto sync toggle
  ///
  /// In en, this message translates to:
  /// **'Sync in the background while the app is open'**
  String get syncAutoSyncHint;

  /// Label for sync now tile
  ///
  /// In en, this message translates to:
  /// **'Sync now'**
  String get syncNow;

  /// Subtitle for sync now tile when no error
  ///
  /// In en, this message translates to:
  /// **'Merge this device with the cloud'**
  String get syncMergeDeviceHint;

  /// Subtitle for sync now tile showing last error
  ///
  /// In en, this message translates to:
  /// **'Last error: {error}'**
  String syncLastError(Object error);

  /// Group header for sync categories section
  ///
  /// In en, this message translates to:
  /// **'What gets synced'**
  String get syncWhatGetsSynced;

  /// Group header for device stats attribution section
  ///
  /// In en, this message translates to:
  /// **'Device Stats Attribution'**
  String get syncDeviceStatsAttribution;

  /// Label for this device's play count
  ///
  /// In en, this message translates to:
  /// **'This Device'**
  String get syncThisDevice;

  /// Label for other devices' play count
  ///
  /// In en, this message translates to:
  /// **'Other Devices'**
  String get syncOtherDevices;

  /// Label for total library play count
  ///
  /// In en, this message translates to:
  /// **'Total Library Stats'**
  String get syncTotalLibraryStats;

  /// Label showing play count with number
  ///
  /// In en, this message translates to:
  /// **'{count} plays'**
  String syncPlays(int count);

  /// Group header for danger zone section
  ///
  /// In en, this message translates to:
  /// **'Danger zone'**
  String get syncDangerZone;

  /// Title of overwrite cloud tile
  ///
  /// In en, this message translates to:
  /// **'Overwrite cloud with this device'**
  String get syncOverwriteCloudTile;

  /// Subtitle hint for overwrite cloud tile
  ///
  /// In en, this message translates to:
  /// **'Replace all cloud data with what is on this device'**
  String get syncOverwriteCloudTileHint;

  /// Title of replace device tile
  ///
  /// In en, this message translates to:
  /// **'Replace this device with cloud'**
  String get syncReplaceDeviceTile;

  /// Subtitle hint for replace device tile
  ///
  /// In en, this message translates to:
  /// **'Erase synced data on this device and use the cloud copy'**
  String get syncReplaceDeviceTileHint;

  /// Title of change password tile
  ///
  /// In en, this message translates to:
  /// **'Change password'**
  String get syncChangePassword;

  /// Title of new recovery key tile
  ///
  /// In en, this message translates to:
  /// **'New recovery key'**
  String get syncNewRecoveryKey;

  /// Subtitle hint for new recovery key tile
  ///
  /// In en, this message translates to:
  /// **'The old recovery key stops working'**
  String get syncNewRecoveryKeyHint;

  /// Title of change server tile
  ///
  /// In en, this message translates to:
  /// **'Change server'**
  String get syncChangeServer;

  /// Subtitle hint for change server tile
  ///
  /// In en, this message translates to:
  /// **'Requires logging out first'**
  String get syncChangeServerHint;

  /// Body of change server confirmation dialog
  ///
  /// In en, this message translates to:
  /// **'You will be logged out of the current server first. Local data is kept.'**
  String get syncChangeServerBody;

  /// Title of delete cloud account tile
  ///
  /// In en, this message translates to:
  /// **'Delete cloud account'**
  String get syncDeleteCloudAccount;

  /// Subtitle hint for delete cloud account tile
  ///
  /// In en, this message translates to:
  /// **'Removes cloud data permanently. Local data is kept'**
  String get syncDeleteCloudAccountHint;

  /// Body of delete cloud account confirmation dialog
  ///
  /// In en, this message translates to:
  /// **'Your cloud account and all encrypted data on the server are deleted permanently. Data on this device is kept.'**
  String get syncDeleteCloudAccountBody;

  /// Title of overwrite cloud confirmation dialog
  ///
  /// In en, this message translates to:
  /// **'Overwrite cloud'**
  String get syncOverwriteCloud;

  /// Body of overwrite cloud confirmation dialog
  ///
  /// In en, this message translates to:
  /// **'All data in the cloud will be replaced by this device. Other devices will be asked to choose how to continue. This device keeps its data.'**
  String get syncOverwriteCloudBody;

  /// Checkbox label in overwrite cloud dialog
  ///
  /// In en, this message translates to:
  /// **'I understand the cloud data will be lost'**
  String get syncOverwriteCloudCheckbox;

  /// Confirm button label in overwrite cloud dialog
  ///
  /// In en, this message translates to:
  /// **'Overwrite'**
  String get syncOverwrite;

  /// Title of replace device confirmation dialog
  ///
  /// In en, this message translates to:
  /// **'Replace this device'**
  String get syncReplaceDevice;

  /// Body of replace device confirmation dialog
  ///
  /// In en, this message translates to:
  /// **'Synced data on this device (stats, favorites, playlists, and so on) will be erased and replaced by the cloud copy. Music files are not touched.'**
  String get syncReplaceDeviceBody;

  /// Checkbox label in replace device dialog
  ///
  /// In en, this message translates to:
  /// **'I understand local synced data will be lost'**
  String get syncReplaceDeviceCheckbox;

  /// Confirm button label in replace device dialog
  ///
  /// In en, this message translates to:
  /// **'Replace'**
  String get syncReplace;

  /// Label for current password field
  ///
  /// In en, this message translates to:
  /// **'Current password'**
  String get syncCurrentPassword;

  /// Label for new password field
  ///
  /// In en, this message translates to:
  /// **'New password'**
  String get syncNewPassword;

  /// Label for the password input field in sync onboarding and confirmation dialogs
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get syncPassword;

  /// Snackbar shown after the sync account password is changed
  ///
  /// In en, this message translates to:
  /// **'Password changed'**
  String get syncPasswordChanged;

  /// Button label to generate a new sync recovery key
  ///
  /// In en, this message translates to:
  /// **'Generate'**
  String get syncGenerate;

  /// Group header label for Now Playing appearance options
  ///
  /// In en, this message translates to:
  /// **'Now Playing'**
  String get appearanceGroupNowPlaying;

  /// Heading for navigation appearance settings.
  ///
  /// In en, this message translates to:
  /// **'Navigation'**
  String get appearanceGroupNavigation;

  /// Setting that controls the shape of the bottom navigation bar.
  ///
  /// In en, this message translates to:
  /// **'Bottom navigation shape'**
  String get appearanceBottomNavShapeTitle;

  /// Bottom navigation shape option using the default shape.
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get appearanceBottomNavShapeDefault;

  /// Bottom navigation shape option that follows the current screen.
  ///
  /// In en, this message translates to:
  /// **'Match screen'**
  String get appearanceBottomNavShapeScreen;

  /// Bottom navigation shape option using a custom shape.
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get appearanceBottomNavShapeCustom;

  /// Setting label for the bottom navigation corner radius.
  ///
  /// In en, this message translates to:
  /// **'Corner radius'**
  String get appearanceBottomNavRadiusTitle;

  /// Formatted corner radius value; {radius} is the configured size in dp.
  ///
  /// In en, this message translates to:
  /// **'{radius} dp'**
  String appearanceBottomNavRadiusValue(int radius);

  /// Heading for scrolling appearance settings.
  ///
  /// In en, this message translates to:
  /// **'Scrolling'**
  String get appearanceGroupScrolling;

  /// Setting label for curved scrollbar corners.
  ///
  /// In en, this message translates to:
  /// **'Curved scrollbar'**
  String get appearanceCurvedScrollbarTitle;

  /// Explains that the scrollbar follows display corners at the screen edge.
  ///
  /// In en, this message translates to:
  /// **'Follow the display corners when a list reaches the screen edge'**
  String get appearanceCurvedScrollbarSubtitle;

  /// Setting label for the scrollbar corner radius.
  ///
  /// In en, this message translates to:
  /// **'Scrollbar corner radius'**
  String get appearanceScrollbarRadiusTitle;

  /// Scrollbar radius option that selects a suitable value automatically.
  ///
  /// In en, this message translates to:
  /// **'Automatic'**
  String get appearanceScrollbarRadiusAutomatic;

  /// Scrollbar radius option with square corners.
  ///
  /// In en, this message translates to:
  /// **'Square'**
  String get appearanceScrollbarRadiusSquare;

  /// Formatted scrollbar corner radius; {radius} is the configured size in dp.
  ///
  /// In en, this message translates to:
  /// **'{radius} dp'**
  String appearanceScrollbarRadiusValue(int radius);

  /// Title for the audio visualizer style setting
  ///
  /// In en, this message translates to:
  /// **'Audio Visualizer'**
  String get appearanceVisualizerTitle;

  /// Subtitle describing the audio visualizer options
  ///
  /// In en, this message translates to:
  /// **'Bars over the artwork while playing — synced follows the song, bass on the left'**
  String get appearanceVisualizerSubtitle;

  /// Option label for the classic visualizer mode
  ///
  /// In en, this message translates to:
  /// **'Classic'**
  String get appearanceVisualizerClassic;

  /// Option label for the synced visualizer mode
  ///
  /// In en, this message translates to:
  /// **'Synced'**
  String get appearanceVisualizerSynced;

  /// Title for the progress bar style setting
  ///
  /// In en, this message translates to:
  /// **'Progress Bar Style'**
  String get appearanceProgressBarTitle;

  /// Subtitle shown when the basic progress bar is selected
  ///
  /// In en, this message translates to:
  /// **'Simple line progress bar'**
  String get appearanceProgressBasicSubtitle;

  /// Subtitle shown when the waveform progress bar is selected
  ///
  /// In en, this message translates to:
  /// **'Static audio waveform'**
  String get appearanceProgressWaveformSubtitle;

  /// Subtitle shown when the sound-reactive progress bar is selected
  ///
  /// In en, this message translates to:
  /// **'Sound-reactive dynamic waveform with live spectrum & beat response'**
  String get appearanceProgressReactiveSubtitle;

  /// Option label for the standard (basic) progress bar
  ///
  /// In en, this message translates to:
  /// **'Standard'**
  String get appearanceProgressStandard;

  /// Option label for the waveform progress bar
  ///
  /// In en, this message translates to:
  /// **'Waveform'**
  String get appearanceProgressWaveform;

  /// Option label for the sound-reactive progress bar
  ///
  /// In en, this message translates to:
  /// **'Sound Reactive'**
  String get appearanceProgressSoundReactive;

  /// Title for the waveform scrubbing haptics toggle
  ///
  /// In en, this message translates to:
  /// **'Waveform Scrubbing Haptics'**
  String get appearanceHapticsTitle;

  /// Subtitle for the waveform scrubbing haptics toggle
  ///
  /// In en, this message translates to:
  /// **'Haptic feedback for each bar while seeking'**
  String get appearanceHapticsSubtitle;

  /// Title for the player cover sizing setting
  ///
  /// In en, this message translates to:
  /// **'Player Cover Sizing'**
  String get appearanceCoverSizingTitle;

  /// Subtitle for the player cover sizing setting
  ///
  /// In en, this message translates to:
  /// **'Auto-fit or preserve source aspect ratio'**
  String get appearanceCoverSizingSubtitle;

  /// Option label for auto-fit cover sizing
  ///
  /// In en, this message translates to:
  /// **'Auto Fit'**
  String get appearanceCoverAutoFit;

  /// Option label for source-size cover sizing
  ///
  /// In en, this message translates to:
  /// **'Source Size'**
  String get appearanceCoverSourceSize;

  /// Title for the immersive full-bleed design toggle
  ///
  /// In en, this message translates to:
  /// **'Immersive design'**
  String get appearanceImmersiveTitle;

  /// Subtitle for the immersive full-bleed design toggle
  ///
  /// In en, this message translates to:
  /// **'Colour from the cover on the player, album and artist pages'**
  String get appearanceImmersiveSubtitle;

  /// Title for the toggle that chooses what a horizontal swipe in the player does
  ///
  /// In en, this message translates to:
  /// **'Swipe changes pane'**
  String get appearancePlayerSwipeTitle;

  /// Subtitle for the toggle that chooses what a horizontal swipe in the player does
  ///
  /// In en, this message translates to:
  /// **'Left and right swipes move between the lyrics and the cover. Turn off to switch tracks instead.'**
  String get appearancePlayerSwipeSubtitle;

  /// Group header label for player motion settings
  ///
  /// In en, this message translates to:
  /// **'Player motion'**
  String get appearanceGroupPlayerMotion;

  /// Title for the beat-reactive cover toggle
  ///
  /// In en, this message translates to:
  /// **'Beat-reactive cover'**
  String get appearanceBeatCoverTitle;

  /// Subtitle shown when beat-reactive cover is unavailable
  ///
  /// In en, this message translates to:
  /// **'Unavailable while immersive design is on'**
  String get appearanceBeatCoverUnavailable;

  /// Subtitle for the beat-reactive cover toggle
  ///
  /// In en, this message translates to:
  /// **'Album art pulses with the beat'**
  String get appearanceBeatCoverSubtitle;

  /// Title for the cover reaction intensity setting
  ///
  /// In en, this message translates to:
  /// **'Cover intensity'**
  String get appearanceCoverIntensityTitle;

  /// Subtitle for the cover reaction intensity setting
  ///
  /// In en, this message translates to:
  /// **'How strongly the cover reacts'**
  String get appearanceCoverIntensitySubtitle;

  /// Title for the spin artwork while playing toggle
  ///
  /// In en, this message translates to:
  /// **'Spin artwork while playing'**
  String get appearanceSpinArtworkTitle;

  /// Subtitle for the spin artwork while playing toggle
  ///
  /// In en, this message translates to:
  /// **'Artwork turns slowly in the minimized bottom bar while a song plays'**
  String get appearanceSpinArtworkSubtitle;

  /// Title for the beat-reactive particles toggle
  ///
  /// In en, this message translates to:
  /// **'Beat-reactive particles'**
  String get appearanceParticlesTitle;

  /// Subtitle for the beat-reactive particles toggle
  ///
  /// In en, this message translates to:
  /// **'Floating particles that drift and breathe with the music'**
  String get appearanceParticlesSubtitle;

  /// Title for the particle density setting
  ///
  /// In en, this message translates to:
  /// **'Particle density'**
  String get appearanceParticleDensityTitle;

  /// Subtitle for the particle density setting
  ///
  /// In en, this message translates to:
  /// **'How many particles and how lively'**
  String get appearanceParticleDensitySubtitle;

  /// Title for the beat sync offset setting
  ///
  /// In en, this message translates to:
  /// **'Beat sync offset'**
  String get appearanceBeatOffsetTitle;

  /// Subtitle shown when no beat sync offset is set
  ///
  /// In en, this message translates to:
  /// **'No offset — raise it if the pulse feels early'**
  String get appearanceBeatOffsetNone;

  /// Label showing the beat sync offset in milliseconds
  ///
  /// In en, this message translates to:
  /// **'{ms} ms'**
  String appearanceBeatOffsetValue(int ms);

  /// Label showing the beat sync offset in ms with a Bluetooth hint
  ///
  /// In en, this message translates to:
  /// **'{ms} ms (raise for Bluetooth)'**
  String appearanceBeatOffsetBluetooth(int ms);

  /// Title for the beat sync calibration entry
  ///
  /// In en, this message translates to:
  /// **'Calibrate beat sync'**
  String get appearanceCalibrateTitle;

  /// Subtitle for the beat sync calibration entry
  ///
  /// In en, this message translates to:
  /// **'Line up particles with a click track by ear'**
  String get appearanceCalibrateSubtitle;

  /// Title and group label for the app icon setting
  ///
  /// In en, this message translates to:
  /// **'App icon'**
  String get appearanceAppIcon;

  /// Label for the minimum intensity level
  ///
  /// In en, this message translates to:
  /// **'Min'**
  String get appearanceIntensityMin;

  /// Label for the subtle intensity level
  ///
  /// In en, this message translates to:
  /// **'Subtle'**
  String get appearanceIntensitySubtle;

  /// Label for the balanced intensity level
  ///
  /// In en, this message translates to:
  /// **'Balanced'**
  String get appearanceIntensityBalanced;

  /// Label for the bold intensity level
  ///
  /// In en, this message translates to:
  /// **'Bold'**
  String get appearanceIntensityBold;

  /// Label for the maximum intensity level
  ///
  /// In en, this message translates to:
  /// **'Max'**
  String get appearanceIntensityMax;

  /// Custom label shared by the intensity options and the bulk rename format preset
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get appearanceIntensityCustom;

  /// Title for the export app data action
  ///
  /// In en, this message translates to:
  /// **'Export App Data'**
  String get backupExportAppData;

  /// Subtitle for the export app data action
  ///
  /// In en, this message translates to:
  /// **'Backup your stats, favorites, and playlists'**
  String get backupExportAppDataSubtitle;

  /// Snackbar shown when an app data export fails
  ///
  /// In en, this message translates to:
  /// **'Export failed: {error}'**
  String backupExportFailed(Object error);

  /// Title for the import app data action
  ///
  /// In en, this message translates to:
  /// **'Import App Data'**
  String get backupImportAppData;

  /// Subtitle for the import app data action
  ///
  /// In en, this message translates to:
  /// **'Restore data from a backup (replaces all)'**
  String get backupImportAppDataSubtitle;

  /// Title for the manage backups action
  ///
  /// In en, this message translates to:
  /// **'Manage Backups'**
  String get backupManageBackups;

  /// Subtitle for the manage backups action
  ///
  /// In en, this message translates to:
  /// **'Create, restore, and manage app backups'**
  String get backupManageBackupsSubtitle;

  /// Group header label for automatic backups
  ///
  /// In en, this message translates to:
  /// **'Automatic Backups'**
  String get backupAutomaticBackups;

  /// Title for the automatic backup frequency setting
  ///
  /// In en, this message translates to:
  /// **'Auto Backup'**
  String get backupAutoBackup;

  /// Subtitle for the automatic backup frequency setting
  ///
  /// In en, this message translates to:
  /// **'How often a backup is taken'**
  String get backupAutoBackupSubtitle;

  /// Title for the automatic backup content setting
  ///
  /// In en, this message translates to:
  /// **'Auto Backup Content'**
  String get backupAutoBackupContent;

  /// Subtitle for the automatic backup content setting
  ///
  /// In en, this message translates to:
  /// **'What data is included in automatic backups'**
  String get backupAutoBackupContentSubtitle;

  /// Subtitle in the automatic backup content dialog
  ///
  /// In en, this message translates to:
  /// **'Select content for automatic backups'**
  String get backupAutoBackupContentDialogSubtitle;

  /// Save label shared by the backup options dialog, backup settings, and the default app dialog confirm
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get backupSave;

  /// Title for the auto-delete old backups setting
  ///
  /// In en, this message translates to:
  /// **'Auto-Delete Old Backups'**
  String get backupAutoDeleteOld;

  /// Subtitle for the auto-delete old backups setting
  ///
  /// In en, this message translates to:
  /// **'Discard backups older than this'**
  String get backupAutoDeleteOldSubtitle;

  /// Option label for disabled backup frequency
  ///
  /// In en, this message translates to:
  /// **'Disabled'**
  String get backupFrequencyDisabled;

  /// Option label for every 24 hours backup frequency
  ///
  /// In en, this message translates to:
  /// **'Every 24 hours'**
  String get backupFrequencyEvery24Hours;

  /// Option label for every 48 hours backup frequency
  ///
  /// In en, this message translates to:
  /// **'Every 48 hours'**
  String get backupFrequencyEvery48Hours;

  /// Option label for every 3 days backup frequency
  ///
  /// In en, this message translates to:
  /// **'Every 3 days'**
  String get backupFrequencyEvery3Days;

  /// Option label for every 7 days backup frequency
  ///
  /// In en, this message translates to:
  /// **'Every 7 days'**
  String get backupFrequencyEvery7Days;

  /// Option label for deleting backups after N days
  ///
  /// In en, this message translates to:
  /// **'{count} days'**
  String backupDeleteAfterDays(int count);

  /// Title of the export options dialog
  ///
  /// In en, this message translates to:
  /// **'Export Options'**
  String get backupExportOptionsTitle;

  /// Instruction label in the export options dialog
  ///
  /// In en, this message translates to:
  /// **'Select content to export:'**
  String get backupExportSelectContent;

  /// Checkbox title for including user stats in a backup
  ///
  /// In en, this message translates to:
  /// **'User Stats'**
  String get backupContentUserStats;

  /// Subtitle for including user stats in a backup
  ///
  /// In en, this message translates to:
  /// **'Play counts, sessions, fun stats'**
  String get backupContentUserStatsSubtitle;

  /// Checkbox title for including user data in a backup
  ///
  /// In en, this message translates to:
  /// **'User Data'**
  String get backupContentUserData;

  /// Subtitle for including user data in a backup
  ///
  /// In en, this message translates to:
  /// **'Favorites, hidden, playlists'**
  String get backupContentUserDataSubtitle;

  /// Checkbox title for including user settings in a backup
  ///
  /// In en, this message translates to:
  /// **'User Settings'**
  String get backupContentUserSettings;

  /// Subtitle for including user settings in a backup
  ///
  /// In en, this message translates to:
  /// **'Theme, sort order, preferences'**
  String get backupContentUserSettingsSubtitle;

  /// Subtitle for including cover cache in a backup
  ///
  /// In en, this message translates to:
  /// **'Album artwork images'**
  String get backupContentCoverCacheSubtitle;

  /// Subtitle for including library cache in a backup
  ///
  /// In en, this message translates to:
  /// **'Cached song metadata'**
  String get backupContentLibraryCacheSubtitle;

  /// Subtitle for including search index in a backup
  ///
  /// In en, this message translates to:
  /// **'Indexed search data'**
  String get backupContentSearchIndexSubtitle;

  /// Subtitle for including waveform cache in a backup
  ///
  /// In en, this message translates to:
  /// **'Audio waveform data'**
  String get backupContentWaveformCacheSubtitle;

  /// Subtitle for including color cache in a backup
  ///
  /// In en, this message translates to:
  /// **'Album color themes'**
  String get backupContentColorCacheSubtitle;

  /// Subtitle for including lyrics cache in a backup
  ///
  /// In en, this message translates to:
  /// **'Stored lyrics data'**
  String get backupContentLyricsCacheSubtitle;

  /// Uppercase label for the cancel button in dialogs
  ///
  /// In en, this message translates to:
  /// **'CANCEL'**
  String get backupCancelUpper;

  /// Uppercase label for the export button in export dialog
  ///
  /// In en, this message translates to:
  /// **'EXPORT'**
  String get backupExportUpper;

  /// Uppercase label for the continue button in import confirmation
  ///
  /// In en, this message translates to:
  /// **'CONTINUE'**
  String get backupContinueUpper;

  /// Title of the import data confirmation dialog
  ///
  /// In en, this message translates to:
  /// **'Import Data'**
  String get backupImportDataTitle;

  /// Warning text shown before importing data
  ///
  /// In en, this message translates to:
  /// **'This will replace ALL existing data with the imported data.\n\nYour current stats, favorites, playlists, and settings will be overwritten.\n\nThis action cannot be undone.'**
  String get backupImportWarning;

  /// Progress label shown while importing data
  ///
  /// In en, this message translates to:
  /// **'Importing…'**
  String get backupImportingLabel;

  /// Title of the importing data progress dialog
  ///
  /// In en, this message translates to:
  /// **'Importing data'**
  String get backupImportingTitle;

  /// Snackbar shown after a successful data import
  ///
  /// In en, this message translates to:
  /// **'Import successful!'**
  String get backupImportSuccess;

  /// Snackbar shown when importing backup data fails
  ///
  /// In en, this message translates to:
  /// **'Import failed: {error}'**
  String backupImportFailed(Object error);

  /// Snackbar shown when picking a cover image fails
  ///
  /// In en, this message translates to:
  /// **'Error picking image: {error}'**
  String metadataPickImageError(Object error);

  /// Title of the remove cover art confirmation dialog
  ///
  /// In en, this message translates to:
  /// **'Remove cover'**
  String get metadataRemoveCoverTitle;

  /// Body of the remove cover art confirmation dialog
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to remove the cover art?'**
  String get metadataRemoveCoverBody;

  /// Destructive confirm button for removing cover art
  ///
  /// In en, this message translates to:
  /// **'REMOVE'**
  String get metadataRemoveUpper;

  /// Snackbar shown when removing cover art fails
  ///
  /// In en, this message translates to:
  /// **'Error removing cover: {error}'**
  String metadataRemoveCoverError(Object error);

  /// Title of the fix thumbnail result dialog
  ///
  /// In en, this message translates to:
  /// **'Fix Thumbnail Result'**
  String get metadataFixResultTitle;

  /// Body text above the original and new thumbnail comparison
  ///
  /// In en, this message translates to:
  /// **'Review the changes below:'**
  String get metadataFixReviewBody;

  /// Label for the original thumbnail in the fix dialog
  ///
  /// In en, this message translates to:
  /// **'Original'**
  String get metadataFixOriginal;

  /// New label shared by the thumbnail fix dialog and the update dialog
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get metadataFixNew;

  /// Label for a selected alternative fixed thumbnail option
  ///
  /// In en, this message translates to:
  /// **'New (Option {n})'**
  String metadataFixNewOption(int n);

  /// Button label to reveal alternative fixed thumbnails
  ///
  /// In en, this message translates to:
  /// **'See Alternatives'**
  String get metadataFixSeeAlternatives;

  /// Button label to apply the selected change (thumbnail or personality)
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get metadataFixApply;

  /// Snackbar shown when fixing a thumbnail fails
  ///
  /// In en, this message translates to:
  /// **'Error fixing thumbnail: {error}'**
  String metadataFixError(Object error);

  /// Button label to fix a song's thumbnail
  ///
  /// In en, this message translates to:
  /// **'Fix thumbnail'**
  String get metadataFixThumbnail;

  /// Help text explaining the thumbnail fix tool
  ///
  /// In en, this message translates to:
  /// **'This tool automatically improves your album art by:\n\n1. Detecting and removing black bars/borders (common in YouTube thumbnails)\n2. Cropping the image to a perfect square (1:1 ratio)\n\nBest used for converting 16:9 thumbnails into proper album covers.'**
  String get metadataFixHelpBody;

  /// Button label to dismiss a help dialog
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get metadataGotIt;

  /// Title of the cover export file picker dialog
  ///
  /// In en, this message translates to:
  /// **'Export cover'**
  String get metadataExportCover;

  /// Export label shared by the metadata editor and the backup management actions
  ///
  /// In en, this message translates to:
  /// **'Export'**
  String get metadataExport;

  /// Snackbar shown after exporting cover art
  ///
  /// In en, this message translates to:
  /// **'Cover exported to {uri}'**
  String metadataExportSuccess(Object uri);

  /// Snackbar shown when exporting cover art fails
  ///
  /// In en, this message translates to:
  /// **'Error exporting cover: {error}'**
  String metadataExportError(Object error);

  /// Title and action label to replace a song's file
  ///
  /// In en, this message translates to:
  /// **'Replace song file'**
  String get metadataReplaceSong;

  /// Help text explaining song file replacement
  ///
  /// In en, this message translates to:
  /// **'Swaps this song\'\'s file for another copy of the same song (better rip, lossless, clean encode).\n\nPlay history, favourites, playlists and library date move to the new file. Its metadata is re-read from the file, and anything it lacks shows as unknown.\n\nThe new file must be outside your library folders and have a different filename.'**
  String get metadataReplaceHelpBody;

  /// Snackbar shown after replacing a song's file
  ///
  /// In en, this message translates to:
  /// **'Replaced with {filename}'**
  String metadataReplaced(Object filename);

  /// Snackbar shown when replacing a song's file fails
  ///
  /// In en, this message translates to:
  /// **'Could not replace the file: {error}'**
  String metadataReplaceError(Object error);

  /// Body text showing old and new filenames in the replace dialog
  ///
  /// In en, this message translates to:
  /// **'{oldName}\nreplaced by {newName}'**
  String metadataReplaceFilesBody(Object oldName, Object newName);

  /// Question asking what to do with the original file
  ///
  /// In en, this message translates to:
  /// **'What should happen to the original?'**
  String get metadataReplaceOriginalQuestion;

  /// Validation message when no replacement file is selected
  ///
  /// In en, this message translates to:
  /// **'No file was selected.'**
  String get metadataReplaceRejectNoFile;

  /// Validation message when the replacement file format is unsupported
  ///
  /// In en, this message translates to:
  /// **'That file is not an audio or video format this library can read.'**
  String get metadataReplaceRejectUnsupported;

  /// Validation message when the replacement has the same filename
  ///
  /// In en, this message translates to:
  /// **'The replacement needs a different filename. Changing only the extension is enough.'**
  String get metadataReplaceRejectSameFilename;

  /// Validation message when the replacement file is inside library folders
  ///
  /// In en, this message translates to:
  /// **'That file is inside one of your library folders. Pick a copy from somewhere outside your library.'**
  String get metadataReplaceRejectInsideLibrary;

  /// Validation message when a file with the new name already exists beside the original
  ///
  /// In en, this message translates to:
  /// **'A file named \"{filename}\" already sits next to the original.'**
  String metadataReplaceRejectDestinationExists(String filename);

  /// Validation message when the library already has a song with the new name
  ///
  /// In en, this message translates to:
  /// **'Your library already has a song named \"{filename}\".'**
  String metadataReplaceRejectLibraryHasName(String filename);

  /// Button label to keep and hide the original file
  ///
  /// In en, this message translates to:
  /// **'KEEP, HIDE IT'**
  String get metadataKeepHideUpper;

  /// Button label to delete the original file
  ///
  /// In en, this message translates to:
  /// **'DELETE IT'**
  String get metadataDeleteItUpper;

  /// Snackbar shown when saving metadata fails
  ///
  /// In en, this message translates to:
  /// **'Error saving metadata: {error}'**
  String metadataSaveError(Object error);

  /// Snackbar shown when no online cover art is found
  ///
  /// In en, this message translates to:
  /// **'No online cover art found'**
  String get metadataNoOnlineCover;

  /// Title of the online cover art picker dialog
  ///
  /// In en, this message translates to:
  /// **'Select Cover Art'**
  String get metadataSelectCoverTitle;

  /// Title line showing title and artist for an online cover result
  ///
  /// In en, this message translates to:
  /// **'{title} - {artist}'**
  String metadataResultTitleArtist(Object title, Object artist);

  /// Label showing the source of an online cover result
  ///
  /// In en, this message translates to:
  /// **'Source: {source}'**
  String metadataSourceLabel(Object source);

  /// Snackbar shown after applying an online cover
  ///
  /// In en, this message translates to:
  /// **'Cover updated from {source}'**
  String metadataCoverUpdatedFrom(Object source);

  /// Snackbar shown when no online metadata match is found
  ///
  /// In en, this message translates to:
  /// **'No matching metadata found online'**
  String get metadataNoOnlineMatch;

  /// Title of the online metadata match picker dialog
  ///
  /// In en, this message translates to:
  /// **'Select Online Match'**
  String get metadataSelectMatchTitle;

  /// Subtitle showing artist, album and source for an online match
  ///
  /// In en, this message translates to:
  /// **'{artist}, {album} ({source})'**
  String metadataResultDetail(Object artist, Object album, Object source);

  /// Snackbar shown after loading metadata from an online source
  ///
  /// In en, this message translates to:
  /// **'Metadata & cover loaded from {source}'**
  String metadataLoadedFrom(Object source);

  /// Snackbar shown when fetching online metadata fails
  ///
  /// In en, this message translates to:
  /// **'Error fetching metadata: {error}'**
  String metadataFetchError(Object error);

  /// Section header for cover art in the metadata editor
  ///
  /// In en, this message translates to:
  /// **'Cover'**
  String get metadataSectionCover;

  /// Button label to pick a local cover image
  ///
  /// In en, this message translates to:
  /// **'Change cover'**
  String get metadataChangeCover;

  /// Tooltip for the help button on thumbnail fix and replace actions
  ///
  /// In en, this message translates to:
  /// **'What does this do?'**
  String get metadataWhatDoesThisDo;

  /// Section header for file information in the metadata editor
  ///
  /// In en, this message translates to:
  /// **'File'**
  String get metadataSectionFile;

  /// Label for the filename field
  ///
  /// In en, this message translates to:
  /// **'Filename'**
  String get metadataFilenameLabel;

  /// Helper text under the filename field
  ///
  /// In en, this message translates to:
  /// **'Renaming the file will update it locally.'**
  String get metadataFilenameHelper;

  /// Section header for song metadata fields
  ///
  /// In en, this message translates to:
  /// **'Song Metadata'**
  String get metadataSectionSong;

  /// Button label to fetch metadata online
  ///
  /// In en, this message translates to:
  /// **'Fetch online'**
  String get metadataFetchOnline;

  /// Title label shared by metadata fields, the lyrics search sheet, the wide track table, and bulk rename
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get metadataTitleLabel;

  /// Label for the artist field
  ///
  /// In en, this message translates to:
  /// **'Artist'**
  String get metadataArtistLabel;

  /// Label for the album field
  ///
  /// In en, this message translates to:
  /// **'Album'**
  String get metadataAlbumLabel;

  /// Label for the album artist tag in the song metadata editor
  ///
  /// In en, this message translates to:
  /// **'Album artist'**
  String get metadataAlbumArtistLabel;

  /// Label for the embedded music genre tag in the song metadata editor
  ///
  /// In en, this message translates to:
  /// **'Genre'**
  String get metadataGenreLabel;

  /// Label for the song release date stored in the embedded date tag
  ///
  /// In en, this message translates to:
  /// **'Release date'**
  String get metadataReleaseDateLabel;

  /// Label for the track's position and optional track count in the song metadata editor
  ///
  /// In en, this message translates to:
  /// **'Track number'**
  String get metadataTrackNumberLabel;

  /// Label for the disc's position and optional disc count in the song metadata editor
  ///
  /// In en, this message translates to:
  /// **'Disc number'**
  String get metadataDiscNumberLabel;

  /// Input hint showing the supported release date formats in the song metadata editor
  ///
  /// In en, this message translates to:
  /// **'YYYY or YYYY-MM-DD'**
  String get metadataReleaseDateHint;

  /// Input hint for a track or disc number with an optional total following a slash
  ///
  /// In en, this message translates to:
  /// **'For example, 2 or 2/12'**
  String get metadataPositionHint;

  /// Validation message when saving an invalid song release date
  ///
  /// In en, this message translates to:
  /// **'Enter a release year or a valid date in YYYY-MM-DD format.'**
  String get metadataReleaseDateInvalid;

  /// Validation message when saving an invalid track or disc position
  ///
  /// In en, this message translates to:
  /// **'Enter track and disc numbers as a number or as a number and total, such as 2/12.'**
  String get metadataPositionInvalid;

  /// Message next to Retry when the song editor cannot read embedded additional metadata
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t read the file\'s additional tags.'**
  String get metadataExtraLoadError;

  /// Line showing the localized name and value of an additional tag on an online metadata result
  ///
  /// In en, this message translates to:
  /// **'{label}: {value}'**
  String metadataMatchTag(String label, String value);

  /// Section header for additional content such as lyrics
  ///
  /// In en, this message translates to:
  /// **'Additional Content'**
  String get metadataSectionExtra;

  /// Title and action to edit a song's lyrics
  ///
  /// In en, this message translates to:
  /// **'Edit lyrics'**
  String get metadataEditLyrics;

  /// Subtitle for the edit lyrics entry
  ///
  /// In en, this message translates to:
  /// **'View or change the lyrics'**
  String get metadataEditLyricsSubtitle;

  /// Button label to save metadata or lyrics
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get metadataSaveUpper;

  /// Snackbar shown when loading lyrics fails
  ///
  /// In en, this message translates to:
  /// **'Error loading lyrics: {error}'**
  String metadataLyricsLoadError(Object error);

  /// Snackbar shown when saving lyrics fails
  ///
  /// In en, this message translates to:
  /// **'Error saving lyrics: {error}'**
  String metadataLyricsSaveError(Object error);

  /// Snackbar shown after loading lyrics from an online search
  ///
  /// In en, this message translates to:
  /// **'Lyrics loaded. Press Save to apply.'**
  String get metadataLyricsLoaded;

  /// Tooltip for the online lyrics search button
  ///
  /// In en, this message translates to:
  /// **'Search online'**
  String get metadataSearchOnline;

  /// Hint text explaining embedded lyrics and timestamps
  ///
  /// In en, this message translates to:
  /// **'Lyrics are embedded in the audio file. You can use [mm:ss.xx] timestamps for synced lyrics.'**
  String get metadataLyricsHint;

  /// Placeholder for the lyrics text field
  ///
  /// In en, this message translates to:
  /// **'Enter lyrics here...'**
  String get metadataLyricsFieldHint;

  /// Profile label shared by the profile screen and the bottom navigation tab
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get profileTitle;

  /// Single-letter avatar shown when no username is set
  ///
  /// In en, this message translates to:
  /// **'U'**
  String get profileAvatarFallback;

  /// Default display name when no username is set
  ///
  /// In en, this message translates to:
  /// **'User'**
  String get profileDefaultName;

  /// App name shown in the app drawer.
  ///
  /// In en, this message translates to:
  /// **'wispie'**
  String get appName;

  /// Label showing the app version on the profile screen
  ///
  /// In en, this message translates to:
  /// **'wispie v{version}'**
  String profileAppVersion(String version);

  /// Stat label for the hidden songs count
  ///
  /// In en, this message translates to:
  /// **'Hidden'**
  String get profileHidden;

  /// Stat label for the suggest-less songs count
  ///
  /// In en, this message translates to:
  /// **'Suggest-less'**
  String get profileSuggestLess;

  /// Section header for shuffle settings
  ///
  /// In en, this message translates to:
  /// **'Shuffle'**
  String get profileShuffleSection;

  /// Title of the smart shuffle block on the profile screen
  ///
  /// In en, this message translates to:
  /// **'Smart shuffle'**
  String get profileSmart;

  /// Subtitle for the smart shuffle block
  ///
  /// In en, this message translates to:
  /// **'Learns your taste, trends and context'**
  String get profileSmartSubtitle;

  /// Title of the change display name dialog
  ///
  /// In en, this message translates to:
  /// **'Change Display Name'**
  String get profileChangeName;

  /// Hint text for the new name field
  ///
  /// In en, this message translates to:
  /// **'New name'**
  String get profileNewNameHint;

  /// Update label shared by the profile name dialog and the downgrade warning
  ///
  /// In en, this message translates to:
  /// **'Update'**
  String get profileUpdate;

  /// Snackbar shown after updating the display name
  ///
  /// In en, this message translates to:
  /// **'Name updated'**
  String get profileNameUpdated;

  /// Subtitle showing the current display name
  ///
  /// In en, this message translates to:
  /// **'Current: {name}'**
  String profileCurrentName(String name);

  /// Subtitle for the settings entry on the profile screen
  ///
  /// In en, this message translates to:
  /// **'Theme & storage'**
  String get profileThemeStorage;

  /// Label for the low discovery level
  ///
  /// In en, this message translates to:
  /// **'Familiar'**
  String get profileFamiliar;

  /// Label for the high discovery level
  ///
  /// In en, this message translates to:
  /// **'Discover'**
  String get profileDiscover;

  /// Title for the discovery level slider
  ///
  /// In en, this message translates to:
  /// **'Familiar to Discover'**
  String get profileFamiliarToDiscover;

  /// Description of the discovery slider in Playback settings search
  ///
  /// In en, this message translates to:
  /// **'Choose how much shuffle favors familiar tracks or helps you discover more of your library.'**
  String get playbackShuffleDiscoverySubtitle;

  /// Label for the Smart Shuffle switch that reduces the chance of repeating recently played tracks
  ///
  /// In en, this message translates to:
  /// **'Avoid recent repeats'**
  String get playbackShuffleRecentTitle;

  /// Explanation below the recent repeat switch in Playback settings
  ///
  /// In en, this message translates to:
  /// **'Deprioritize tracks that have played recently.'**
  String get playbackShuffleRecentSubtitle;

  /// Label for the Smart Shuffle switch that spaces out tracks from the same artist or album
  ///
  /// In en, this message translates to:
  /// **'Spread out artists and albums'**
  String get playbackShuffleSpacingTitle;

  /// Explanation below the artist and album spacing switch in Playback settings
  ///
  /// In en, this message translates to:
  /// **'Leave more room between tracks by the same artist or from the same album.'**
  String get playbackShuffleSpacingSubtitle;

  /// Title of the Manage Storage screen and its settings entry
  ///
  /// In en, this message translates to:
  /// **'Manage Storage'**
  String get storageManageTitle;

  /// Title of the repair library links card on the storage management screen
  ///
  /// In en, this message translates to:
  /// **'Repair Library Links'**
  String get storageRepairCardTitle;

  /// Body of the repair library links card on the storage management screen
  ///
  /// In en, this message translates to:
  /// **'Missing album art after a restore or a new phone? This re-links artwork and file paths.'**
  String get storageRepairCardBody;

  /// Confirm button label for the repair library links dialog
  ///
  /// In en, this message translates to:
  /// **'Repair'**
  String get storageRepair;

  /// Title of the repair library links confirmation dialog
  ///
  /// In en, this message translates to:
  /// **'Repair Library Links?'**
  String get storageRepairTitle;

  /// Body of the repair library links confirmation dialog
  ///
  /// In en, this message translates to:
  /// **'This re-links cached album art and file paths to where they actually are on this device.\n\nTracks whose files are no longer here will be removed from the library. Favourites, playlists and play counts are kept, and reattach automatically if those files come back.'**
  String get storageRepairBody;

  /// Snackbar shown when repairing library links fails
  ///
  /// In en, this message translates to:
  /// **'Error repairing library: {error}'**
  String storageRepairError(Object error);

  /// Database label shared by the storage usage list and the restore dialog section
  ///
  /// In en, this message translates to:
  /// **'Database'**
  String get storageDatabaseTitle;

  /// Subtitle for the Database row in the storage usage list
  ///
  /// In en, this message translates to:
  /// **'User data, statistics, and settings'**
  String get storageDatabaseSubtitle;

  /// Cover Cache label shared by the storage usage list, backup options, and backup settings
  ///
  /// In en, this message translates to:
  /// **'Cover Cache'**
  String get storageCoverCacheTitle;

  /// Subtitle for the Cover Cache row in the storage usage list
  ///
  /// In en, this message translates to:
  /// **'Cached song album art'**
  String get storageCoverCacheSubtitle;

  /// Title for the Backups row in the storage usage list and settings
  ///
  /// In en, this message translates to:
  /// **'Backups'**
  String get storageBackupsTitle;

  /// Subtitle for the Backups row in the storage usage list
  ///
  /// In en, this message translates to:
  /// **'Local backup files'**
  String get storageBackupsSubtitle;

  /// Library Cache label shared by the storage usage list, backup options, and backup settings
  ///
  /// In en, this message translates to:
  /// **'Library Cache'**
  String get storageLibraryCacheTitle;

  /// Search Index label shared by the storage usage list, backup options, and backup settings
  ///
  /// In en, this message translates to:
  /// **'Search Index'**
  String get storageSearchIndexTitle;

  /// Subtitle for the Search Index row in the storage usage list
  ///
  /// In en, this message translates to:
  /// **'Search index for fast queries'**
  String get storageSearchIndexSubtitle;

  /// Waveform Cache label shared by the storage usage list, backup options, and backup settings
  ///
  /// In en, this message translates to:
  /// **'Waveform Cache'**
  String get storageWaveformCacheTitle;

  /// Subtitle for the Waveform Cache row in the storage usage list
  ///
  /// In en, this message translates to:
  /// **'Cached song waveforms for visualizers'**
  String get storageWaveformCacheSubtitle;

  /// Title for the Beat Analysis row in the storage usage list
  ///
  /// In en, this message translates to:
  /// **'Beat Analysis'**
  String get storageBeatAnalysisTitle;

  /// Subtitle for the Beat Analysis row in the storage usage list
  ///
  /// In en, this message translates to:
  /// **'Cached beat maps for the reactive player'**
  String get storageBeatAnalysisSubtitle;

  /// Color Cache label shared by the storage usage list, backup options, and backup settings
  ///
  /// In en, this message translates to:
  /// **'Color Cache'**
  String get storageColorCacheTitle;

  /// Subtitle for the Color Cache row in the storage usage list
  ///
  /// In en, this message translates to:
  /// **'Cached theme colors from album art'**
  String get storageColorCacheSubtitle;

  /// Lyrics Cache label shared by the storage usage list, backup options, and backup settings
  ///
  /// In en, this message translates to:
  /// **'Lyrics Cache'**
  String get storageLyricsCacheTitle;

  /// Subtitle for the Lyrics Cache row in the storage usage list
  ///
  /// In en, this message translates to:
  /// **'Cached lyrics availability and text'**
  String get storageLyricsCacheSubtitle;

  /// Title for the downloaded YouTube audio row in the storage usage list
  ///
  /// In en, this message translates to:
  /// **'Online Audio Cache'**
  String get storageOnlineAudioTitle;

  /// Subtitle for the online audio cache row
  ///
  /// In en, this message translates to:
  /// **'Streamed tracks kept on disk for instant, offline replay'**
  String get storageOnlineAudioSubtitle;

  /// Title for the Blurred Cache row in the storage usage list
  ///
  /// In en, this message translates to:
  /// **'Blurred Cache'**
  String get storageBlurredCacheTitle;

  /// Subtitle for the Blurred Cache row in the storage usage list
  ///
  /// In en, this message translates to:
  /// **'Pre-generated blurred backgrounds'**
  String get storageBlurredCacheSubtitle;

  /// Title of the clear database confirmation dialog
  ///
  /// In en, this message translates to:
  /// **'Clear Database?'**
  String get storageClearDatabaseTitle;

  /// Body of the clear database confirmation dialog
  ///
  /// In en, this message translates to:
  /// **'This will permanently delete all your user data, including:\n\n• All playlists\n• Favorites and hidden songs\n• Playback statistics\n• App settings and preferences\n\nThe app will reset. This action cannot be undone.'**
  String get storageClearDatabaseBody;

  /// Confirm button label for clearing the database
  ///
  /// In en, this message translates to:
  /// **'Clear Database'**
  String get storageClearDatabaseAction;

  /// Snackbar shown when clearing the database fails
  ///
  /// In en, this message translates to:
  /// **'Error clearing database: {error}'**
  String storageClearDatabaseError(Object error);

  /// Title of the clear backups confirmation dialog
  ///
  /// In en, this message translates to:
  /// **'Clear Backups?'**
  String get storageClearBackupsTitle;

  /// Body of the clear backups confirmation dialog
  ///
  /// In en, this message translates to:
  /// **'This will delete all local backup files.\n\nMake sure you have exported any important backups before proceeding.'**
  String get storageClearBackupsBody;

  /// Confirm button label for clearing backups
  ///
  /// In en, this message translates to:
  /// **'Clear Backups'**
  String get storageClearBackupsAction;

  /// Snackbar shown when backups are cleared successfully
  ///
  /// In en, this message translates to:
  /// **'Backups cleared successfully'**
  String get storageClearBackupsSuccess;

  /// Title of the clear search index confirmation dialog
  ///
  /// In en, this message translates to:
  /// **'Clear Search Index?'**
  String get storageClearSearchTitle;

  /// Body of the clear search index confirmation dialog
  ///
  /// In en, this message translates to:
  /// **'This will delete the search index.\n\nThe search index will be rebuilt automatically when you rescan your library.'**
  String get storageClearSearchBody;

  /// Confirm button label for clearing the search index
  ///
  /// In en, this message translates to:
  /// **'Clear Index'**
  String get storageClearSearchAction;

  /// Snackbar shown when the search index is cleared successfully
  ///
  /// In en, this message translates to:
  /// **'Search index cleared successfully'**
  String get storageClearSearchSuccess;

  /// Title of the clear all app data confirmation dialog
  ///
  /// In en, this message translates to:
  /// **'Clear All App Data?'**
  String get storageClearAllTitle;

  /// Body of the clear all app data confirmation dialog
  ///
  /// In en, this message translates to:
  /// **'This action is dangerous and cannot be undone.\n\nIt will permanently delete:\n• All your preferences and settings\n• Playback statistics and history\n• Cached song covers\n• All local backups\n• Library cache\n• Search index\n• Waveform cache\n• Lyrics cache\n\nThe app will reset.'**
  String get storageClearAllBody;

  /// Confirm button label for clearing all app data
  ///
  /// In en, this message translates to:
  /// **'Clear Everything'**
  String get storageClearAllAction;

  /// Snackbar shown when clearing all app data fails
  ///
  /// In en, this message translates to:
  /// **'Error clearing data: {error}'**
  String storageClearAllError(Object error);

  /// Title row for the clear all user data tile
  ///
  /// In en, this message translates to:
  /// **'Clear All User Data'**
  String get storageClearAllTile;

  /// Subtitle row for the clear all user data tile
  ///
  /// In en, this message translates to:
  /// **'Permanently delete all data and reset app'**
  String get storageClearAllTileSubtitle;

  /// Title of the final confirmation dialog for destructive clears
  ///
  /// In en, this message translates to:
  /// **'Final Confirmation'**
  String get storageFinalConfirmTitle;

  /// Prompt instructing the user to type the confirmation keyword
  ///
  /// In en, this message translates to:
  /// **'To confirm, type \"{word}\" below:'**
  String storageConfirmTypePrompt(Object word);

  /// Keyword the user must type to confirm a destructive clear (DELETE)
  ///
  /// In en, this message translates to:
  /// **'DELETE'**
  String get storageDeleteKeyword;

  /// Confirm button label in the final confirmation dialog
  ///
  /// In en, this message translates to:
  /// **'CONFIRM'**
  String get storageConfirmUpper;

  /// Error message when the typed confirmation text does not match
  ///
  /// In en, this message translates to:
  /// **'Please type the confirmation text exactly.'**
  String get storageTypeExactly;

  /// Formatted byte size string (bytes)
  ///
  /// In en, this message translates to:
  /// **'{value} B'**
  String storageSizeBytes(Object value);

  /// Formatted kilobyte size string
  ///
  /// In en, this message translates to:
  /// **'{value} KB'**
  String storageSizeKb(Object value);

  /// Formatted megabyte size string
  ///
  /// In en, this message translates to:
  /// **'{value} MB'**
  String storageSizeMb(Object value);

  /// Formatted gigabyte size string
  ///
  /// In en, this message translates to:
  /// **'{value} GB'**
  String storageSizeGb(Object value);

  /// Subtitle for the Indexer settings entry
  ///
  /// In en, this message translates to:
  /// **'Rebuild indexes and caches'**
  String get settingsSearchIndexerSubtitle;

  /// Title for the Music Folders settings entry and screen
  ///
  /// In en, this message translates to:
  /// **'Music Folders'**
  String get settingsSearchMusicFoldersTitle;

  /// Subtitle for the Music Folders settings entry
  ///
  /// In en, this message translates to:
  /// **'Manage music library folders'**
  String get settingsSearchMusicFoldersSubtitle;

  /// Title for the Re-scan Library settings entry
  ///
  /// In en, this message translates to:
  /// **'Re-scan Library Now'**
  String get settingsSearchRescanTitle;

  /// Subtitle for the Re-scan Library settings entry
  ///
  /// In en, this message translates to:
  /// **'Manually refresh all songs from disk'**
  String get settingsSearchRescanSubtitle;

  /// Title for the Include Videos settings switch
  ///
  /// In en, this message translates to:
  /// **'Include Videos'**
  String get settingsSearchIncludeVideosTitle;

  /// Subtitle for the Include Videos settings switch
  ///
  /// In en, this message translates to:
  /// **'Show video files in your song library'**
  String get settingsSearchIncludeVideosSubtitle;

  /// Title for the Minimum File Size settings slider
  ///
  /// In en, this message translates to:
  /// **'Minimum File Size'**
  String get settingsSearchMinFileSizeTitle;

  /// Subtitle for the Minimum File Size settings slider
  ///
  /// In en, this message translates to:
  /// **'Ignore files smaller than this'**
  String get settingsSearchMinFileSizeSubtitle;

  /// Title for the Minimum Duration settings slider
  ///
  /// In en, this message translates to:
  /// **'Minimum Duration'**
  String get settingsSearchMinDurationTitle;

  /// Subtitle for the Minimum Duration settings slider
  ///
  /// In en, this message translates to:
  /// **'Ignore tracks shorter than this'**
  String get settingsSearchMinDurationSubtitle;

  /// Search-result title for the Manage music folders entry
  ///
  /// In en, this message translates to:
  /// **'Manage music folders'**
  String get settingsSearchManageFoldersTitle;

  /// Search-result subtitle for the Manage music folders entry
  ///
  /// In en, this message translates to:
  /// **'Add, remove and rescan individual folders'**
  String get settingsSearchManageFoldersSubtitle;

  /// Title of the Pull to Refresh switch row in Library settings
  ///
  /// In en, this message translates to:
  /// **'Pull to Refresh'**
  String get settingsSearchPullToRefreshTitle;

  /// Subtitle of the Pull to Refresh switch row in Library settings
  ///
  /// In en, this message translates to:
  /// **'Swipe down to refresh the library'**
  String get settingsSearchPullToRefreshSubtitle;

  /// Title of the Auto-Pause on Mute switch row in Playback settings
  ///
  /// In en, this message translates to:
  /// **'Auto-Pause on Mute'**
  String get settingsSearchAutoPauseMuteTitle;

  /// Subtitle of the Auto-Pause on Mute switch row in Playback settings
  ///
  /// In en, this message translates to:
  /// **'Pause playback when volume reaches 0'**
  String get settingsSearchAutoPauseMuteSubtitle;

  /// Title of the Auto-Resume on Unmute switch row in Playback settings
  ///
  /// In en, this message translates to:
  /// **'Auto-Resume on Unmute'**
  String get settingsSearchAutoResumeUnmuteTitle;

  /// Subtitle of the Auto-Resume on Unmute switch row in Playback settings
  ///
  /// In en, this message translates to:
  /// **'Resume playback when volume is restored'**
  String get settingsSearchAutoResumeUnmuteSubtitle;

  /// Title of the Gap / Delay slider row in Playback settings
  ///
  /// In en, this message translates to:
  /// **'Gap / Delay'**
  String get settingsSearchGapTitle;

  /// Search-result subtitle for the Gap / Delay setting
  ///
  /// In en, this message translates to:
  /// **'Silence between tracks'**
  String get settingsSearchGapSubtitle;

  /// Title of the Fade Out slider row in Playback settings
  ///
  /// In en, this message translates to:
  /// **'Fade Out'**
  String get settingsSearchFadeOutTitle;

  /// Search-result subtitle for the Fade Out setting
  ///
  /// In en, this message translates to:
  /// **'Fade the outgoing track'**
  String get settingsSearchFadeOutSubtitle;

  /// Title of the Fade In slider row in Playback settings
  ///
  /// In en, this message translates to:
  /// **'Fade In'**
  String get settingsSearchFadeInTitle;

  /// Search-result subtitle for the Fade In setting
  ///
  /// In en, this message translates to:
  /// **'Fade the incoming track'**
  String get settingsSearchFadeInSubtitle;

  /// Title of the Fade on Play row in Playback settings
  ///
  /// In en, this message translates to:
  /// **'Fade on Play'**
  String get settingsSearchFadePlayTitle;

  /// Search-result subtitle for the Fade on Play setting
  ///
  /// In en, this message translates to:
  /// **'Ease the volume up when playback starts'**
  String get settingsSearchFadePlaySubtitle;

  /// Title of the Fade on Pause row in Playback settings
  ///
  /// In en, this message translates to:
  /// **'Fade on Pause'**
  String get settingsSearchFadePauseTitle;

  /// Search-result subtitle for the Fade on Pause setting
  ///
  /// In en, this message translates to:
  /// **'Ease the volume down when playback stops'**
  String get settingsSearchFadePauseSubtitle;

  /// Search-result subtitle for the Target Language setting
  ///
  /// In en, this message translates to:
  /// **'Language to translate lyrics into'**
  String get settingsSearchTargetLangSubtitle;

  /// Search-result subtitle for the Translation Display setting
  ///
  /// In en, this message translates to:
  /// **'Show subtext below lyrics or replace base lyrics'**
  String get settingsSearchTranslationModeSubtitle;

  /// Search-result subtitle for the Visualizer setting
  ///
  /// In en, this message translates to:
  /// **'Off, classic bars, or bars synced to the song'**
  String get settingsSearchVisualizerSubtitle;

  /// Search-result subtitle for the app Language setting
  ///
  /// In en, this message translates to:
  /// **'Choose the app language'**
  String get settingsSearchLanguageSubtitle;

  /// Search-result subtitle for the progress bar style setting
  ///
  /// In en, this message translates to:
  /// **'Standard, waveform, or sound-reactive progress bar'**
  String get settingsSearchProgressBarSubtitle;

  /// Title of the Show Song Duration switch row in Home settings
  ///
  /// In en, this message translates to:
  /// **'Show Song Duration'**
  String get settingsSearchSongDurationTitle;

  /// Subtitle of the Show Song Duration switch row in Home settings
  ///
  /// In en, this message translates to:
  /// **'Display duration in song lists'**
  String get settingsSearchSongDurationSubtitle;

  /// Title of the setting that picks what swiping a song row to the right does
  ///
  /// In en, this message translates to:
  /// **'Swipe Right'**
  String get settingsSwipeRightTitle;

  /// Subtitle of the Swipe Right setting
  ///
  /// In en, this message translates to:
  /// **'Pull a song to the right'**
  String get settingsSwipeRightSubtitle;

  /// Title of the setting that picks what swiping a song row to the left does
  ///
  /// In en, this message translates to:
  /// **'Swipe Left'**
  String get settingsSwipeLeftTitle;

  /// Subtitle of the Swipe Left setting
  ///
  /// In en, this message translates to:
  /// **'Pull a song to the left'**
  String get settingsSwipeLeftSubtitle;

  /// Title of the Auto-Hide Bars switch row in Home settings
  ///
  /// In en, this message translates to:
  /// **'Auto-Hide Bars'**
  String get settingsSearchAutoHideBarsTitle;

  /// Search-result subtitle for the Auto-Hide Bars setting
  ///
  /// In en, this message translates to:
  /// **'Header and bottom dock hide on downward scroll'**
  String get settingsSearchAutoHideBarsSubtitle;

  /// Search-result subtitle for the App Icon setting
  ///
  /// In en, this message translates to:
  /// **'Choose which icon wispie uses'**
  String get settingsSearchAppIconSubtitle;

  /// Search-result subtitle for the Beat Cover setting
  ///
  /// In en, this message translates to:
  /// **'Album art pulses with the beat (classic player only)'**
  String get settingsSearchBeatCoverSubtitle;

  /// Search-result subtitle for the Spin Artwork setting
  ///
  /// In en, this message translates to:
  /// **'Artwork turns in the minimized bottom bar while a song plays'**
  String get settingsSearchSpinArtworkSubtitle;

  /// Search-result subtitle for the Cover Intensity setting
  ///
  /// In en, this message translates to:
  /// **'How strongly the album art reacts to the beat'**
  String get settingsSearchCoverIntensitySubtitle;

  /// Search-result subtitle for the Particle Density setting
  ///
  /// In en, this message translates to:
  /// **'How many particles and how lively they are'**
  String get settingsSearchParticleDensitySubtitle;

  /// Search-result subtitle for the Beat Offset setting
  ///
  /// In en, this message translates to:
  /// **'Compensate for Bluetooth output latency'**
  String get settingsSearchBeatOffsetSubtitle;

  /// Subtitle of the Quick Picks home section toggle row
  ///
  /// In en, this message translates to:
  /// **'Show quick pick recommendations'**
  String get settingsSearchQuickPicksSubtitle;

  /// Subtitle of the Recent Queues home section toggle row
  ///
  /// In en, this message translates to:
  /// **'Show recently played queues'**
  String get settingsSearchRecentQueuesSubtitle;

  /// Subtitle of the For You home section toggle row
  ///
  /// In en, this message translates to:
  /// **'Show recommended playlists'**
  String get settingsSearchForYouSubtitle;

  /// Subtitle of the Quick Actions customization row in Home settings
  ///
  /// In en, this message translates to:
  /// **'Customize long-press actions'**
  String get settingsSearchQuickActionsSubtitle;

  /// Search-result title for the Reorder quick actions entry
  ///
  /// In en, this message translates to:
  /// **'Reorder quick actions'**
  String get settingsSearchReorderQuickActionsTitle;

  /// Search-result subtitle for the Reorder quick actions entry
  ///
  /// In en, this message translates to:
  /// **'Choose and order the long-press actions on a song'**
  String get settingsSearchReorderQuickActionsSubtitle;

  /// Title of the Bulk Rename Files row in Library settings
  ///
  /// In en, this message translates to:
  /// **'Bulk Rename Files'**
  String get settingsSearchBulkRenameTitle;

  /// Subtitle of the Bulk Rename Files row in Library settings
  ///
  /// In en, this message translates to:
  /// **'Rename the whole library from a format'**
  String get settingsSearchBulkRenameSubtitle;

  /// Subtitle of the Manage Storage row in Storage settings
  ///
  /// In en, this message translates to:
  /// **'Disk usage and data management'**
  String get settingsSearchManageStorageSubtitle;

  /// Search-result subtitle for the Manage Backups entry
  ///
  /// In en, this message translates to:
  /// **'Browse, restore and delete saved backups'**
  String get settingsSearchBackupsSubtitle;

  /// Search-result subtitle for the Storage Usage entry
  ///
  /// In en, this message translates to:
  /// **'Disk usage by covers, waveforms, lyrics and caches'**
  String get settingsSearchStorageUsageSubtitle;

  /// Breadcrumb path shown under settings search results for the Storage section
  ///
  /// In en, this message translates to:
  /// **'Settings › Storage'**
  String get settingsCrumbStorage;

  /// Breadcrumb path shown under settings search results for the Library section
  ///
  /// In en, this message translates to:
  /// **'Settings › Library'**
  String get settingsCrumbLibrary;

  /// Breadcrumb path shown under settings search results for Library filters
  ///
  /// In en, this message translates to:
  /// **'Settings › Library › Filters'**
  String get settingsCrumbLibraryFilters;

  /// Breadcrumb path shown under settings search results for Music Folders
  ///
  /// In en, this message translates to:
  /// **'Settings › Library › Music Folders'**
  String get settingsCrumbLibraryFolders;

  /// Breadcrumb path shown under settings search results for Library maintenance
  ///
  /// In en, this message translates to:
  /// **'Settings › Library › Maintenance'**
  String get settingsCrumbLibraryMaintenance;

  /// Breadcrumb for Smart Shuffle controls in settings search results
  ///
  /// In en, this message translates to:
  /// **'Settings › Playback › Smart shuffle'**
  String get settingsCrumbPlaybackShuffle;

  /// Breadcrumb path shown under settings search results for Playback audio
  ///
  /// In en, this message translates to:
  /// **'Settings › Playback › Audio'**
  String get settingsCrumbPlaybackAudio;

  /// Breadcrumb path shown under settings search results for Playback transitions
  ///
  /// In en, this message translates to:
  /// **'Settings › Playback › Transitions'**
  String get settingsCrumbPlaybackTransitions;

  /// Breadcrumb path shown under settings search results for Playback play and pause
  ///
  /// In en, this message translates to:
  /// **'Settings › Playback › Play / Pause'**
  String get settingsCrumbPlaybackPlayPause;

  /// Breadcrumb path shown under settings search results for Lyrics display and timing
  ///
  /// In en, this message translates to:
  /// **'Settings › Lyrics › Display & Timing'**
  String get settingsCrumbLyricsTiming;

  /// Breadcrumb path shown under settings search results for Lyrics translation
  ///
  /// In en, this message translates to:
  /// **'Settings › Lyrics › Translation'**
  String get settingsCrumbLyricsTranslation;

  /// Breadcrumb path shown under settings search results for Appearance language
  ///
  /// In en, this message translates to:
  /// **'Settings › Appearance › Language'**
  String get settingsCrumbAppearanceLanguage;

  /// Breadcrumb path shown under settings search results for Appearance now playing
  ///
  /// In en, this message translates to:
  /// **'Settings › Appearance › Now Playing'**
  String get settingsCrumbAppearanceNowPlaying;

  /// Breadcrumb path shown under settings search results for Appearance app icon
  ///
  /// In en, this message translates to:
  /// **'Settings › Appearance › App icon'**
  String get settingsCrumbAppearanceAppIcon;

  /// Breadcrumb path shown under settings search results for Appearance player motion
  ///
  /// In en, this message translates to:
  /// **'Settings › Appearance › Player motion'**
  String get settingsCrumbAppearanceMotion;

  /// Breadcrumb path shown under settings search results for Appearance lists and navigation
  ///
  /// In en, this message translates to:
  /// **'Settings › Appearance › Lists & Navigation'**
  String get settingsCrumbAppearanceLists;

  /// Breadcrumb path shown under settings search results for Home lists and navigation
  ///
  /// In en, this message translates to:
  /// **'Settings › Home & Navigation › Lists & Navigation'**
  String get settingsCrumbHomeLists;

  /// Breadcrumb path shown under settings search results for the Home screen
  ///
  /// In en, this message translates to:
  /// **'Settings › Home & Navigation › Home screen'**
  String get settingsCrumbHomeScreen;

  /// Breadcrumb path shown under settings search results for Backup and Restore
  ///
  /// In en, this message translates to:
  /// **'Settings › Backup & Restore'**
  String get settingsCrumbBackup;

  /// Breadcrumb path shown under settings search results for Automatic Backups
  ///
  /// In en, this message translates to:
  /// **'Settings › Backup & Restore › Automatic Backups'**
  String get settingsCrumbAutoBackups;

  /// Breadcrumb path shown under settings search results for Manage Backups
  ///
  /// In en, this message translates to:
  /// **'Settings › Data Management › Manage Backups'**
  String get settingsCrumbManageBackups;

  /// Breadcrumb path shown under settings search results for Manage Storage
  ///
  /// In en, this message translates to:
  /// **'Settings › Data Management › Manage Storage'**
  String get settingsCrumbManageStorage;

  /// Comma-separated extra search keywords for the Library settings page
  ///
  /// In en, this message translates to:
  /// **'scan,folders,filters,songs'**
  String get settingsKwLibrary;

  /// Comma-separated extra search keywords for the Playback settings page
  ///
  /// In en, this message translates to:
  /// **'audio,sound,transitions'**
  String get settingsKwPlayback;

  /// Comma-separated extra search keywords for the Lyrics settings page
  ///
  /// In en, this message translates to:
  /// **'lyrics,translate,karaoke,subtitles'**
  String get settingsKwLyrics;

  /// Comma-separated extra search keywords for the Home and Navigation settings page
  ///
  /// In en, this message translates to:
  /// **'home,quick picks,gestures,bars,layout'**
  String get settingsKwHome;

  /// Comma-separated extra search keywords for the Storage settings page
  ///
  /// In en, this message translates to:
  /// **'disk,space,cache,indexer,cleanup'**
  String get settingsKwStorage;

  /// Comma-separated extra search keywords for the Appearance settings page
  ///
  /// In en, this message translates to:
  /// **'theme,colour,color,display,look'**
  String get settingsKwAppearance;

  /// Comma-separated extra search keywords for the Sync settings page
  ///
  /// In en, this message translates to:
  /// **'cloud,account,devices,encrypted'**
  String get settingsKwSync;

  /// Comma-separated extra search keywords for the Backup and Restore settings page
  ///
  /// In en, this message translates to:
  /// **'backup,restore,export,import,data'**
  String get settingsKwBackup;

  /// Comma-separated extra search keywords for the Indexer page
  ///
  /// In en, this message translates to:
  /// **'index,rebuild,cache,reindex'**
  String get settingsKwIndexer;

  /// Comma-separated extra search keywords for the About settings page
  ///
  /// In en, this message translates to:
  /// **'version,update,changelog,release'**
  String get settingsKwAbout;

  /// Comma-separated extra search keywords for the Music Folders row
  ///
  /// In en, this message translates to:
  /// **'directory,path,add folder,sources'**
  String get settingsKwFolders;

  /// Comma-separated extra search keywords for the Rescan row
  ///
  /// In en, this message translates to:
  /// **'refresh,reload,sync'**
  String get settingsKwRescan;

  /// Comma-separated extra search keywords for the Include Videos row
  ///
  /// In en, this message translates to:
  /// **'video,mp4,clips'**
  String get settingsKwVideos;

  /// Comma-separated extra search keywords for the Minimum File Size row
  ///
  /// In en, this message translates to:
  /// **'size,skip,small,filter'**
  String get settingsKwMinFileSize;

  /// Comma-separated extra search keywords for the Minimum Duration row
  ///
  /// In en, this message translates to:
  /// **'length,short,skip,filter,interlude'**
  String get settingsKwMinDuration;

  /// Comma-separated extra search keywords for the Manage music folders entry
  ///
  /// In en, this message translates to:
  /// **'folder,directory,storage,sd card'**
  String get settingsKwManageFolders;

  /// Comma-separated extra search keywords for the Pull to Refresh row
  ///
  /// In en, this message translates to:
  /// **'swipe,gesture,reload'**
  String get settingsKwPullToRefresh;

  /// Comma-separated extra search keywords for the Auto-Pause on Mute row
  ///
  /// In en, this message translates to:
  /// **'volume,silent,mute'**
  String get settingsKwMute;

  /// Comma-separated extra search keywords for the Auto-Resume on Unmute row
  ///
  /// In en, this message translates to:
  /// **'volume,unmute,continue'**
  String get settingsKwUnmute;

  /// Comma-separated extra search keywords for the Gap / Delay row
  ///
  /// In en, this message translates to:
  /// **'pause,silence,between,transition'**
  String get settingsKwGap;

  /// Comma-separated search keywords for the Fade In and Fade Out settings entries
  ///
  /// In en, this message translates to:
  /// **'crossfade,gapless,transition,blend'**
  String get settingsKwCrossfade;

  /// Comma-separated search keywords for the Fade on Play setting
  ///
  /// In en, this message translates to:
  /// **'ramp,volume,start'**
  String get settingsKwFadePlay;

  /// Comma-separated search keywords for the Fade on Pause setting
  ///
  /// In en, this message translates to:
  /// **'ramp,volume,stop'**
  String get settingsKwFadePause;

  /// Comma-separated search keywords for the Simulate Word Sync setting
  ///
  /// In en, this message translates to:
  /// **'lyrics,richsync,karaoke,word,sync'**
  String get settingsKwRichSync;

  /// Comma-separated search keywords for the Lyrics and Queue Sidebar setting
  ///
  /// In en, this message translates to:
  /// **'sidebar,panel,desktop,queue,lyrics'**
  String get settingsKwSidebar;

  /// Comma-separated search keywords for the Swipe changes pane setting
  ///
  /// In en, this message translates to:
  /// **'swipe,gesture,panes,lyrics,queue,skip,track'**
  String get settingsKwPlayerSwipe;

  /// Comma-separated search keywords for the Keep Screen Awake on Lyrics setting
  ///
  /// In en, this message translates to:
  /// **'sleep,wakelock,display,lyrics'**
  String get settingsKwKeepAwake;

  /// Comma-separated search keywords for the Auto-Translate Lyrics setting
  ///
  /// In en, this message translates to:
  /// **'translate,translation,language,lyrics,auto'**
  String get settingsKwAutoTranslate;

  /// Comma-separated search keywords for the Target Language setting
  ///
  /// In en, this message translates to:
  /// **'translate,language,spanish,english,japanese'**
  String get settingsKwTargetLang;

  /// Comma-separated search keywords for the Translation Display setting
  ///
  /// In en, this message translates to:
  /// **'translate,mode,subtext,replace,display'**
  String get settingsKwTranslationMode;

  /// Comma-separated search keywords for the Audio Visualizer setting
  ///
  /// In en, this message translates to:
  /// **'wave,animation,spectrum,bars,sync,bass'**
  String get settingsKwVisualizer;

  /// Comma-separated search keywords for the Language setting
  ///
  /// In en, this message translates to:
  /// **'language,locale,translation,english'**
  String get settingsKwLanguage;

  /// Comma-separated search keywords for the Progress Bar Style setting
  ///
  /// In en, this message translates to:
  /// **'seek,progress,wave,reactive,spectrum'**
  String get settingsKwProgressBar;

  /// Comma-separated search keywords for the Waveform Scrubbing Haptics setting
  ///
  /// In en, this message translates to:
  /// **'vibrate,haptic,feedback,waveform,scrub,seek'**
  String get settingsKwHaptics;

  /// Comma-separated search keywords for the Show Song Duration setting
  ///
  /// In en, this message translates to:
  /// **'length,time,lists'**
  String get settingsKwSongDuration;

  /// Comma-separated search keywords for the Auto-Hide Bars setting
  ///
  /// In en, this message translates to:
  /// **'navigation,dock,header,scroll,hide'**
  String get settingsKwAutoHide;

  /// Comma-separated search keywords for the Player Cover Sizing setting
  ///
  /// In en, this message translates to:
  /// **'artwork,album art,aspect,crop'**
  String get settingsKwCoverSizing;

  /// Comma-separated search keywords for the Immersive Design setting
  ///
  /// In en, this message translates to:
  /// **'immersive,full bleed,player,detail,gradient,cover,design'**
  String get settingsKwImmersive;

  /// Comma-separated search keywords for the App Icon setting
  ///
  /// In en, this message translates to:
  /// **'icon,logo,launcher,dock,classic,new'**
  String get settingsKwAppIcon;

  /// Comma-separated search keywords for the Beat-Reactive Cover setting
  ///
  /// In en, this message translates to:
  /// **'pulse,beat,artwork,motion'**
  String get settingsKwBeatCover;

  /// Comma-separated search keywords for the Spin Artwork While Playing setting
  ///
  /// In en, this message translates to:
  /// **'rotate,turn,spin,artwork,dock,mini'**
  String get settingsKwSpinArtwork;

  /// Comma-separated search keywords for the Beat-Reactive Particles setting
  ///
  /// In en, this message translates to:
  /// **'particles,motes,beat,motion'**
  String get settingsKwBeatParticles;

  /// Comma-separated search keywords for the Cover Intensity setting
  ///
  /// In en, this message translates to:
  /// **'cover,album,pulse,subtle,balanced,bold'**
  String get settingsKwCoverIntensity;

  /// Comma-separated search keywords for the Particle Density setting
  ///
  /// In en, this message translates to:
  /// **'particles,motes,density,subtle,balanced,bold'**
  String get settingsKwParticleDensity;

  /// Comma-separated search keywords for the Beat Sync Offset setting
  ///
  /// In en, this message translates to:
  /// **'bluetooth,latency,delay,sync,early'**
  String get settingsKwBeatOffset;

  /// Comma-separated search keywords for the Calibrate Beat Sync setting
  ///
  /// In en, this message translates to:
  /// **'calibrate,sync,latency,offset,test,click'**
  String get settingsKwCalibrate;

  /// Comma-separated search keywords for the Quick Picks setting
  ///
  /// In en, this message translates to:
  /// **'home,recommendations,suggestions'**
  String get settingsKwQuickPicks;

  /// Comma-separated search keywords for the Recent Queues setting
  ///
  /// In en, this message translates to:
  /// **'home,history,queue'**
  String get settingsKwRecentQueues;

  /// Comma-separated search keywords for the For You setting
  ///
  /// In en, this message translates to:
  /// **'home,mixes,recommendations'**
  String get settingsKwForYou;

  /// Comma-separated search keywords for the Quick Actions setting
  ///
  /// In en, this message translates to:
  /// **'long press,menu,shortcuts'**
  String get settingsKwQuickActions;

  /// Comma-separated search keywords for the Swipe Right and Swipe Left settings
  ///
  /// In en, this message translates to:
  /// **'swipe,gesture,play next,queue,favorite,playlist,menu,song'**
  String get settingsKwSwipe;

  /// Comma-separated search keywords for the Reorder Quick Actions setting
  ///
  /// In en, this message translates to:
  /// **'long press,order,menu,shortcuts'**
  String get settingsKwReorderQuickActions;

  /// Comma-separated search keywords for the Export App Data setting
  ///
  /// In en, this message translates to:
  /// **'backup,save,export'**
  String get settingsKwExport;

  /// Comma-separated search keywords for the Import App Data setting
  ///
  /// In en, this message translates to:
  /// **'restore,load,import'**
  String get settingsKwImport;

  /// Comma-separated search keywords for the Manage Backups setting
  ///
  /// In en, this message translates to:
  /// **'backup,restore,delete'**
  String get settingsKwManageBackups;

  /// Comma-separated search keywords for the Bulk Rename Files setting
  ///
  /// In en, this message translates to:
  /// **'rename,filenames,batch,bulk,format,naming'**
  String get settingsKwBulkRename;

  /// Comma-separated search keywords for the Batch Replace Songs setting
  ///
  /// In en, this message translates to:
  /// **'replace,swap,upgrade,flac,lossless,batch,compare,folder,duplicate'**
  String get settingsKwBatchReplace;

  /// Comma-separated search keywords for the Manage Storage setting
  ///
  /// In en, this message translates to:
  /// **'disk,space,cache,cleanup'**
  String get settingsKwManageStorage;

  /// Comma-separated search keywords for the Backups setting
  ///
  /// In en, this message translates to:
  /// **'backup,restore,archive'**
  String get settingsKwBackups;

  /// Comma-separated search keywords for the Storage settings page
  ///
  /// In en, this message translates to:
  /// **'disk,space,clear cache,usage'**
  String get settingsKwStorageUsage;

  /// Comma-separated search keywords for the Auto Backup setting
  ///
  /// In en, this message translates to:
  /// **'schedule,frequency,automatic'**
  String get settingsKwAutoBackup;

  /// Comma-separated search keywords for the Auto Backup Content setting
  ///
  /// In en, this message translates to:
  /// **'contents,categories,automatic'**
  String get settingsKwAutoBackupContent;

  /// Comma-separated search keywords for the Auto-Delete Old Backups setting
  ///
  /// In en, this message translates to:
  /// **'prune,cleanup,retention,old'**
  String get settingsKwAutoDelete;

  /// Folder access error shared by setup, folder management, and home
  ///
  /// In en, this message translates to:
  /// **'Unable to access selected folder'**
  String get setupUnableToAccessFolder;

  /// Snackbar shown when storage permission is required to scan the library
  ///
  /// In en, this message translates to:
  /// **'Storage permission is required to scan your music library.'**
  String get setupStoragePermissionRequired;

  /// Snackbar prompting the user to enter a display name
  ///
  /// In en, this message translates to:
  /// **'Please enter a display name'**
  String get setupEnterDisplayName;

  /// Snackbar shown when setup fails, including the error message
  ///
  /// In en, this message translates to:
  /// **'Setup error: {error}'**
  String setupSetupError(String error);

  /// Tagline shown on the intro screen of first-run setup
  ///
  /// In en, this message translates to:
  /// **'Your music stays on your device.'**
  String get setupIntroTagline;

  /// Label for the Get Started button on the setup intro screen
  ///
  /// In en, this message translates to:
  /// **'Get started'**
  String get setupGetStarted;

  /// Tooltip for the previous step button in setup
  ///
  /// In en, this message translates to:
  /// **'Previous step'**
  String get setupPreviousStep;

  /// Label shown while setup is finishing
  ///
  /// In en, this message translates to:
  /// **'Setting things up'**
  String get setupSettingThingsUp;

  /// Label for the button that starts listening after setup completes
  ///
  /// In en, this message translates to:
  /// **'Start listening'**
  String get setupStartListening;

  /// Continue label shared by setup and the sync recovery-key flow
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get setupContinue;

  /// Title of the name step in first-run setup
  ///
  /// In en, this message translates to:
  /// **'What should we call you?'**
  String get setupNameTitle;

  /// Subtitle of the name step in first-run setup
  ///
  /// In en, this message translates to:
  /// **'wispie uses your name to greet you and to sign your listening history. Nothing leaves this device either way.'**
  String get setupNameSubtitle;

  /// Hint text in the name input field during setup
  ///
  /// In en, this message translates to:
  /// **'Your name'**
  String get setupNameHint;

  /// Greeting shown after the user enters a name during setup
  ///
  /// In en, this message translates to:
  /// **'Nice to meet you, {name}.'**
  String setupGreeting(String name);

  /// Title of the appearance step in first-run setup
  ///
  /// In en, this message translates to:
  /// **'Make it look the way you like.'**
  String get setupAppearanceTitle;

  /// Subtitle of the appearance step in first-run setup
  ///
  /// In en, this message translates to:
  /// **'Everything on this page also lives in Settings, so you can change it whenever you want.'**
  String get setupAppearanceSubtitle;

  /// Subtitle for the immersive design toggle in setup appearance step
  ///
  /// In en, this message translates to:
  /// **'Colour from the cover on the player, album and artist pages.'**
  String get setupImmersiveSubtitle;

  /// Subtitle for the audio visualizer toggle in setup appearance step
  ///
  /// In en, this message translates to:
  /// **'Bars over the artwork while you listen. Synced follows the song rather than a random pattern.'**
  String get setupVisualizerSubtitle;

  /// Subtitle for the beat-reactive cover toggle in setup appearance step
  ///
  /// In en, this message translates to:
  /// **'The album art breathes on every beat.'**
  String get setupBeatCoverSubtitle;

  /// Subtitle for the beat-reactive particles toggle in setup appearance step
  ///
  /// In en, this message translates to:
  /// **'Motes drift across the player, and each beat carries them further instead of just blinking them.'**
  String get setupParticlesSubtitle;

  /// Title for the progress bar style option in setup appearance step
  ///
  /// In en, this message translates to:
  /// **'Progress bar'**
  String get setupProgressBarTitle;

  /// Subtitle for the progress bar style option in setup appearance step
  ///
  /// In en, this message translates to:
  /// **'Draw the song itself as a waveform instead of a plain line. Sound reactive makes it move as it plays.'**
  String get setupProgressBarSubtitle;

  /// Title of the music folders step in first-run setup
  ///
  /// In en, this message translates to:
  /// **'Where is your music?'**
  String get setupFoldersTitle;

  /// Subtitle of the music folders step in first-run setup
  ///
  /// In en, this message translates to:
  /// **'Point wispie at the folders your songs live in. It only reads them, and you can add as many as you like.'**
  String get setupFoldersSubtitle;

  /// Title for the storage permission card in setup
  ///
  /// In en, this message translates to:
  /// **'Storage permission'**
  String get setupStoragePermissionTitle;

  /// Subtitle for the storage permission card in setup
  ///
  /// In en, this message translates to:
  /// **'wispie needs it to find audio files on this device.'**
  String get setupStoragePermissionSubtitle;

  /// Label for the button opening system settings to grant permission
  ///
  /// In en, this message translates to:
  /// **'Open system settings'**
  String get setupOpenSystemSettings;

  /// Label for the button granting storage permission
  ///
  /// In en, this message translates to:
  /// **'Grant permission'**
  String get setupGrantPermission;

  /// Title shown when no music folders have been added in setup
  ///
  /// In en, this message translates to:
  /// **'No folders yet'**
  String get setupNoFoldersTitle;

  /// Subtitle shown when no music folders have been added in setup
  ///
  /// In en, this message translates to:
  /// **'Add the one that holds your songs.'**
  String get setupNoFoldersSubtitle;

  /// Tooltip for the remove folder button in setup and folder management
  ///
  /// In en, this message translates to:
  /// **'Remove folder'**
  String get setupRemoveFolderTooltip;

  /// Label for the add folder button in setup
  ///
  /// In en, this message translates to:
  /// **'Add a folder'**
  String get setupAddFolder;

  /// Label for the music folders count in the setup summary
  ///
  /// In en, this message translates to:
  /// **'Music folders'**
  String get setupSummaryMusicFolders;

  /// Title of the ready and summary step in setup
  ///
  /// In en, this message translates to:
  /// **'You are all set.'**
  String get setupReadyTitle;

  /// Title of the ready step personalized with the user's name
  ///
  /// In en, this message translates to:
  /// **'You are all set, {name}.'**
  String setupReadyTitleNamed(String name);

  /// Subtitle of the ready step in setup
  ///
  /// In en, this message translates to:
  /// **'Here is what we set up. You can change any of it later from Settings.'**
  String get setupReadySubtitle;

  /// On toggle label used in setup
  ///
  /// In en, this message translates to:
  /// **'On'**
  String get setupOn;

  /// Off label shared by setup toggles, visualizer options, and playback value readouts
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get setupOff;

  /// Snackbar shown when loading backups fails, including the error
  ///
  /// In en, this message translates to:
  /// **'Error loading backups: {error}'**
  String backupLoadError(Object error);

  /// Snackbar shown after a backup is created, including its filename
  ///
  /// In en, this message translates to:
  /// **'Backup created: {name}'**
  String backupCreated(Object name);

  /// Snackbar shown when backup creation fails, including the error
  ///
  /// In en, this message translates to:
  /// **'Failed to create backup: {error}'**
  String backupCreateFailed(Object error);

  /// Snackbar shown when backup validation fails, including the error
  ///
  /// In en, this message translates to:
  /// **'Failed to validate backup: {error}'**
  String backupValidateFailed(Object error);

  /// Title of the full data replace confirmation dialog
  ///
  /// In en, this message translates to:
  /// **'DANGER: Full Data Replace'**
  String get backupReplaceTitle;

  /// Confirmation prompt naming the backup being restored
  ///
  /// In en, this message translates to:
  /// **'Are you absolutely sure you want to restore from {name}?'**
  String backupReplaceConfirm(Object name);

  /// Warning heading listing the data that will be replaced
  ///
  /// In en, this message translates to:
  /// **'WARNING: This will COMPLETELY REPLACE all your current data:'**
  String get backupReplaceWarning;

  /// Bullet listing statistics and play history to be replaced
  ///
  /// In en, this message translates to:
  /// **'• All your current statistics and play history'**
  String get backupReplaceItemStats;

  /// Bullet listing favorites and playlists to be replaced
  ///
  /// In en, this message translates to:
  /// **'• All your favorites and playlists'**
  String get backupReplaceItemFavorites;

  /// Bullet listing hidden songs and preferences to be replaced
  ///
  /// In en, this message translates to:
  /// **'• All your hidden songs and preferences'**
  String get backupReplaceItemHidden;

  /// Bullet listing settings and state to be replaced
  ///
  /// In en, this message translates to:
  /// **'• All your current settings and state'**
  String get backupReplaceItemSettings;

  /// Bullet listing the scanned song library to be replaced
  ///
  /// In en, this message translates to:
  /// **'• Your scanned song library'**
  String get backupReplaceItemLibrary;

  /// Note about re-linking album art and file paths after restore
  ///
  /// In en, this message translates to:
  /// **'Album art and file paths are re-linked to this device automatically after the restore. Tracks in the backup whose files are not on this device are removed from the library.'**
  String get backupReplaceRekeyNote;

  /// Warning that current data will be permanently lost
  ///
  /// In en, this message translates to:
  /// **'YOUR CURRENT DATA WILL BE PERMANENTLY LOST!'**
  String get backupReplaceIrreversible;

  /// Warning that the replace action cannot be undone
  ///
  /// In en, this message translates to:
  /// **'There is NO way to undo this action.'**
  String get backupReplaceNoUndo;

  /// Label for the confirm replace everything button
  ///
  /// In en, this message translates to:
  /// **'YES, REPLACE EVERYTHING'**
  String get backupReplaceConfirmAction;

  /// Label shown while restoring a backup
  ///
  /// In en, this message translates to:
  /// **'Restoring data…'**
  String get backupRestoringLabel;

  /// Snackbar shown after a successful backup restore
  ///
  /// In en, this message translates to:
  /// **'All data replaced successfully!'**
  String get backupRestoreSuccess;

  /// Snackbar shown when backup restore fails, including the error
  ///
  /// In en, this message translates to:
  /// **'Failed to restore backup: {error}'**
  String backupRestoreFailed(Object error);

  /// Progress label while the library is reloaded after a restore
  ///
  /// In en, this message translates to:
  /// **'Reloading the library…'**
  String get backupRestoreReloadingLibrary;

  /// Progress label while playlists and recommendation mixes are rebuilt after a restore
  ///
  /// In en, this message translates to:
  /// **'Refreshing playlists and mixes…'**
  String get backupRestoreRefreshingPlaylists;

  /// Title of the dialog confirming deletion of a backup
  ///
  /// In en, this message translates to:
  /// **'Delete Backup'**
  String get backupDeleteTitle;

  /// Confirmation message asking whether to delete a named backup
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete {name}?'**
  String backupDeleteConfirm(Object name);

  /// Uppercase label for the delete button in the delete-backup dialog
  ///
  /// In en, this message translates to:
  /// **'DELETE'**
  String get backupDeleteUpper;

  /// Snackbar message shown after a backup is deleted
  ///
  /// In en, this message translates to:
  /// **'Backup deleted'**
  String get backupDeleted;

  /// Snackbar message shown when deleting a backup fails
  ///
  /// In en, this message translates to:
  /// **'Failed to delete backup: {error}'**
  String backupDeleteFailed(Object error);

  /// Snackbar message showing the path a backup was exported to
  ///
  /// In en, this message translates to:
  /// **'Backup exported to: {path}'**
  String backupExportedTo(Object path);

  /// Snackbar shown when there is no older backup to compare against
  ///
  /// In en, this message translates to:
  /// **'No older backup to compare with.'**
  String get backupNoOlderBackup;

  /// Loading label shown while comparing two backups
  ///
  /// In en, this message translates to:
  /// **'Comparing backups...'**
  String get backupComparing;

  /// Title of the backup comparison dialog referencing the older backup number
  ///
  /// In en, this message translates to:
  /// **'Comparison with #{number}'**
  String backupComparisonTitle(int number);

  /// Row label for stats rows difference in backup comparison
  ///
  /// In en, this message translates to:
  /// **'Stats Rows'**
  String get backupDiffStatsRows;

  /// Row label for size difference in backup comparison
  ///
  /// In en, this message translates to:
  /// **'Size'**
  String get backupDiffSize;

  /// Title for the data-added row in backup comparison
  ///
  /// In en, this message translates to:
  /// **'Data Added'**
  String get backupDiffDataAdded;

  /// Uppercase label for the close button in the backup comparison dialog
  ///
  /// In en, this message translates to:
  /// **'CLOSE'**
  String get backupCloseUpper;

  /// Snackbar shown when comparing backups fails
  ///
  /// In en, this message translates to:
  /// **'Error comparing backups: {error}'**
  String backupCompareError(Object error);

  /// Text shown when a compared value is unchanged
  ///
  /// In en, this message translates to:
  /// **'No change'**
  String get backupNoChange;

  /// Title of the backup management screen
  ///
  /// In en, this message translates to:
  /// **'Backup Management'**
  String get backupManagementTitle;

  /// Button label shown while a backup is being created
  ///
  /// In en, this message translates to:
  /// **'Creating...'**
  String get backupCreating;

  /// Create Backup label shared by the backup management button and the create-backup dialog title
  ///
  /// In en, this message translates to:
  /// **'Create Backup'**
  String get backupCreateAction;

  /// Title shown when no backups exist yet
  ///
  /// In en, this message translates to:
  /// **'No backups yet'**
  String get backupEmptyTitle;

  /// Subtitle shown when no backups exist yet
  ///
  /// In en, this message translates to:
  /// **'Create your first backup to protect your data'**
  String get backupEmptySubtitle;

  /// Label showing a backup's file size
  ///
  /// In en, this message translates to:
  /// **'Size: {size}'**
  String backupSizeLabel(Object size);

  /// Restore label shared by backup management and the restore dialog
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get backupActionRestore;

  /// Action label to compare a backup with the previous one
  ///
  /// In en, this message translates to:
  /// **'Compare'**
  String get backupActionCompare;

  /// Restart Required title shared by backup restore and indexer restart dialogs
  ///
  /// In en, this message translates to:
  /// **'Restart Required'**
  String get backupRestartTitle;

  /// Message explaining a restart is needed after backup restore
  ///
  /// In en, this message translates to:
  /// **'Backup restore has been completed successfully.\n\nThe app needs to restart to apply all changes properly.'**
  String get backupRestartMessage;

  /// Restart Now label shared by backup restore and indexer restart dialogs
  ///
  /// In en, this message translates to:
  /// **'Restart Now'**
  String get backupRestartNow;

  /// Subtitle of the create-backup options dialog
  ///
  /// In en, this message translates to:
  /// **'Select content to backup'**
  String get backupSelectContentSubtitle;

  /// Display name for the artist art cache backup content type
  ///
  /// In en, this message translates to:
  /// **'Artist Art Cache'**
  String get backupContentArtistArtCache;

  /// Display name for the album art cache backup content type
  ///
  /// In en, this message translates to:
  /// **'Album Art Cache'**
  String get backupContentAlbumArtCache;

  /// Description for the user stats backup content type
  ///
  /// In en, this message translates to:
  /// **'Play history, stats, merged groups'**
  String get backupContentDescUserStats;

  /// Description for the user data backup content type
  ///
  /// In en, this message translates to:
  /// **'Favorites, playlists, preferences'**
  String get backupContentDescUserData;

  /// Description for the user settings backup content type
  ///
  /// In en, this message translates to:
  /// **'Theme, sort order, app preferences'**
  String get backupContentDescUserSettings;

  /// Description for the cover cache backup content type
  ///
  /// In en, this message translates to:
  /// **'Cached album artwork'**
  String get backupContentDescCoverCache;

  /// Description for the library cache backup content type
  ///
  /// In en, this message translates to:
  /// **'Cached metadata'**
  String get backupContentDescLibraryCache;

  /// Description for the search index backup content type
  ///
  /// In en, this message translates to:
  /// **'Search database'**
  String get backupContentDescSearchIndex;

  /// Description for the waveform cache backup content type
  ///
  /// In en, this message translates to:
  /// **'Waveform data'**
  String get backupContentDescWaveformCache;

  /// Description for the color cache backup content type
  ///
  /// In en, this message translates to:
  /// **'Color palettes'**
  String get backupContentDescColorCache;

  /// Description for the lyrics cache backup content type
  ///
  /// In en, this message translates to:
  /// **'Cached lyrics'**
  String get backupContentDescLyricsCache;

  /// Description for the artist art cache backup content type
  ///
  /// In en, this message translates to:
  /// **'Cached artist images'**
  String get backupContentDescArtistArtCache;

  /// Description for the album art cache backup content type
  ///
  /// In en, this message translates to:
  /// **'Cached album images'**
  String get backupContentDescAlbumArtCache;

  /// Default title of the restore/import progress dialog
  ///
  /// In en, this message translates to:
  /// **'Restoring data'**
  String get backupRestoringDataTitle;

  /// Title of the select-data-to-restore dialog
  ///
  /// In en, this message translates to:
  /// **'Select Data to Restore'**
  String get importSelectTitle;

  /// Section header for cache categories in the restore dialog
  ///
  /// In en, this message translates to:
  /// **'Cache'**
  String get importSectionCache;

  /// Title of the restore options section
  ///
  /// In en, this message translates to:
  /// **'Restore Options'**
  String get importOptionsTitle;

  /// Checkbox label to replace existing databases before restoring
  ///
  /// In en, this message translates to:
  /// **'Replace Databases'**
  String get importReplaceDatabases;

  /// Subtitle explaining the replace-databases restore option
  ///
  /// In en, this message translates to:
  /// **'Clear existing data before restoring'**
  String get importReplaceDatabasesSubtitle;

  /// Validation message when the password field is empty
  ///
  /// In en, this message translates to:
  /// **'Enter your password'**
  String get syncEnterPassword;

  /// Error message when an unexpected authentication error occurs
  ///
  /// In en, this message translates to:
  /// **'Something went wrong: {error}'**
  String syncAuthUnexpectedError(String error);

  /// Error shown when the chosen username is already taken
  ///
  /// In en, this message translates to:
  /// **'That username is already taken'**
  String get syncUsernameTaken;

  /// Segmented control label for recover mode
  ///
  /// In en, this message translates to:
  /// **'Recover'**
  String get syncModeRecover;

  /// Label for the username text field
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get syncUsername;

  /// Warning about end-to-end encryption and key recovery
  ///
  /// In en, this message translates to:
  /// **'Your data is end-to-end encrypted. If you lose both your password and recovery key, it cannot be recovered.'**
  String get syncEncryptionWarning;

  /// Button label shown while securing the account
  ///
  /// In en, this message translates to:
  /// **'Securing your account...'**
  String get syncSecuringAccount;

  /// Button label to create a sync account
  ///
  /// In en, this message translates to:
  /// **'Create account'**
  String get syncCreateAccount;

  /// Log in label shared by the sync mode segmented control and the log in button
  ///
  /// In en, this message translates to:
  /// **'Log in'**
  String get syncLogIn;

  /// Button label to recover a sync account
  ///
  /// In en, this message translates to:
  /// **'Recover account'**
  String get syncRecoverAccount;

  /// Button label to hide advanced server settings
  ///
  /// In en, this message translates to:
  /// **'Hide advanced'**
  String get syncHideAdvanced;

  /// Button label to show advanced server settings
  ///
  /// In en, this message translates to:
  /// **'Advanced'**
  String get syncAdvanced;

  /// Snackbar shown after saving the recovery key to a file
  ///
  /// In en, this message translates to:
  /// **'Recovery key saved'**
  String get syncRecoveryKeySaved;

  /// Snackbar shown when saving the recovery key file fails
  ///
  /// In en, this message translates to:
  /// **'Could not save file'**
  String get syncCouldNotSaveFile;

  /// Title of the recovery key reveal card
  ///
  /// In en, this message translates to:
  /// **'Your recovery key'**
  String get syncRecoveryKeyRevealTitle;

  /// Body explaining the recovery key is shown only once
  ///
  /// In en, this message translates to:
  /// **'This is the only way to regain access if you forget your password. It is shown once. Store it somewhere safe.'**
  String get syncRecoveryKeyRevealBody;

  /// Snackbar shown after copying the recovery key
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get syncCopied;

  /// Button label to copy the recovery key
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get syncCopy;

  /// Button label to save the recovery key to a file
  ///
  /// In en, this message translates to:
  /// **'Save to file'**
  String get syncSaveToFile;

  /// Checkbox label confirming the recovery key was saved
  ///
  /// In en, this message translates to:
  /// **'I saved my recovery key'**
  String get syncRecoveryKeySavedCheckbox;

  /// Title when a fresh account uploads library data
  ///
  /// In en, this message translates to:
  /// **'Upload your library data'**
  String get syncUploadTitle;

  /// Title when setting up a device for an existing account
  ///
  /// In en, this message translates to:
  /// **'Set up this device'**
  String get syncSetupDeviceTitle;

  /// Body text for the fresh account upload step
  ///
  /// In en, this message translates to:
  /// **'Auto-sync turns on after your data is uploaded once.'**
  String get syncFreshAccountBody;

  /// Body text for choosing how a device joins cloud data
  ///
  /// In en, this message translates to:
  /// **'Choose how this device joins your cloud data. Auto-sync turns on after this step.'**
  String get syncChooseDeviceBody;

  /// Button to sync all data immediately
  ///
  /// In en, this message translates to:
  /// **'Sync everything now'**
  String get syncEverythingNow;

  /// Button to merge this device with cloud data
  ///
  /// In en, this message translates to:
  /// **'Merge this device with cloud'**
  String get syncMergeWithCloud;

  /// Button to set up this device as new
  ///
  /// In en, this message translates to:
  /// **'Set up as new device'**
  String get syncSetupNewDevice;

  /// Explanation of merging versus setting up as a new device
  ///
  /// In en, this message translates to:
  /// **'Merging keeps both sides. Setting up as a new device erases this device\'s synced data first and is safer if this device already holds an older copy of the same history.'**
  String get syncMergeExplanation;

  /// Title shown when cloud data was replaced by another device
  ///
  /// In en, this message translates to:
  /// **'Cloud data was replaced'**
  String get syncCloudReplacedTitle;

  /// Body explaining sync is paused after cloud replacement
  ///
  /// In en, this message translates to:
  /// **'Another device overwrote the cloud. Sync is paused on this device until you choose.'**
  String get syncCloudReplacedBody;

  /// Button to merge this device into the new cloud data
  ///
  /// In en, this message translates to:
  /// **'Merge this device into the new cloud data'**
  String get syncMergeIntoCloud;

  /// Progress label while signing in
  ///
  /// In en, this message translates to:
  /// **'Signing in...'**
  String get syncPhaseSigningIn;

  /// Progress label while checking cloud state
  ///
  /// In en, this message translates to:
  /// **'Checking cloud...'**
  String get syncPhaseCheckingCloud;

  /// Progress label while downloading a backup
  ///
  /// In en, this message translates to:
  /// **'Downloading backup...'**
  String get syncPhaseDownloadingBackup;

  /// Progress label while applying a downloaded backup
  ///
  /// In en, this message translates to:
  /// **'Applying backup...'**
  String get syncPhaseApplyingBackup;

  /// Progress label while downloading changes
  ///
  /// In en, this message translates to:
  /// **'Downloading changes...'**
  String get syncPhaseDownloadingChanges;

  /// Progress label while merging data
  ///
  /// In en, this message translates to:
  /// **'Merging...'**
  String get syncPhaseMerging;

  /// Progress label while preparing an upload
  ///
  /// In en, this message translates to:
  /// **'Preparing upload...'**
  String get syncPhasePreparingUpload;

  /// Progress label while encrypting data
  ///
  /// In en, this message translates to:
  /// **'Encrypting...'**
  String get syncPhaseEncrypting;

  /// Progress label while uploading data
  ///
  /// In en, this message translates to:
  /// **'Uploading...'**
  String get syncPhaseUploading;

  /// Progress label while finishing sync
  ///
  /// In en, this message translates to:
  /// **'Finishing up...'**
  String get syncPhaseFinishing;

  /// Progress label shown when sync fails
  ///
  /// In en, this message translates to:
  /// **'Sync failed'**
  String get syncPhaseError;

  /// Fallback progress label when no progress details are available
  ///
  /// In en, this message translates to:
  /// **'Syncing...'**
  String get syncSyncing;

  /// Server info line shown when a reachable sync server allows registration
  ///
  /// In en, this message translates to:
  /// **'{name} - API v{version}'**
  String syncServerInfo(String name, String version);

  /// Server info line shown when sync server registration is closed
  ///
  /// In en, this message translates to:
  /// **'{name} - API v{version} - registration closed'**
  String syncServerInfoClosed(String name, String version);

  /// Error message when a sync server cannot be reached
  ///
  /// In en, this message translates to:
  /// **'Could not reach the server'**
  String get syncServerUnreachable;

  /// Warning shown when sync server URL uses plain HTTP
  ///
  /// In en, this message translates to:
  /// **'Plain http: only use on a trusted private network'**
  String get syncInsecureHttpWarning;

  /// Label for the sync server URL text field
  ///
  /// In en, this message translates to:
  /// **'Server URL'**
  String get syncServerUrl;

  /// Button label while checking a sync server
  ///
  /// In en, this message translates to:
  /// **'Checking...'**
  String get syncChecking;

  /// Button to check the sync server connection
  ///
  /// In en, this message translates to:
  /// **'Check server'**
  String get syncCheckServer;

  /// Button to reset the sync server URL to default
  ///
  /// In en, this message translates to:
  /// **'Reset to default'**
  String get syncResetDefault;

  /// Subtitle while auto-backup is creating a backup
  ///
  /// In en, this message translates to:
  /// **'Creating backup...'**
  String get autoBackupRunningSubtitle;

  /// Title of the auto-backup success notification
  ///
  /// In en, this message translates to:
  /// **'Auto-Backup Complete'**
  String get autoBackupCompleteTitle;

  /// Title of the auto-backup failure notification
  ///
  /// In en, this message translates to:
  /// **'Auto-Backup Failed'**
  String get autoBackupFailedTitle;

  /// Subtitle of the auto-backup storage permission prompt
  ///
  /// In en, this message translates to:
  /// **'Auto-backup needs storage access'**
  String get autoBackupPermissionSubtitle;

  /// Button to grant storage permission for auto-backup
  ///
  /// In en, this message translates to:
  /// **'Grant'**
  String get autoBackupGrant;

  /// Title of the downgrade warning dialog
  ///
  /// In en, this message translates to:
  /// **'Older version detected'**
  String get downgradeTitle;

  /// Warning that data may break when running an older app version
  ///
  /// In en, this message translates to:
  /// **'wispie was last opened on {previousVersion}, but this is {currentVersion}. Your data may have been changed by a newer version and could break or be lost on this one.'**
  String downgradeMessage(String previousVersion, String currentVersion);

  /// Button to quit the app in the downgrade warning
  ///
  /// In en, this message translates to:
  /// **'Quit'**
  String get downgradeQuit;

  /// Button to proceed despite downgrade risk
  ///
  /// In en, this message translates to:
  /// **'Risk it'**
  String get downgradeRiskIt;

  /// Group header for indexer settings
  ///
  /// In en, this message translates to:
  /// **'Indexer Settings'**
  String get indexerSettingsGroupTitle;

  /// Setting title to hide duplicate tracks across folders
  ///
  /// In en, this message translates to:
  /// **'Prevent Duplicate Tracks'**
  String get indexerPreventDuplicatesTitle;

  /// Subtitle explaining duplicate hiding by filename
  ///
  /// In en, this message translates to:
  /// **'Hide songs with the same filename across folders'**
  String get indexerPreventDuplicatesSubtitle;

  /// Setting title to extract featured artists from titles
  ///
  /// In en, this message translates to:
  /// **'Extract Featured Artists'**
  String get indexerExtractFeaturedTitle;

  /// Subtitle explaining moving ft/feat artists to artist field
  ///
  /// In en, this message translates to:
  /// **'Move \"ft./feat.\" artists from title to artist field'**
  String get indexerExtractFeaturedSubtitle;

  /// Group header for database operations
  ///
  /// In en, this message translates to:
  /// **'Database Operations'**
  String get indexerDatabaseOpsGroupTitle;

  /// Warning that an operation requires an app restart
  ///
  /// In en, this message translates to:
  /// **'This operation requires an app restart to apply changes.'**
  String get indexerWarnRestart;

  /// Group header for cover and search settings
  ///
  /// In en, this message translates to:
  /// **'Cover & Search'**
  String get indexerCoverSearchGroupTitle;

  /// Warning that missing files are removed but user data retained
  ///
  /// In en, this message translates to:
  /// **'Tracks whose files are no longer on this device will be removed from the library. Favourites, playlists and play counts are kept and reattach if the files come back.'**
  String get indexerWarnRepairLinks;

  /// Warning that search index changes may need a restart
  ///
  /// In en, this message translates to:
  /// **'You may need to restart the app for search index changes to fully apply.'**
  String get indexerWarnSearchRestart;

  /// Group header for content caches
  ///
  /// In en, this message translates to:
  /// **'Content Caches'**
  String get indexerContentCachesGroupTitle;

  /// Group header for recommendations
  ///
  /// In en, this message translates to:
  /// **'Recommendations'**
  String get indexerRecommendationsGroupTitle;

  /// Indexer label shared by the Indexer screen app bar and the settings search entry
  ///
  /// In en, this message translates to:
  /// **'Indexer'**
  String get indexerTitle;

  /// Progress subtitle showing artists and albums counts
  ///
  /// In en, this message translates to:
  /// **'Artists {artists}, albums {albums}...'**
  String indexerArtistsAlbumsProgress(String artists, String albums);

  /// Progress subtitle while processing
  ///
  /// In en, this message translates to:
  /// **'Processing {progress}...'**
  String indexerProcessing(String progress);

  /// Unknown error text shared by the indexer and auto-backup notifications
  ///
  /// In en, this message translates to:
  /// **'Unknown error'**
  String get indexerUnknownError;

  /// Status text when an operation completes
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get indexerCompleted;

  /// Cache progress count as processed over total
  ///
  /// In en, this message translates to:
  /// **'{processed}/{total} cached'**
  String indexerCached(int processed, int total);

  /// Cache progress count including failed count
  ///
  /// In en, this message translates to:
  /// **'{processed}/{total} cached ({failed} failed)'**
  String indexerCachedFailed(int processed, int total, int failed);

  /// Status text when a cache is ready to rebuild
  ///
  /// In en, this message translates to:
  /// **'Ready to rebuild'**
  String get indexerReadyToRebuild;

  /// Progress text for the artists-only cache
  ///
  /// In en, this message translates to:
  /// **'Artists {progress}'**
  String indexerArtistsOnly(String progress);

  /// Progress text for the albums-only cache
  ///
  /// In en, this message translates to:
  /// **'Albums {progress}'**
  String indexerAlbumsOnly(String progress);

  /// Question shown when a cache has failed items
  ///
  /// In en, this message translates to:
  /// **'This cache has {failed} failed items. What would you like to do?'**
  String indexerFailedItemsQuestion(int failed);

  /// Button to view the count of failed items
  ///
  /// In en, this message translates to:
  /// **'View {failed} Failed'**
  String indexerViewFailed(int failed);

  /// Button to retry failed items
  ///
  /// In en, this message translates to:
  /// **'Retry Failed'**
  String get indexerRetryFailed;

  /// Button to force rebuild a cache
  ///
  /// In en, this message translates to:
  /// **'Force Rebuild'**
  String get indexerForceRebuild;

  /// Confirmation when a cache is already complete
  ///
  /// In en, this message translates to:
  /// **'This cache is already complete ({processed}/{total}). Do you want to force rebuild it?'**
  String indexerAlreadyCompleteQuestion(int processed, int total);

  /// Button to confirm an action in a dialog
  ///
  /// In en, this message translates to:
  /// **'Do It'**
  String get indexerDoIt;

  /// Warning not to close the app during operation
  ///
  /// In en, this message translates to:
  /// **'Please do not close the app'**
  String get indexerDoNotClose;

  /// Message that operation completed and restart is needed
  ///
  /// In en, this message translates to:
  /// **'The operation has been completed successfully.\n\nThe app needs to restart to apply all changes properly.'**
  String get indexerRestartRequiredMessage;

  /// Title for the failed items dialog
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 Failed Item} other{{count} Failed Items}}'**
  String indexerFailedItemsTitle(int count);

  /// Message listing items that could not be processed
  ///
  /// In en, this message translates to:
  /// **'The following items could not be processed:'**
  String get indexerCouldNotProcess;

  /// Choice to process only missing items
  ///
  /// In en, this message translates to:
  /// **'Just Missing'**
  String get indexerJustMissing;

  /// Choice to force process all items
  ///
  /// In en, this message translates to:
  /// **'Force All'**
  String get indexerForceAll;

  /// App bar title for the beat sync calibration screen
  ///
  /// In en, this message translates to:
  /// **'Beat sync'**
  String get beatSyncTitle;

  /// Message prompting to play a song to calibrate beat
  ///
  /// In en, this message translates to:
  /// **'Play a song to calibrate.'**
  String get beatPlayToCalibrate;

  /// Message while analyzing beats
  ///
  /// In en, this message translates to:
  /// **'Analyzing beats...'**
  String get beatAnalyzing;

  /// Message when a track has no clear beat
  ///
  /// In en, this message translates to:
  /// **'No clear beat in this track.'**
  String get beatNoClearBeat;

  /// Instruction to drag until particle bursts land on clicks
  ///
  /// In en, this message translates to:
  /// **'Drag until the particle bursts land on the clicks.'**
  String get beatDragInstruction;

  /// Display of the beat offset in milliseconds
  ///
  /// In en, this message translates to:
  /// **'{value} ms'**
  String beatOffsetMs(int value);

  /// Button to reset the beat offset to zero
  ///
  /// In en, this message translates to:
  /// **'Reset to 0 ms'**
  String get beatResetToZero;

  /// Library label shared by the screen title, breadcrumb, nav tab, settings page, settings group, and song menu section
  ///
  /// In en, this message translates to:
  /// **'Library'**
  String get libraryTitle;

  /// Tab label for the folders view
  ///
  /// In en, this message translates to:
  /// **'Folders'**
  String get libraryFoldersTab;

  /// Empty state title when no music folder is selected
  ///
  /// In en, this message translates to:
  /// **'No music folder yet'**
  String get libraryNoMusicFolderTitle;

  /// Empty state message prompting to select a folder in Home
  ///
  /// In en, this message translates to:
  /// **'Select a music folder in Home to fill this out.'**
  String get libraryNoMusicFolderMessage;

  /// Error title when the music folder cannot be found
  ///
  /// In en, this message translates to:
  /// **'Could not find your music folder'**
  String get libraryFolderErrorTitle;

  /// Error title when the library fails to load
  ///
  /// In en, this message translates to:
  /// **'Could not load library'**
  String get libraryLoadErrorTitle;

  /// Error title when a folder cannot be opened
  ///
  /// In en, this message translates to:
  /// **'Could not open folder'**
  String get libraryOpenFolderErrorTitle;

  /// Empty state title when a filter has no matches
  ///
  /// In en, this message translates to:
  /// **'No matches'**
  String get libraryNoMatchesTitle;

  /// Empty message when no library items match the query
  ///
  /// In en, this message translates to:
  /// **'Nothing in your library matches \"{query}\".'**
  String libraryNoMatchesMessage(String query);

  /// Empty message when no items in a folder match the query
  ///
  /// In en, this message translates to:
  /// **'Nothing in this folder matches \"{query}\".'**
  String libraryFolderNoMatchesMessage(String query);

  /// Empty message when no items in a collection match the query
  ///
  /// In en, this message translates to:
  /// **'Nothing here matches \"{query}\".'**
  String libraryCollectionNoMatchesMessage(String query);

  /// Favorites label shared by the library collection, the sync category, and the shuffle weight
  ///
  /// In en, this message translates to:
  /// **'Favorites'**
  String get libraryFavorites;

  /// Subtitle showing the number of merged groups
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 group} other{{count} groups}}'**
  String libraryMergedGroupsCount(int count);

  /// Tooltip to create a new merge group
  ///
  /// In en, this message translates to:
  /// **'Create new merge group'**
  String get libraryCreateMergeGroupTooltip;

  /// Action label to delete a playlist
  ///
  /// In en, this message translates to:
  /// **'Delete playlist'**
  String get libraryDeletePlaylist;

  /// Tooltip for playlist options
  ///
  /// In en, this message translates to:
  /// **'Playlist options'**
  String get libraryPlaylistOptions;

  /// Tooltip for folder options
  ///
  /// In en, this message translates to:
  /// **'Folder options'**
  String get libraryFolderOptions;

  /// Placeholder for the library filter input in all view
  ///
  /// In en, this message translates to:
  /// **'Filter folders, playlists, songs...'**
  String get libraryFilterAllHint;

  /// Placeholder for the library filter input in songs view
  ///
  /// In en, this message translates to:
  /// **'Filter folders, songs...'**
  String get libraryFilterSongsHint;

  /// Placeholder for the library filter input in collections view
  ///
  /// In en, this message translates to:
  /// **'Filter artists, albums...'**
  String get libraryFilterCollectionsHint;

  /// Track count shared by folder rows, home, search results, saved queues, and the sleep timer
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 song} other{{count} songs}}'**
  String libraryTrackCount(int count);

  /// Label for the All collection or folder, also used by search filters, folder selection, and the restore dialog
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get libraryAll;

  /// Tooltip to shuffle a folder
  ///
  /// In en, this message translates to:
  /// **'Shuffle folder'**
  String get libraryShuffleFolderTooltip;

  /// Empty state title when there are no artists
  ///
  /// In en, this message translates to:
  /// **'No artists yet'**
  String get libraryNoArtistsTitle;

  /// Empty state title when there are no albums
  ///
  /// In en, this message translates to:
  /// **'No albums yet'**
  String get libraryNoAlbumsTitle;

  /// Empty-state message on library artists/albums view prompting to scan a music folder
  ///
  /// In en, this message translates to:
  /// **'Scan a music folder to fill this out.'**
  String get libraryScanToFillMessage;

  /// Clear label shared by settings, storage rows, select songs, and library filters
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get actionClear;

  /// Label for search action in navigation, home, and lyrics search
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get actionSearch;

  /// Tooltip for shuffle-all action on home and library
  ///
  /// In en, this message translates to:
  /// **'Shuffle all'**
  String get actionShuffleAll;

  /// Action label to open the full recent queues list
  ///
  /// In en, this message translates to:
  /// **'See all'**
  String get actionSeeAll;

  /// Subtitle on recent queue cards showing date and track count
  ///
  /// In en, this message translates to:
  /// **'{date}, {count, plural, =1{1 song} other{{count} songs}}'**
  String homeQueueCardSubtitle(String date, int count);

  /// Snackbar message after replacing the queue with selected tracks
  ///
  /// In en, this message translates to:
  /// **'Playing {count, plural, =1{1 track} other{{count} tracks}}'**
  String homePlayingCount(int count);

  /// Action label to open the player from the queue apply snackbar
  ///
  /// In en, this message translates to:
  /// **'Open Player'**
  String get homeOpenPlayer;

  /// Button label to play selected songs immediately
  ///
  /// In en, this message translates to:
  /// **'Play Now'**
  String get homePlayNow;

  /// Snackbar message when a queue replacement is pending
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 track will play after the current song} other{{count} tracks will play after the current song}}'**
  String homePlayAfterCount(int count);

  /// Play After Current Song label shared by the home queue sheet and session detail
  ///
  /// In en, this message translates to:
  /// **'Play After Current Song'**
  String get homePlayAfterCurrent;

  /// Sheet action to save a recommendation as a new playlist
  ///
  /// In en, this message translates to:
  /// **'Save to new playlist'**
  String get homeSaveToNewPlaylist;

  /// Sheet action to unpin a recommendation
  ///
  /// In en, this message translates to:
  /// **'Unpin'**
  String get homeUnpin;

  /// Sheet action to pin a recommendation
  ///
  /// In en, this message translates to:
  /// **'Pin recommendation'**
  String get homePinRecommendation;

  /// Sheet action to rename a recommendation
  ///
  /// In en, this message translates to:
  /// **'Rename recommendation'**
  String get homeRenameRecommendation;

  /// Dialog title for renaming a recommendation
  ///
  /// In en, this message translates to:
  /// **'Rename Recommendation'**
  String get homeRenameRecommendationTitle;

  /// Sheet action to remove a recommendation
  ///
  /// In en, this message translates to:
  /// **'Remove recommendation'**
  String get homeRemoveRecommendation;

  /// Dialog title confirming removal of a recommendation
  ///
  /// In en, this message translates to:
  /// **'Remove recommendation?'**
  String get homeRemoveRecommendationTitle;

  /// Confirmation message naming the recommendation to remove
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to remove \"{title}\"?'**
  String homeRemoveRecommendationMessage(String title);

  /// Title for the home error empty state
  ///
  /// In en, this message translates to:
  /// **'Something went wrong'**
  String get homeErrorTitle;

  /// Action button to retry loading after a home error
  ///
  /// In en, this message translates to:
  /// **'Try Again'**
  String get homeTryAgain;

  /// Title for the empty library state on home
  ///
  /// In en, this message translates to:
  /// **'No songs found'**
  String get homeNoSongsTitle;

  /// Message prompting to select a music folder when no songs exist
  ///
  /// In en, this message translates to:
  /// **'Select your music folder to start listening offline.'**
  String get homeNoSongsMessage;

  /// Action button to select a music folder
  ///
  /// In en, this message translates to:
  /// **'Select Music Folder'**
  String get homeSelectFolder;

  /// Quick Picks label shared by the home section header and the settings search entry
  ///
  /// In en, this message translates to:
  /// **'Quick Picks'**
  String get homeQuickPicks;

  /// Recent Queues label shared by the home section header and the settings search entry
  ///
  /// In en, this message translates to:
  /// **'Recent Queues'**
  String get homeRecentQueues;

  /// Home section header for the user's own playlists, including imported YouTube ones
  ///
  /// In en, this message translates to:
  /// **'Your Playlists'**
  String get homePlaylists;

  /// For You label shared by the home section header and the settings search entry
  ///
  /// In en, this message translates to:
  /// **'For You'**
  String get homeForYou;

  /// Merged Songs label shared by the library collection and the merged songs screen
  ///
  /// In en, this message translates to:
  /// **'Merged Songs'**
  String get mergedTitle;

  /// Tooltip for the create merge group button
  ///
  /// In en, this message translates to:
  /// **'Create merge group'**
  String get mergedCreateGroupTooltip;

  /// Tab label showing the count of merge groups
  ///
  /// In en, this message translates to:
  /// **'Groups ({count})'**
  String mergedGroupsTab(int count);

  /// Tab label showing the count of auto-detected candidate groups
  ///
  /// In en, this message translates to:
  /// **'Auto-Find ({count})'**
  String mergedAutoFindTab(int count);

  /// Snackbar shown after merging selected songs
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Merged 1 song} other{Merged {count} songs}}'**
  String mergedCreatedSnack(int count);

  /// Empty state title when no merged songs exist
  ///
  /// In en, this message translates to:
  /// **'No merged songs yet'**
  String get mergedEmptyTitle;

  /// Empty state body explaining merge groups
  ///
  /// In en, this message translates to:
  /// **'Group different versions of the same song (remixes, live versions, acoustics) so they share one spot during shuffle.'**
  String get mergedEmptyBody;

  /// Button to create a merge group
  ///
  /// In en, this message translates to:
  /// **'Create Merge Group'**
  String get mergedCreateGroupButton;

  /// Snackbar when a song is set as priority in a group
  ///
  /// In en, this message translates to:
  /// **'\"{title}\" set as priority song'**
  String mergedPrioritySet(String title);

  /// Snackbar when priority is cleared
  ///
  /// In en, this message translates to:
  /// **'Priority cleared'**
  String get mergedPriorityCleared;

  /// Empty state title when no candidate variants are found
  ///
  /// In en, this message translates to:
  /// **'No candidate songs found'**
  String get mergedNoCandidatesTitle;

  /// Empty state body when no candidate variants are found
  ///
  /// In en, this message translates to:
  /// **'No unmerged song variants (remixes, live versions, acoustics) were detected in your library.'**
  String get mergedNoCandidatesBody;

  /// Label showing the number of potential merge groups found
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Found 1 potential group to merge} other{Found {count} potential groups to merge}}'**
  String mergedFoundGroups(int count);

  /// Button label to merge all suggested groups
  ///
  /// In en, this message translates to:
  /// **'Merge All'**
  String get mergedMergeAll;

  /// Dialog title for merging all suggestions
  ///
  /// In en, this message translates to:
  /// **'Merge All Suggestions'**
  String get mergedMergeAllTitle;

  /// Confirmation message for merging all suggested groups
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Create 1 merge group for detected song variants?} other{Create {count} merge groups for detected song variants?}}'**
  String mergedMergeAllConfirm(int count);

  /// Snackbar shown after creating merge groups from suggestions
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Created 1 merge group} other{Created {count} merge groups}}'**
  String mergedCreatedGroupsSnack(int count);

  /// Dialog title for unmerging a song
  ///
  /// In en, this message translates to:
  /// **'Unmerge Song'**
  String get mergedUnmergeTitle;

  /// Confirmation message for unmerging a song
  ///
  /// In en, this message translates to:
  /// **'Remove \"{title}\" from this merge group?'**
  String mergedUnmergeConfirm(String title);

  /// Button label to unmerge a song
  ///
  /// In en, this message translates to:
  /// **'Unmerge'**
  String get mergedUnmergeAction;

  /// Snackbar shown after unmerging a song
  ///
  /// In en, this message translates to:
  /// **'\"{title}\" unmerged'**
  String mergedUnmergedSnack(String title);

  /// Dialog title for deleting a merge group
  ///
  /// In en, this message translates to:
  /// **'Delete Merge Group'**
  String get mergedDeleteGroupTitle;

  /// Confirmation message for deleting a merge group
  ///
  /// In en, this message translates to:
  /// **'Unmerge all songs in this group?'**
  String get mergedDeleteGroupConfirm;

  /// Button label to unmerge all songs in a group
  ///
  /// In en, this message translates to:
  /// **'Unmerge All'**
  String get mergedUnmergeAllAction;

  /// Snackbar shown after deleting a merge group
  ///
  /// In en, this message translates to:
  /// **'Merge group deleted'**
  String get mergedGroupDeleted;

  /// Label for a merge group
  ///
  /// In en, this message translates to:
  /// **'Merge Group'**
  String get mergedGroupLabel;

  /// Count label of versions in a merge group
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 version} other{{count} versions}}'**
  String mergedVersionsCount(int count);

  /// Tooltip for the unmerge all action
  ///
  /// In en, this message translates to:
  /// **'Unmerge all'**
  String get mergedUnmergeAllTooltip;

  /// Badge label for the priority song
  ///
  /// In en, this message translates to:
  /// **'Priority'**
  String get mergedPriorityBadge;

  /// Tooltip explaining the priority song for shuffle
  ///
  /// In en, this message translates to:
  /// **'Priority song for shuffle'**
  String get mergedPrioritySongTooltip;

  /// Tooltip to set a song as priority
  ///
  /// In en, this message translates to:
  /// **'Set as priority song'**
  String get mergedSetPriorityTooltip;

  /// Tooltip to unmerge a song
  ///
  /// In en, this message translates to:
  /// **'Unmerge song'**
  String get mergedUnmergeSongTooltip;

  /// Selection count label in the merge dialog
  ///
  /// In en, this message translates to:
  /// **'{selected}/{total} selected'**
  String mergedSelectedCount(int selected, int total);

  /// Button label to merge selected songs
  ///
  /// In en, this message translates to:
  /// **'Merge'**
  String get mergedMergeAction;

  /// Title of the sleep timer screen and menu entry
  ///
  /// In en, this message translates to:
  /// **'Sleep Timer'**
  String get sleepTimerTitle;

  /// Label for the timer mode selector
  ///
  /// In en, this message translates to:
  /// **'Timer Mode'**
  String get sleepTimerModeLabel;

  /// Label for the duration selector
  ///
  /// In en, this message translates to:
  /// **'Duration'**
  String get sleepTimerDurationLabel;

  /// Suffix for minutes
  ///
  /// In en, this message translates to:
  /// **'min'**
  String get sleepTimerMinSuffix;

  /// Label for the number of tracks selector
  ///
  /// In en, this message translates to:
  /// **'Number of songs'**
  String get sleepTimerTracksLabel;

  /// Option title to loop the current song for a set time
  ///
  /// In en, this message translates to:
  /// **'Loop Current Song'**
  String get sleepTimerLoopTitle;

  /// Subtitle explaining the loop current song option
  ///
  /// In en, this message translates to:
  /// **'Repeat the current song for a set time'**
  String get sleepTimerLoopSubtitle;

  /// Option title to play for a duration then stop
  ///
  /// In en, this message translates to:
  /// **'Play for Time'**
  String get sleepTimerPlayForTimeTitle;

  /// Subtitle explaining the play for time option
  ///
  /// In en, this message translates to:
  /// **'Stop after a specified duration'**
  String get sleepTimerPlayForTimeSubtitle;

  /// Option title to stop after the current song
  ///
  /// In en, this message translates to:
  /// **'Stop After Current'**
  String get sleepTimerStopAfterCurrentTitle;

  /// Subtitle explaining the stop after current option
  ///
  /// In en, this message translates to:
  /// **'Stop when the current song ends'**
  String get sleepTimerStopAfterCurrentSubtitle;

  /// Option title to stop after X tracks
  ///
  /// In en, this message translates to:
  /// **'Stop after songs'**
  String get sleepTimerStopAfterTracksTitle;

  /// Subtitle explaining the stop after tracks option
  ///
  /// In en, this message translates to:
  /// **'Stop after playing X more songs'**
  String get sleepTimerStopAfterTracksSubtitle;

  /// Message when no song is playing for the sleep timer
  ///
  /// In en, this message translates to:
  /// **'No song is currently playing'**
  String get sleepTimerNoSong;

  /// Label for the current song in the sleep timer
  ///
  /// In en, this message translates to:
  /// **'Current song'**
  String get sleepTimerCurrentSongLabel;

  /// Option to let the current song finish before stopping
  ///
  /// In en, this message translates to:
  /// **'Let current song finish'**
  String get sleepTimerLetFinishTitle;

  /// Subtitle for the let current song finish option
  ///
  /// In en, this message translates to:
  /// **'Wait for the song to end first'**
  String get sleepTimerLetFinishSubtitle;

  /// Subtitle for the stop immediately option
  ///
  /// In en, this message translates to:
  /// **'Stop immediately when timer expires'**
  String get sleepTimerStopImmediatelySubtitle;

  /// Button to start the sleep timer
  ///
  /// In en, this message translates to:
  /// **'Start Timer'**
  String get sleepTimerStart;

  /// Button to cancel the active sleep timer
  ///
  /// In en, this message translates to:
  /// **'Cancel Active Timer'**
  String get sleepTimerCancelActive;

  /// Snackbar when the sleep timer is cancelled
  ///
  /// In en, this message translates to:
  /// **'Sleep timer cancelled'**
  String get sleepTimerCancelled;

  /// Snackbar when the sleep timer finishes
  ///
  /// In en, this message translates to:
  /// **'Sleep timer finished'**
  String get sleepTimerFinished;

  /// Status text while looping the current song
  ///
  /// In en, this message translates to:
  /// **'Looping current song for {minutes} minutes'**
  String sleepTimerLoopingFor(int minutes);

  /// Status text showing time until stop
  ///
  /// In en, this message translates to:
  /// **'Music will stop in {minutes} minutes'**
  String sleepTimerStopIn(int minutes);

  /// Status text for stop after current song
  ///
  /// In en, this message translates to:
  /// **'Will stop after current song ends'**
  String get sleepTimerStopAfterCurrent;

  /// Status text for stop after tracks
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Will stop after 1 more song} other{Will stop after {count} more songs}}'**
  String sleepTimerStopAfterTracks(int count);

  /// Placeholder text for the settings search field
  ///
  /// In en, this message translates to:
  /// **'Search settings'**
  String get settingsSearchHint;

  /// None label shared by settings value readouts and the restore dialog
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get settingsValueNone;

  /// Formatted duration in seconds
  ///
  /// In en, this message translates to:
  /// **'{seconds} s'**
  String settingsDurationSeconds(int seconds);

  /// Duration in minutes shared by settings value readouts and the sleep timer
  ///
  /// In en, this message translates to:
  /// **'{minutes} min'**
  String settingsDurationMinutes(int minutes);

  /// Duration in minutes and seconds shared by settings, session detail, and the waveform scrub delta
  ///
  /// In en, this message translates to:
  /// **'{minutes}m {seconds}s'**
  String settingsDurationMinutesSeconds(int minutes, int seconds);

  /// Group header label for the Look & Feel section of the settings hub
  ///
  /// In en, this message translates to:
  /// **'Look & Feel'**
  String get settingsGroupLookAndFeel;

  /// Group header label for the Data section of the settings hub
  ///
  /// In en, this message translates to:
  /// **'Data'**
  String get settingsGroupData;

  /// Group header label for the App section in the settings hub and app drawer
  ///
  /// In en, this message translates to:
  /// **'App'**
  String get settingsGroupApp;

  /// Group header label for the Filters section on the Library settings page
  ///
  /// In en, this message translates to:
  /// **'Filters'**
  String get settingsGroupFilters;

  /// Group header label for the Maintenance section on the Library settings page
  ///
  /// In en, this message translates to:
  /// **'Maintenance'**
  String get settingsGroupMaintenance;

  /// Snackbar message shown while rescanning the music library
  ///
  /// In en, this message translates to:
  /// **'Scanning library…'**
  String get settingsScanningLibrary;

  /// Dialog title shown after the app detects changes to library files.
  ///
  /// In en, this message translates to:
  /// **'Library files changed'**
  String get libraryChangesTitle;

  /// Counts of new, modified and deleted music files found on startup
  ///
  /// In en, this message translates to:
  /// **'{added} new\n{changed} changed\n{deleted} deleted'**
  String libraryChangesCounts(int added, int changed, int deleted);

  /// Dialog action that keeps the current library state after file changes.
  ///
  /// In en, this message translates to:
  /// **'Keep as is'**
  String get libraryChangesKeep;

  /// Dialog action that rescans the library after file changes.
  ///
  /// In en, this message translates to:
  /// **'Re-scan library'**
  String get libraryChangesRescan;

  /// Title shown above settings search results for a query
  ///
  /// In en, this message translates to:
  /// **'Results for \"{query}\"'**
  String settingsResultsFor(String query);

  /// Empty-state title when settings search finds no matches
  ///
  /// In en, this message translates to:
  /// **'No settings found'**
  String get settingsNoResultsTitle;

  /// Empty-state message when settings search finds no matches
  ///
  /// In en, this message translates to:
  /// **'Nothing matches \"{query}\".'**
  String settingsNoResultsMessage(String query);

  /// Group header label for the Lists & Navigation section of Home settings
  ///
  /// In en, this message translates to:
  /// **'Lists & Navigation'**
  String get homeSettingsGroupLists;

  /// Subtitle for the auto-hide header and bottom dock toggle on scroll
  ///
  /// In en, this message translates to:
  /// **'Header and bottom dock hide on downward scroll, restore on upward scroll'**
  String get homeSettingsAutoHideBarsSubtitle;

  /// Subtitle of the settings row that opens the Home screen sections page
  ///
  /// In en, this message translates to:
  /// **'Add, remove and reorder what Home shows'**
  String get homeSectionsSubtitle;

  /// Heading above the sections Home shows, on the page that arranges them
  ///
  /// In en, this message translates to:
  /// **'On your Home'**
  String get homeSectionsShown;

  /// Heading above the sections that can be added to Home
  ///
  /// In en, this message translates to:
  /// **'Add to Home'**
  String get homeSectionsHidden;

  /// Tooltip of the button that adds a section to Home
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get homeSectionAdd;

  /// What the This week section of Home holds
  ///
  /// In en, this message translates to:
  /// **'Played in the last 7 days'**
  String get homeSectionWeekSubtitle;

  /// What the Earlier section of Home holds
  ///
  /// In en, this message translates to:
  /// **'Played the month before'**
  String get homeSectionEarlierSubtitle;

  /// What the Playlists section of Home holds
  ///
  /// In en, this message translates to:
  /// **'Yours, then automatic ones'**
  String get homeSectionPlaylistsSubtitle;

  /// What the Recent Queues section of Home holds
  ///
  /// In en, this message translates to:
  /// **'Your previous queues'**
  String get homeSectionQueuesSubtitle;

  /// What the Quick Picks section of Home holds
  ///
  /// In en, this message translates to:
  /// **'Songs suggested for you'**
  String get homeSectionQuickPicksSubtitle;

  /// What the Favorites section of Home holds
  ///
  /// In en, this message translates to:
  /// **'Songs you hearted'**
  String get homeSectionFavoritesSubtitle;

  /// What the Artists section of Home holds
  ///
  /// In en, this message translates to:
  /// **'The ones you play most'**
  String get homeSectionArtistsSubtitle;

  /// What the Library section of Home holds, and that it cannot be moved
  ///
  /// In en, this message translates to:
  /// **'Every song. Always last'**
  String get homeSectionLibrarySubtitle;

  /// Line under an automatic playlist in the Playlists strip on Home
  ///
  /// In en, this message translates to:
  /// **'Made for you'**
  String get homeMadeForYou;

  /// Group header label for the Home screen section of Home settings
  ///
  /// In en, this message translates to:
  /// **'Home screen'**
  String get homeSettingsGroupHome;

  /// Group header label for the Transitions section of Playback settings
  ///
  /// In en, this message translates to:
  /// **'Transitions'**
  String get playbackGroupTransitions;

  /// Group header label for the Play / Pause section of Playback settings
  ///
  /// In en, this message translates to:
  /// **'Play / Pause'**
  String get playbackGroupPlayPause;

  /// Group header label for the Audio section of Playback settings
  ///
  /// In en, this message translates to:
  /// **'Audio'**
  String get playbackGroupAudio;

  /// Title for the gap slider when fade mode is active and gap is disabled
  ///
  /// In en, this message translates to:
  /// **'Gap / Delay (off)'**
  String get playbackGapOff;

  /// Title for the fade-out slider when gap mode is active and fade is disabled
  ///
  /// In en, this message translates to:
  /// **'Fade Out (off)'**
  String get playbackFadeOutOff;

  /// Title for the fade-in slider when gap mode is active and fade is disabled
  ///
  /// In en, this message translates to:
  /// **'Fade In (off)'**
  String get playbackFadeInOff;

  /// Value label in seconds for playback gap and fade sliders
  ///
  /// In en, this message translates to:
  /// **'{seconds}s'**
  String playbackSecondsValue(String seconds);

  /// Value label for a fade duration of one second or more
  ///
  /// In en, this message translates to:
  /// **'1.0 s'**
  String get playbackValueOneSecond;

  /// Value label in milliseconds for sub-second fade durations
  ///
  /// In en, this message translates to:
  /// **'{milliseconds} ms'**
  String playbackValueMilliseconds(int milliseconds);

  /// Chip label for the current filename token in the bulk rename format builder
  ///
  /// In en, this message translates to:
  /// **'Current name'**
  String get bulkRenameTokenCurrentName;

  /// Chip label for the track number token in the bulk rename format builder
  ///
  /// In en, this message translates to:
  /// **'Number'**
  String get bulkRenameTokenNumber;

  /// Chip label for the year token in the bulk rename format builder
  ///
  /// In en, this message translates to:
  /// **'Year'**
  String get bulkRenameTokenYear;

  /// Error message when library analysis fails during bulk rename
  ///
  /// In en, this message translates to:
  /// **'Could not analyze the library: {error}'**
  String bulkRenameAnalyzeError(String error);

  /// Button title showing the number of songs to rename
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Rename 1 song} other{Rename {count} songs}}'**
  String bulkRenameRenameCount(int count);

  /// Confirmation body for a bulk rename
  ///
  /// In en, this message translates to:
  /// **'Files are renamed in place. Play stats, playlists and cached artwork move across with them, and the database is kept in step as each file lands.'**
  String get bulkRenameConfirmMessage;

  /// Snackbar shown when no songs remain to rename
  ///
  /// In en, this message translates to:
  /// **'Nothing left to rename'**
  String get bulkRenameNothingLeft;

  /// Phase label while bulk rename is starting
  ///
  /// In en, this message translates to:
  /// **'Starting'**
  String get bulkRenamePhaseStarting;

  /// App bar title for the Bulk Rename screen
  ///
  /// In en, this message translates to:
  /// **'Bulk Rename'**
  String get bulkRenameTitle;

  /// Format preset option using artist and title
  ///
  /// In en, this message translates to:
  /// **'Artist - Title'**
  String get bulkRenameFormatArtistTitle;

  /// Format preset option using artist, album, and title
  ///
  /// In en, this message translates to:
  /// **'Artist - Album - Title'**
  String get bulkRenameFormatArtistAlbumTitle;

  /// Subtitle for the custom format option
  ///
  /// In en, this message translates to:
  /// **'Your own arrangement'**
  String get bulkRenameCustomSubtitle;

  /// Section header for format presets in bulk rename
  ///
  /// In en, this message translates to:
  /// **'FORMAT'**
  String get bulkRenameSectionFormat;

  /// Section header for arranging rename tokens
  ///
  /// In en, this message translates to:
  /// **'ARRANGE'**
  String get bulkRenameSectionArrange;

  /// Section header for the rename preview list
  ///
  /// In en, this message translates to:
  /// **'PREVIEW'**
  String get bulkRenameSectionPreview;

  /// Placeholder shown when no tokens are added in the arrange section
  ///
  /// In en, this message translates to:
  /// **'Add a field below to start building a name.'**
  String get bulkRenameEmptySegments;

  /// Hint text for the literal text input in bulk rename
  ///
  /// In en, this message translates to:
  /// **'Text, e.g. \" - \"'**
  String get bulkRenameLiteralHint;

  /// Chip label for a literal text token
  ///
  /// In en, this message translates to:
  /// **'Text'**
  String get bulkRenameTextChip;

  /// Status text while analyzing the library for bulk rename
  ///
  /// In en, this message translates to:
  /// **'Analyzing library'**
  String get bulkRenameAnalyzing;

  /// Count of songs to rename in the preview
  ///
  /// In en, this message translates to:
  /// **'{count} to rename'**
  String bulkRenameCountToRename(int count);

  /// Count of skipped songs in the preview
  ///
  /// In en, this message translates to:
  /// **'{count} skipped'**
  String bulkRenameSkippedCount(int count);

  /// Overflow indicator for hidden preview items
  ///
  /// In en, this message translates to:
  /// **'and {count} more'**
  String bulkRenameAndMore(int count);

  /// Progress text while checking candidate names
  ///
  /// In en, this message translates to:
  /// **'Checking names — {done} of {total}'**
  String bulkRenameChecking(int done, int total);

  /// Button label to stop the rename operation
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get bulkRenameStop;

  /// Status text while the rename operation is stopping
  ///
  /// In en, this message translates to:
  /// **'Stopping...'**
  String get bulkRenameStopping;

  /// Status text while finalizing the rename operation
  ///
  /// In en, this message translates to:
  /// **'Please wait'**
  String get bulkRenamePleaseWait;

  /// Progress count of completed songs out of total
  ///
  /// In en, this message translates to:
  /// **'{done} of {total}'**
  String bulkRenameProgressCount(int done, int total);

  /// Completion message when rename is stopped early
  ///
  /// In en, this message translates to:
  /// **'Stopped after {count} songs. Their stats and cached artwork moved across; the rest were left alone.'**
  String bulkRenameStopped(int count);

  /// Completion message when stopped early with failures
  ///
  /// In en, this message translates to:
  /// **'Stopped after {count} songs, {failed} could not be renamed.'**
  String bulkRenameStoppedFailed(int count, int failed);

  /// Completion message when rename finishes successfully
  ///
  /// In en, this message translates to:
  /// **'Renamed {count} songs. Stats and cached artwork moved across.'**
  String bulkRenameCompleted(int count);

  /// Completion message when rename finishes with failures
  ///
  /// In en, this message translates to:
  /// **'Renamed {count} songs, {failed} could not be renamed.'**
  String bulkRenameCompletedFailed(int count, int failed);

  /// Dialog title shown when rename finishes
  ///
  /// In en, this message translates to:
  /// **'Rename finished'**
  String get bulkRenameFinishedTitle;

  /// Skip reason: no title text remains after cleanup
  ///
  /// In en, this message translates to:
  /// **'No title text left after cleanup'**
  String get bulkRenameSkipNoTitleText;

  /// Skip reason: song is already named this way
  ///
  /// In en, this message translates to:
  /// **'Already named this'**
  String get bulkRenameSkipAlreadyNamed;

  /// Skip reason: same name as another file in the folder
  ///
  /// In en, this message translates to:
  /// **'Same name as \"{filename}\" in this folder'**
  String bulkRenameSkipSameNameAs(String filename);

  /// Skip reason: another selected song already uses that name
  ///
  /// In en, this message translates to:
  /// **'Another selected song has that name'**
  String get bulkRenameSkipAnotherSelected;

  /// Skip reason: a file with that name already exists
  ///
  /// In en, this message translates to:
  /// **'A file with that name is already here'**
  String get bulkRenameSkipFileExists;

  /// Snackbar shown after resetting shuffle settings to defaults
  ///
  /// In en, this message translates to:
  /// **'Settings reset to defaults'**
  String get shuffleResetDone;

  /// Reset label shared by shuffle settings and quick actions settings
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get shuffleReset;

  /// Group header label for the Display & Timing section of Lyrics settings
  ///
  /// In en, this message translates to:
  /// **'Display & Timing'**
  String get lyricsGroupDisplayTiming;

  /// Simulate Word Sync title shared by the lyrics settings toggle and the settings search entry
  ///
  /// In en, this message translates to:
  /// **'Simulate Word Sync'**
  String get lyricsSimulateWordSyncTitle;

  /// Simulate Word Sync subtitle shared by the lyrics settings toggle and the settings search entry
  ///
  /// In en, this message translates to:
  /// **'Generate word-level timing from line-synced lyrics using prosodic estimation'**
  String get lyricsSimulateWordSyncSubtitle;

  /// Lyrics and Queue Sidebar title shared by the lyrics settings toggle and the settings search entry
  ///
  /// In en, this message translates to:
  /// **'Lyrics & Queue Sidebar'**
  String get lyricsDesktopSidebarTitle;

  /// Lyrics and Queue Sidebar subtitle shared by the lyrics settings toggle and the settings search entry
  ///
  /// In en, this message translates to:
  /// **'Show the hover expand handle to reopen the lyrics and queue sidebar once hidden'**
  String get lyricsDesktopSidebarSubtitle;

  /// Keep Screen Awake on Lyrics title shared by the lyrics settings toggle and the settings search entry
  ///
  /// In en, this message translates to:
  /// **'Keep Screen Awake on Lyrics'**
  String get lyricsKeepScreenAwakeTitle;

  /// Keep Screen Awake on Lyrics subtitle shared by the lyrics settings toggle and the settings search entry
  ///
  /// In en, this message translates to:
  /// **'Prevent sleep while the lyrics pane is open'**
  String get lyricsKeepScreenAwakeSubtitle;

  /// Group header label for the Translation section of Lyrics settings
  ///
  /// In en, this message translates to:
  /// **'Translation'**
  String get lyricsGroupTranslation;

  /// Auto-Translate Lyrics title shared by the lyrics settings toggle and the settings search entry
  ///
  /// In en, this message translates to:
  /// **'Auto-Translate Lyrics'**
  String get lyricsAutoTranslateTitle;

  /// Auto-Translate Lyrics subtitle shared by the lyrics settings toggle and the settings search entry
  ///
  /// In en, this message translates to:
  /// **'Automatically translate lyrics using selected target language'**
  String get lyricsAutoTranslateSubtitle;

  /// Target Language title shared by the lyrics settings row and the settings search entry
  ///
  /// In en, this message translates to:
  /// **'Target Language'**
  String get lyricsTargetLanguageTitle;

  /// Translation Display title shared by the lyrics settings row and the settings search entry
  ///
  /// In en, this message translates to:
  /// **'Translation Display'**
  String get lyricsTranslationDisplayTitle;

  /// Subtitle option to replace base lyrics with translation
  ///
  /// In en, this message translates to:
  /// **'Replace base lyrics'**
  String get lyricsTranslationModeReplaceSubtitle;

  /// Subtitle of the lyrics translation display row when subtext mode is active
  ///
  /// In en, this message translates to:
  /// **'Show subtext below lyrics'**
  String get lyricsTranslationModeSubtextSubtitle;

  /// Translation display mode: translation shown under each line
  ///
  /// In en, this message translates to:
  /// **'Subtext below'**
  String get lyricsModeSubtext;

  /// Translation display mode: translation replaces the original line
  ///
  /// In en, this message translates to:
  /// **'Replace base'**
  String get lyricsModeReplace;

  /// Title of the lyrics translation sheet and tooltip for the translate button
  ///
  /// In en, this message translates to:
  /// **'Translate lyrics'**
  String get lyricsTranslateTitle;

  /// Label for the translation display mode selector in the lyrics translation sheet
  ///
  /// In en, this message translates to:
  /// **'Display mode'**
  String get lyricsDisplayMode;

  /// Subtitle for the subtext translation display mode tile
  ///
  /// In en, this message translates to:
  /// **'Show translation under lyrics'**
  String get lyricsModeSubtextDescription;

  /// Subtitle for the replace translation display mode tile
  ///
  /// In en, this message translates to:
  /// **'Replace original lyrics entirely'**
  String get lyricsModeReplaceDescription;

  /// Title of the auto-translate all songs toggle in the lyrics translation sheet
  ///
  /// In en, this message translates to:
  /// **'Auto-translate all songs'**
  String get lyricsAutoTranslateAllTitle;

  /// Subtitle of the auto-translate all songs toggle
  ///
  /// In en, this message translates to:
  /// **'Automatically translate lyrics using selected language'**
  String get lyricsAutoTranslateAllSubtitle;

  /// Label above the target language picker in the lyrics translation sheet
  ///
  /// In en, this message translates to:
  /// **'Target language'**
  String get lyricsTargetLanguageLabel;

  /// Placeholder hint for the language search field in the lyrics translation sheet
  ///
  /// In en, this message translates to:
  /// **'Search language...'**
  String get lyricsSearchLanguageHint;

  /// Label for the button that clears the cached translation
  ///
  /// In en, this message translates to:
  /// **'Clear cache'**
  String get lyricsClearCache;

  /// Label for the button that translates lyrics immediately
  ///
  /// In en, this message translates to:
  /// **'Translate now'**
  String get lyricsTranslateNow;

  /// Title of the lyrics search sheet for finding lyrics online
  ///
  /// In en, this message translates to:
  /// **'Find lyrics'**
  String get lyricsFindTitle;

  /// Message shown when an online lyrics search returns no results
  ///
  /// In en, this message translates to:
  /// **'No lyrics found. Try a different title or artist, or check your connection.'**
  String get lyricsNoResults;

  /// Message shown when the online lyrics search itself failed, rather than finding nothing
  ///
  /// In en, this message translates to:
  /// **'Lyrics search failed: {error}'**
  String lyricsSearchFailed(String error);

  /// Warning shown when applying an instrumental lyrics result
  ///
  /// In en, this message translates to:
  /// **'Marked as instrumental. Applying this clears any lyrics stored on the file.'**
  String get lyricsInstrumentalWarning;

  /// Section title above lyric files found on disk in the lyrics search sheet
  ///
  /// In en, this message translates to:
  /// **'On this device'**
  String get lyricsLocalFileSection;

  /// Snackbar when a lyric file on disk cannot be read
  ///
  /// In en, this message translates to:
  /// **'This lyrics file could not be read.'**
  String get lyricsFileUnreadable;

  /// Label for the apply button in the lyrics search preview dialog
  ///
  /// In en, this message translates to:
  /// **'APPLY'**
  String get lyricsApplyUpper;

  /// Section title above the lyrics found online
  ///
  /// In en, this message translates to:
  /// **'Online'**
  String get lyricsOnlineSection;

  /// Shown next to the online section title while the search runs
  ///
  /// In en, this message translates to:
  /// **'Searching'**
  String get lyricsSearching;

  /// How many lyrics the online search found
  ///
  /// In en, this message translates to:
  /// **'{count} found'**
  String lyricsFoundCount(int count);

  /// Tooltip of the button that opens the title and artist fields of the lyrics search
  ///
  /// In en, this message translates to:
  /// **'Change search'**
  String get lyricsChangeSearch;

  /// How many lines of text some lyrics have
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 line} other{{count} lines}}'**
  String lyricsLineCount(int count);

  /// Shown for online lyrics that name neither an artist nor an album
  ///
  /// In en, this message translates to:
  /// **'No album'**
  String get lyricsNoAlbum;

  /// Shown for lyrics that do not say how long their song is
  ///
  /// In en, this message translates to:
  /// **'No length given'**
  String get lyricsNoLength;

  /// The lyrics are as long as the song
  ///
  /// In en, this message translates to:
  /// **'Fits'**
  String get lyricsFits;

  /// The lyrics are for a shorter version of the song. The amount is lyricsSeconds or lyricsMinutes
  ///
  /// In en, this message translates to:
  /// **'{amount} short'**
  String lyricsShort(String amount);

  /// The lyrics are for a longer version of the song. The amount is lyricsSeconds or lyricsMinutes
  ///
  /// In en, this message translates to:
  /// **'{amount} long'**
  String lyricsLong(String amount);

  /// A short amount of time in seconds, used inside lyricsShort and lyricsLong
  ///
  /// In en, this message translates to:
  /// **'{count} s'**
  String lyricsSeconds(int count);

  /// An amount of time in minutes, used inside lyricsShort and lyricsLong
  ///
  /// In en, this message translates to:
  /// **'{count} min'**
  String lyricsMinutes(int count);

  /// Tag on lyrics that follow the song word by word
  ///
  /// In en, this message translates to:
  /// **'Word'**
  String get lyricsTagWord;

  /// Tag on lyrics that follow the song line by line
  ///
  /// In en, this message translates to:
  /// **'Line'**
  String get lyricsTagLine;

  /// Tag on lyrics without timing
  ///
  /// In en, this message translates to:
  /// **'Plain'**
  String get lyricsTagPlain;

  /// Tag on a search result that marks the song as instrumental
  ///
  /// In en, this message translates to:
  /// **'No words'**
  String get lyricsTagInstrumental;

  /// Lyrics saved snackbar shared by the lyrics pane and the metadata editor
  ///
  /// In en, this message translates to:
  /// **'Lyrics saved'**
  String get lyricsSaved;

  /// Snackbar shown when saving lyrics fails
  ///
  /// In en, this message translates to:
  /// **'Could not save lyrics: {error}'**
  String lyricsSaveError(Object error);

  /// Snackbar shown after clearing a cached translation
  ///
  /// In en, this message translates to:
  /// **'Cached translation cleared'**
  String get lyricsTranslationCleared;

  /// Snackbar shown when lyrics are already in the target language
  ///
  /// In en, this message translates to:
  /// **'Lyrics are already in target language'**
  String get lyricsAlreadyTranslated;

  /// Snackbar shown after successful translation
  ///
  /// In en, this message translates to:
  /// **'Lyrics translated'**
  String get lyricsTranslated;

  /// Snackbar shown when translation fails
  ///
  /// In en, this message translates to:
  /// **'Could not translate lyrics'**
  String get lyricsTranslateError;

  /// Snackbar shown when the user asks to translate lyrics while offline or the translation service is unreachable
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t reach the translation service. Check your connection.'**
  String get lyricsTranslateOffline;

  /// Snackbar shown with error details when translation fails
  ///
  /// In en, this message translates to:
  /// **'Translation failed: {error}'**
  String lyricsTranslationFailed(Object error);

  /// Tooltip for hiding the lyric timing controls
  ///
  /// In en, this message translates to:
  /// **'Hide lyric timing'**
  String get lyricsHideTimingTooltip;

  /// Tooltip for adjusting lyric timing offset
  ///
  /// In en, this message translates to:
  /// **'Adjust lyric timing — hold for precision controls'**
  String get lyricsAdjustTimingTooltip;

  /// Tooltip and label to open the online lyrics finder
  ///
  /// In en, this message translates to:
  /// **'Find lyrics online'**
  String get lyricsFindOnline;

  /// Empty state title when a track has no lyrics
  ///
  /// In en, this message translates to:
  /// **'No lyrics'**
  String get lyricsEmptyTitle;

  /// Empty state subtitle when a track has no lyrics
  ///
  /// In en, this message translates to:
  /// **'This track has no embedded lyrics.'**
  String get lyricsEmptySubtitle;

  /// Display name for Spanish in the lyrics translation language picker
  ///
  /// In en, this message translates to:
  /// **'Spanish'**
  String get languageSpanish;

  /// Display name for English in the lyrics translation language picker
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get languageEnglish;

  /// Display name for French in the lyrics translation language picker
  ///
  /// In en, this message translates to:
  /// **'French'**
  String get languageFrench;

  /// Display name for German in the lyrics translation language picker
  ///
  /// In en, this message translates to:
  /// **'German'**
  String get languageGerman;

  /// Display name for Italian in the lyrics translation language picker
  ///
  /// In en, this message translates to:
  /// **'Italian'**
  String get languageItalian;

  /// Display name for Japanese in the lyrics translation language picker
  ///
  /// In en, this message translates to:
  /// **'Japanese'**
  String get languageJapanese;

  /// Display name for Chinese in the lyrics translation language picker
  ///
  /// In en, this message translates to:
  /// **'Chinese'**
  String get languageChinese;

  /// Display name for Korean in the lyrics translation language picker
  ///
  /// In en, this message translates to:
  /// **'Korean'**
  String get languageKorean;

  /// Display name for Portuguese in the lyrics translation language picker
  ///
  /// In en, this message translates to:
  /// **'Portuguese'**
  String get languagePortuguese;

  /// Display name for Russian in the lyrics translation language picker
  ///
  /// In en, this message translates to:
  /// **'Russian'**
  String get languageRussian;

  /// Display name for Hindi in the lyrics translation language picker
  ///
  /// In en, this message translates to:
  /// **'Hindi'**
  String get languageHindi;

  /// Display name for Arabic in the lyrics translation language picker
  ///
  /// In en, this message translates to:
  /// **'Arabic'**
  String get languageArabic;

  /// Display name for Dutch in the lyrics translation language picker
  ///
  /// In en, this message translates to:
  /// **'Dutch'**
  String get languageDutch;

  /// Display name for Polish in the lyrics translation language picker
  ///
  /// In en, this message translates to:
  /// **'Polish'**
  String get languagePolish;

  /// Display name for Turkish in the lyrics translation language picker
  ///
  /// In en, this message translates to:
  /// **'Turkish'**
  String get languageTurkish;

  /// Display name for Vietnamese in the lyrics translation language picker
  ///
  /// In en, this message translates to:
  /// **'Vietnamese'**
  String get languageVietnamese;

  /// Display name for Ukrainian in the lyrics translation language picker
  ///
  /// In en, this message translates to:
  /// **'Ukrainian'**
  String get languageUkrainian;

  /// Display name for Swedish in the lyrics translation language picker
  ///
  /// In en, this message translates to:
  /// **'Swedish'**
  String get languageSwedish;

  /// Display name for Indonesian in the lyrics translation language picker
  ///
  /// In en, this message translates to:
  /// **'Indonesian'**
  String get languageIndonesian;

  /// Display name for Thai in the lyrics translation language picker
  ///
  /// In en, this message translates to:
  /// **'Thai'**
  String get languageThai;

  /// Display name for Czech in the lyrics translation language picker
  ///
  /// In en, this message translates to:
  /// **'Czech'**
  String get languageCzech;

  /// Display name for Greek in the lyrics translation language picker
  ///
  /// In en, this message translates to:
  /// **'Greek'**
  String get languageGreek;

  /// Display name for Hungarian in the lyrics translation language picker
  ///
  /// In en, this message translates to:
  /// **'Hungarian'**
  String get languageHungarian;

  /// Display name for Romanian in the lyrics translation language picker
  ///
  /// In en, this message translates to:
  /// **'Romanian'**
  String get languageRomanian;

  /// Display name for Danish in the lyrics translation language picker
  ///
  /// In en, this message translates to:
  /// **'Danish'**
  String get languageDanish;

  /// Display name for Finnish in the lyrics translation language picker
  ///
  /// In en, this message translates to:
  /// **'Finnish'**
  String get languageFinnish;

  /// Display name for Norwegian in the lyrics translation language picker
  ///
  /// In en, this message translates to:
  /// **'Norwegian'**
  String get languageNorwegian;

  /// Title of the song selection screen used for merging or selecting
  ///
  /// In en, this message translates to:
  /// **'Select Songs'**
  String get selectSongsTitle;

  /// Heading of the merge explanation card
  ///
  /// In en, this message translates to:
  /// **'What is merging?'**
  String get selectSongsWhatIsMerging;

  /// Explanation text describing merged songs
  ///
  /// In en, this message translates to:
  /// **'Merged songs are different versions of the same song:'**
  String get selectSongsMergedExplanation;

  /// Bullet: merged groups can include different versions
  ///
  /// In en, this message translates to:
  /// **'Like remixes, live versions, or different quality versions'**
  String get selectSongsBulletVersions;

  /// Bullet: favorites and suggest-less stay per song
  ///
  /// In en, this message translates to:
  /// **'Favorites and \"suggest less\" are independent per song'**
  String get selectSongsBulletFavorites;

  /// Bullet: play counts and stats remain unchanged
  ///
  /// In en, this message translates to:
  /// **'Your play counts and stats remain unchanged'**
  String get selectSongsBulletStats;

  /// Bullet: priority song is preferred during shuffle
  ///
  /// In en, this message translates to:
  /// **'Select a priority song (⭐) to prioritize it during shuffle'**
  String get selectSongsBulletPriority;

  /// Placeholder hint for the song search field
  ///
  /// In en, this message translates to:
  /// **'Search songs...'**
  String get selectSongsSearchHint;

  /// Label showing number of selected songs
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 selected} other{{count} selected}}'**
  String selectSongsSelectedCount(int count);

  /// Status label shown when enough songs are selected to merge
  ///
  /// In en, this message translates to:
  /// **'Ready to merge'**
  String get selectSongsReadyToMerge;

  /// Tooltip for the priority song indicator
  ///
  /// In en, this message translates to:
  /// **'Priority song'**
  String get selectSongsPrioritySongTooltip;

  /// Tooltip to set a song as priority
  ///
  /// In en, this message translates to:
  /// **'Set as priority'**
  String get selectSongsSetPriorityTooltip;

  /// Badge shown on the priority song in a merge group
  ///
  /// In en, this message translates to:
  /// **'PRIORITY'**
  String get selectSongsPriorityBadge;

  /// Hint shown when fewer than the minimum songs are selected
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Select at least 1 song} other{Select at least {count} songs}}'**
  String selectSongsMinSelection(int count);

  /// Button label to merge selected songs
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Merge 1 Song} other{Merge {count} Songs}}'**
  String selectSongsMergeAction(int count);

  /// Button label to confirm song selection
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Select 1 Song} other{Select {count} Songs}}'**
  String selectSongsSelectAction(int count);

  /// Music folder added snackbar shared by folder management and setup
  ///
  /// In en, this message translates to:
  /// **'Music folder added'**
  String get foldersAddedSnack;

  /// Music folder removed snackbar shared by folder management and setup
  ///
  /// In en, this message translates to:
  /// **'Music folder removed'**
  String get foldersRemovedSnack;

  /// Subtitle explaining the music folders list
  ///
  /// In en, this message translates to:
  /// **'Select folders containing your music files'**
  String get foldersSubtitle;

  /// Empty state message prompting to add a folder
  ///
  /// In en, this message translates to:
  /// **'Add a folder to build your library.'**
  String get foldersEmptyMessage;

  /// Label for the add folder button
  ///
  /// In en, this message translates to:
  /// **'Add Folder'**
  String get foldersAddButton;

  /// Section title for the optional lyrics folders list
  ///
  /// In en, this message translates to:
  /// **'Lyrics folders (optional)'**
  String get foldersLyricsTitle;

  /// Explains what the optional lyrics folders are used for
  ///
  /// In en, this message translates to:
  /// **'Searched for .lrc and .ttml files named after a song. Lyrics next to your music are always found.'**
  String get foldersLyricsSubtitle;

  /// Shown when the optional lyrics folder list is empty
  ///
  /// In en, this message translates to:
  /// **'No lyrics folder added'**
  String get foldersLyricsEmptyTitle;

  /// Label for adding an optional lyrics folder
  ///
  /// In en, this message translates to:
  /// **'Add lyrics folder'**
  String get foldersLyricsAddButton;

  /// Snackbar after adding a lyrics folder
  ///
  /// In en, this message translates to:
  /// **'Lyrics folder added'**
  String get foldersLyricsAddedSnack;

  /// Snackbar after removing a lyrics folder
  ///
  /// In en, this message translates to:
  /// **'Lyrics folder removed'**
  String get foldersLyricsRemovedSnack;

  /// Status title on the music folders screen when all files access is on
  ///
  /// In en, this message translates to:
  /// **'All files access granted'**
  String get foldersAllFilesGrantedTitle;

  /// Status subtitle when all files access is on
  ///
  /// In en, this message translates to:
  /// **'wispie can read music in every folder you add.'**
  String get foldersAllFilesGrantedSubtitle;

  /// Warning title on the music folders screen when all files access is missing
  ///
  /// In en, this message translates to:
  /// **'All files access is off'**
  String get foldersAllFilesMissingTitle;

  /// Warning subtitle asking the user to allow all files access
  ///
  /// In en, this message translates to:
  /// **'Allow it so wispie can find music in folders outside the default media library.'**
  String get foldersAllFilesMissingSubtitle;

  /// Button that requests all files access on the music folders screen
  ///
  /// In en, this message translates to:
  /// **'Allow all files access'**
  String get foldersAllFilesAllowButton;

  /// Shortcut label for internal storage in the folder picker
  ///
  /// In en, this message translates to:
  /// **'Internal Storage'**
  String get foldersShortcutInternalStorage;

  /// Shortcut label for the Music folder
  ///
  /// In en, this message translates to:
  /// **'Music'**
  String get foldersShortcutMusic;

  /// Download label shared by the folder picker shortcut and the update dialog button
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get foldersShortcutDownload;

  /// Shortcut label for the storage root
  ///
  /// In en, this message translates to:
  /// **'Storage Root'**
  String get foldersShortcutStorageRoot;

  /// Shortcut label for the Downloads folder
  ///
  /// In en, this message translates to:
  /// **'Downloads'**
  String get foldersShortcutDownloads;

  /// Shortcut label for the Documents folder
  ///
  /// In en, this message translates to:
  /// **'Documents'**
  String get foldersShortcutDocuments;

  /// Error shown when a selected folder does not exist
  ///
  /// In en, this message translates to:
  /// **'Folder does not exist'**
  String get foldersDoesNotExist;

  /// Error shown when reading a folder fails due to permissions
  ///
  /// In en, this message translates to:
  /// **'Permission denied or error reading folder'**
  String get foldersPermissionError;

  /// Title of the new folder creation dialog
  ///
  /// In en, this message translates to:
  /// **'New Folder'**
  String get foldersNewFolderTitle;

  /// Label for the folder name input field
  ///
  /// In en, this message translates to:
  /// **'Folder Name'**
  String get foldersFolderNameLabel;

  /// Placeholder hint for the folder name input
  ///
  /// In en, this message translates to:
  /// **'Enter folder name'**
  String get foldersFolderNameHint;

  /// Snackbar shown when creating a folder fails
  ///
  /// In en, this message translates to:
  /// **'Error creating folder: {error}'**
  String foldersCreateError(String error);

  /// Row label to navigate to the parent folder
  ///
  /// In en, this message translates to:
  /// **'.. (Go up)'**
  String get foldersGoUp;

  /// Row label to go back in the folder picker
  ///
  /// In en, this message translates to:
  /// **'.. (Go back)'**
  String get foldersGoBack;

  /// Message shown when a folder has no subfolders
  ///
  /// In en, this message translates to:
  /// **'No subfolders found.\nSelect this folder if it contains your music.'**
  String get foldersNoSubfolders;

  /// Button label to select the currently browsed folder in the folder picker
  ///
  /// In en, this message translates to:
  /// **'Select This Folder'**
  String get foldersSelectThisFolder;

  /// Title of the folder picker dialog for choosing a destination folder
  ///
  /// In en, this message translates to:
  /// **'Select Destination Folder'**
  String get foldersSelectDestination;

  /// Message shown when the browsed folder has no subfolders
  ///
  /// In en, this message translates to:
  /// **'Empty folder. You can select it below.'**
  String get foldersEmptyFolder;

  /// Label showing the currently selected folder path in the folder picker
  ///
  /// In en, this message translates to:
  /// **'Selected: {name}'**
  String foldersSelected(String name);

  /// Label for the root (top-level) folder in the folder picker
  ///
  /// In en, this message translates to:
  /// **'Root'**
  String get foldersRoot;

  /// Action label to move a folder to another location
  ///
  /// In en, this message translates to:
  /// **'Move Folder'**
  String get foldersMoveFolder;

  /// Snackbar shown after a folder is moved successfully
  ///
  /// In en, this message translates to:
  /// **'Moved {name} to {path}'**
  String foldersMovedTo(String name, String path);

  /// Snackbar shown when moving a folder fails
  ///
  /// In en, this message translates to:
  /// **'Error moving folder: {error}'**
  String foldersMoveError(String error);

  /// Playlists label shared by the screen, app drawer, and sync category toggle
  ///
  /// In en, this message translates to:
  /// **'Playlists'**
  String get playlistsTitle;

  /// Hint text in the playlists search field
  ///
  /// In en, this message translates to:
  /// **'Search playlists...'**
  String get playlistsSearchHint;

  /// Action label to create a new playlist
  ///
  /// In en, this message translates to:
  /// **'Create Playlist'**
  String get playlistsCreate;

  /// Message shown when playlist search has no matches
  ///
  /// In en, this message translates to:
  /// **'No matching playlists found'**
  String get playlistsNoMatches;

  /// Label showing the date a playlist was created
  ///
  /// In en, this message translates to:
  /// **'Created {date}'**
  String playlistsCreatedOn(String date);

  /// Relative creation date label for a playlist created today
  ///
  /// In en, this message translates to:
  /// **'today'**
  String get playlistsCreatedToday;

  /// Relative creation date label for a playlist created yesterday
  ///
  /// In en, this message translates to:
  /// **'yesterday'**
  String get playlistsCreatedYesterday;

  /// Relative creation date label for a playlist created days ago
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 day ago} other{{count} days ago}}'**
  String playlistsDaysAgo(int count);

  /// Relative creation date label for a playlist created weeks ago
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 week ago} other{{count} weeks ago}}'**
  String playlistsWeeksAgo(int count);

  /// Empty-state title when the user has no playlists
  ///
  /// In en, this message translates to:
  /// **'No playlists yet'**
  String get playlistsEmptyTitle;

  /// Empty-state message prompting to create a first playlist
  ///
  /// In en, this message translates to:
  /// **'Create your first playlist to get started'**
  String get playlistsEmptyMessage;

  /// Hint text for the playlist name input field
  ///
  /// In en, this message translates to:
  /// **'Enter playlist name'**
  String get playlistsNameHint;

  /// Listening label shared by the stats screen, insights rows, app drawer, and the settings group header
  ///
  /// In en, this message translates to:
  /// **'Listening'**
  String get statsTitle;

  /// Empty-state title shown when stats fail to load
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load your stats'**
  String get statsLoadErrorTitle;

  /// Loading message while reading listening history
  ///
  /// In en, this message translates to:
  /// **'Reading your listening history'**
  String get statsReadingHistory;

  /// Empty-state title when there is no listening history
  ///
  /// In en, this message translates to:
  /// **'No listening history yet'**
  String get statsEmptyTitle;

  /// Empty-state message prompting the user to play something
  ///
  /// In en, this message translates to:
  /// **'Play something and your listening habits will show up here.'**
  String get statsEmptyMessage;

  /// Section header for the taste and ratio metrics
  ///
  /// In en, this message translates to:
  /// **'Taste'**
  String get statsSectionTaste;

  /// Card title for the listening-by-hour histogram
  ///
  /// In en, this message translates to:
  /// **'Hour by hour'**
  String get statsByHour;

  /// Card title for the listening-by-weekday histogram
  ///
  /// In en, this message translates to:
  /// **'Days of the week'**
  String get statsByWeekday;

  /// Readout shown when no listening is recorded for a bucket
  ///
  /// In en, this message translates to:
  /// **'No listening recorded'**
  String get statsNoListening;

  /// Averages for one active day: time heard and plays inside it
  ///
  /// In en, this message translates to:
  /// **'{time}, {plays}'**
  String statsDayTotals(String time, String plays);

  /// Label for the share of library tracks ever played
  ///
  /// In en, this message translates to:
  /// **'Library explored'**
  String get statsLibraryExplored;

  /// Label for the share of plays that were of favourited tracks
  ///
  /// In en, this message translates to:
  /// **'Plays that were favourites'**
  String get statsPlaysFavourites;

  /// Label for the share of plays that were skipped
  ///
  /// In en, this message translates to:
  /// **'Plays skipped'**
  String get statsPlaysSkipped;

  /// Label for the average length of one play
  ///
  /// In en, this message translates to:
  /// **'Average play'**
  String get statsAvgPlay;

  /// Label for total listening time on an active day
  ///
  /// In en, this message translates to:
  /// **'On a day with music'**
  String get statsOnActiveDay;

  /// Label for the date of the first recorded listen
  ///
  /// In en, this message translates to:
  /// **'First listen'**
  String get statsFirstListen;

  /// Label combining a share percentage with a total count
  ///
  /// In en, this message translates to:
  /// **'{share} of {count}'**
  String statsShareOf(String share, String count);

  /// Section label for the most-played artists list
  ///
  /// In en, this message translates to:
  /// **'Artists'**
  String get statsTopArtists;

  /// Section label for the most-played albums list
  ///
  /// In en, this message translates to:
  /// **'Albums'**
  String get statsTopAlbums;

  /// Section label for the most-played tracks list
  ///
  /// In en, this message translates to:
  /// **'Songs'**
  String get statsTopTracks;

  /// Section header on the stats screen for the profile Smart Shuffle has learned from listening history
  ///
  /// In en, this message translates to:
  /// **'What Smart Shuffle knows'**
  String get statsSectionTasteProfile;

  /// Note under the Smart Shuffle profile header explaining it ignores the stats range chips
  ///
  /// In en, this message translates to:
  /// **'Learned from all your listening, whatever range is selected above.'**
  String get statsTasteProfileNote;

  /// Shown in the Smart Shuffle profile section when the taste model has nothing to show yet
  ///
  /// In en, this message translates to:
  /// **'Smart Shuffle is still learning. Play a few songs and your profile appears here.'**
  String get statsTasteLearning;

  /// List label for the artists Smart Shuffle weighs most
  ///
  /// In en, this message translates to:
  /// **'Shuffle favours'**
  String get statsTasteArtists;

  /// List label for songs the listener is skipping less and finishing more lately
  ///
  /// In en, this message translates to:
  /// **'Growing on you'**
  String get statsTasteRising;

  /// List label for songs the listener has started skipping lately
  ///
  /// In en, this message translates to:
  /// **'Wearing off'**
  String get statsTasteCooling;

  /// List label for songs the listener chose on purpose (search, play next, tapped) and kept listening to
  ///
  /// In en, this message translates to:
  /// **'Your own picks'**
  String get statsTastePicks;

  /// List label for the genres Smart Shuffle weighs most
  ///
  /// In en, this message translates to:
  /// **'Genres'**
  String get statsTasteGenres;

  /// Subtitle on an artist in the Smart Shuffle profile whose plays are increasing lately
  ///
  /// In en, this message translates to:
  /// **'Rising'**
  String get statsTasteTrendRising;

  /// Subtitle on an artist in the Smart Shuffle profile whose plays are decreasing lately
  ///
  /// In en, this message translates to:
  /// **'Cooling off'**
  String get statsTasteTrendCooling;

  /// Subtitle on an artist the listener plays mostly between midnight and 6 am
  ///
  /// In en, this message translates to:
  /// **'Mostly at night'**
  String get statsTastePeakNight;

  /// Subtitle on an artist the listener plays mostly between 6 am and noon
  ///
  /// In en, this message translates to:
  /// **'Mostly in the morning'**
  String get statsTastePeakMorning;

  /// Subtitle on an artist the listener plays mostly between noon and 6 pm
  ///
  /// In en, this message translates to:
  /// **'Mostly in the afternoon'**
  String get statsTastePeakAfternoon;

  /// Subtitle on an artist the listener plays mostly between 6 pm and midnight
  ///
  /// In en, this message translates to:
  /// **'Mostly in the evening'**
  String get statsTastePeakEvening;

  /// Chip on the listening screen for the last 7 days
  ///
  /// In en, this message translates to:
  /// **'7 days'**
  String get statsRangeWeek;

  /// Chip on the listening screen for the last 30 days
  ///
  /// In en, this message translates to:
  /// **'30 days'**
  String get statsRangeMonth;

  /// Chip on the listening screen for the last 3 months
  ///
  /// In en, this message translates to:
  /// **'3 months'**
  String get statsRangeQuarter;

  /// Chip on the listening screen for the last year
  ///
  /// In en, this message translates to:
  /// **'Year'**
  String get statsRangeYear;

  /// Chip on the listening screen for all listening ever recorded
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get statsRangeAll;

  /// Compares listening time with the same length of time just before it. The period is one of the statsPeriod values
  ///
  /// In en, this message translates to:
  /// **'{percent} more than the {period} before'**
  String statsCompareMore(String percent, String period);

  /// Compares listening time with the same length of time just before it. The period is one of the statsPeriod values
  ///
  /// In en, this message translates to:
  /// **'{percent} less than the {period} before'**
  String statsCompareLess(String percent, String period);

  /// Listening time is several times that of the same length of time just before it
  ///
  /// In en, this message translates to:
  /// **'{times} times the {period} before'**
  String statsCompareTimes(int times, String period);

  /// Listening time is about double that of the same length of time just before it
  ///
  /// In en, this message translates to:
  /// **'Twice the {period} before'**
  String statsCompareTwice(String period);

  /// Listening time is about half that of the same length of time just before it
  ///
  /// In en, this message translates to:
  /// **'Half of the {period} before'**
  String statsCompareHalf(String period);

  /// Listening time barely changed from the same length of time just before it
  ///
  /// In en, this message translates to:
  /// **'About the same as the {period} before'**
  String statsCompareSame(String period);

  /// Length of time used inside the statsCompare sentences
  ///
  /// In en, this message translates to:
  /// **'{range, select, week{7 days} month{30 days} quarter{3 months} other{year}}'**
  String statsPeriod(String range);

  /// Line under the total listening time when it covers everything ever recorded
  ///
  /// In en, this message translates to:
  /// **'Since {date}'**
  String statsSince(String date);

  /// Word under the number of plays, which is shown above it
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{play} other{plays}}'**
  String statsPlaysUnit(int count);

  /// Word under the number of skips, which is shown above it
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{skip} other{skips}}'**
  String statsSkipsUnit(int count);

  /// Word under the number of different songs played, which is shown above it
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{song} other{songs}}'**
  String statsSongsUnit(int count);

  /// A number of days with music, one after the other
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 day} other{{count} days}}'**
  String statsStreakDays(int count);

  /// Words under the number of days with music one after the other, which is shown above it
  ///
  /// In en, this message translates to:
  /// **'in a row'**
  String get statsStreakUnit;

  /// Label for the longest run of days with music
  ///
  /// In en, this message translates to:
  /// **'Most days in a row'**
  String get statsLongestStreak;

  /// Label for the number of days with any listening
  ///
  /// In en, this message translates to:
  /// **'Days with music'**
  String get statsDaysWithMusic;

  /// The hour of the day with the most listening, next to the hourly chart
  ///
  /// In en, this message translates to:
  /// **'Mostly around {hour}'**
  String statsMostlyAround(String hour);

  /// The weekday with the most listening, next to the weekday chart
  ///
  /// In en, this message translates to:
  /// **'Mostly on {weekday}'**
  String statsMostlyOn(String weekday);

  /// What a bar under the finger stands for: its day or hour, then the time listened or the plays
  ///
  /// In en, this message translates to:
  /// **'{label}, {value}'**
  String statsReadout(String label, String value);

  /// Label under the last bar of the daily listening chart
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get statsToday;

  /// Play count label used in stats readouts and lists
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 play} other{{count} plays}}'**
  String statsPlaysCount(int count);

  /// Active days count label used in the stats summary
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 active day} other{{count} active days}}'**
  String statsActiveDays(int count);

  /// Compact summary line of listening stats on the profile row
  ///
  /// In en, this message translates to:
  /// **'{duration}, {plays}, {days}'**
  String statsSummary(String duration, String plays, String days);

  /// Hint shown on the profile row when stats are empty
  ///
  /// In en, this message translates to:
  /// **'Play something to start your history'**
  String get statsEmptyHint;

  /// Error message shown when stats fail to load in the profile row
  ///
  /// In en, this message translates to:
  /// **'Could not load your stats'**
  String get statsLoadError;

  /// Duration in minutes shared by stats and play history
  ///
  /// In en, this message translates to:
  /// **'{minutes}m'**
  String statsDurationMinutes(int minutes);

  /// Duration format for whole hours
  ///
  /// In en, this message translates to:
  /// **'{hours}h'**
  String statsDurationHours(int hours);

  /// Duration in hours and minutes shared by stats and play history
  ///
  /// In en, this message translates to:
  /// **'{hours}h {minutes}m'**
  String statsDurationHoursMinutes(int hours, int minutes);

  /// Retry label shared by session history and the lyrics pane
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get actionRetry;

  /// Generic refresh tooltip
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get actionRefresh;

  /// Pull-to-refresh prompt shown before the refresh gesture is triggered.
  ///
  /// In en, this message translates to:
  /// **'Pull to refresh'**
  String get refreshPull;

  /// Pull-to-refresh prompt shown when releasing will trigger a refresh.
  ///
  /// In en, this message translates to:
  /// **'Release to refresh'**
  String get refreshRelease;

  /// Announced when pull-to-refresh has finished, while a tick is shown.
  ///
  /// In en, this message translates to:
  /// **'Up to date'**
  String get refreshDone;

  /// Status shown while pull-to-refresh is running.
  ///
  /// In en, this message translates to:
  /// **'Refreshing…'**
  String get refreshLoading;

  /// App bar title on a past listening session
  ///
  /// In en, this message translates to:
  /// **'Session Details'**
  String get sessionDetailTitle;

  /// Label showing the start time of a listening session
  ///
  /// In en, this message translates to:
  /// **'Started at {time}'**
  String sessionStartedAt(String time);

  /// Stat label when a session has one song
  ///
  /// In en, this message translates to:
  /// **'Song'**
  String get sessionSongSingular;

  /// Header above the songs in a session
  ///
  /// In en, this message translates to:
  /// **'Songs Played'**
  String get sessionSongsPlayed;

  /// Empty state inside a session with no events
  ///
  /// In en, this message translates to:
  /// **'No songs recorded'**
  String get sessionNoSongs;

  /// Button that replays a session's queue immediately
  ///
  /// In en, this message translates to:
  /// **'Repeat Queue Now'**
  String get sessionRepeatNow;

  /// Snackbar when a session cannot be replayed
  ///
  /// In en, this message translates to:
  /// **'No songs available to play'**
  String get sessionNoSongsAvailable;

  /// Snackbar shown when session songs are queued after the current song
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 song will play after the current song} other{{count} songs will play after the current song}}'**
  String sessionAfterCurrentSnack(int count);

  /// Snackbar shown when playing songs from a session
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Playing 1 song from this session} other{Playing {count} songs from this session}}'**
  String sessionPlayingSnack(int count);

  /// App bar title for the session history list
  ///
  /// In en, this message translates to:
  /// **'Session History'**
  String get sessionHistoryTitle;

  /// Error state on the session history screen
  ///
  /// In en, this message translates to:
  /// **'Failed to load sessions'**
  String get sessionLoadFailed;

  /// Empty state title on session history
  ///
  /// In en, this message translates to:
  /// **'No Sessions Yet'**
  String get sessionEmptyTitle;

  /// Empty state body on session history
  ///
  /// In en, this message translates to:
  /// **'Start listening to build your session history'**
  String get sessionEmptyMessage;

  /// App bar title for the play/skip event list
  ///
  /// In en, this message translates to:
  /// **'Song History'**
  String get playHistoryTitle;

  /// Empty state title for play history
  ///
  /// In en, this message translates to:
  /// **'No play history yet'**
  String get playHistoryEmptyTitle;

  /// Empty state body for play history
  ///
  /// In en, this message translates to:
  /// **'Start listening to build your history.'**
  String get playHistoryEmptyMessage;

  /// Legend and row label for a completed play
  ///
  /// In en, this message translates to:
  /// **'Listen'**
  String get playHistoryListen;

  /// Legend and row label for a skipped play
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get playHistorySkip;

  /// Daily summary in the play history header
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 play} other{{count} plays}}, {duration}'**
  String playHistorySummary(int count, String duration);

  /// Date header format for a play history day
  ///
  /// In en, this message translates to:
  /// **'{month} {day}, {year}'**
  String playHistoryDate(String month, int day, int year);

  /// Short month name
  ///
  /// In en, this message translates to:
  /// **'Jan'**
  String get monthShortJan;

  /// Short month name
  ///
  /// In en, this message translates to:
  /// **'Feb'**
  String get monthShortFeb;

  /// Short month name
  ///
  /// In en, this message translates to:
  /// **'Mar'**
  String get monthShortMar;

  /// Short month name
  ///
  /// In en, this message translates to:
  /// **'Apr'**
  String get monthShortApr;

  /// Short month name
  ///
  /// In en, this message translates to:
  /// **'May'**
  String get monthShortMay;

  /// Short month name
  ///
  /// In en, this message translates to:
  /// **'Jun'**
  String get monthShortJun;

  /// Short month name
  ///
  /// In en, this message translates to:
  /// **'Jul'**
  String get monthShortJul;

  /// Short month name
  ///
  /// In en, this message translates to:
  /// **'Aug'**
  String get monthShortAug;

  /// Short month name
  ///
  /// In en, this message translates to:
  /// **'Sep'**
  String get monthShortSep;

  /// Short month name
  ///
  /// In en, this message translates to:
  /// **'Oct'**
  String get monthShortOct;

  /// Short month name
  ///
  /// In en, this message translates to:
  /// **'Nov'**
  String get monthShortNov;

  /// Short month name
  ///
  /// In en, this message translates to:
  /// **'Dec'**
  String get monthShortDec;

  /// Placeholder inside the search field
  ///
  /// In en, this message translates to:
  /// **'Search songs, albums, playlists...'**
  String get searchFieldHint;

  /// Navigation destination and screen title for online tracks
  ///
  /// In en, this message translates to:
  /// **'YouTube'**
  String get onlineTab;

  /// Placeholder in the online track search field
  ///
  /// In en, this message translates to:
  /// **'Search YouTube'**
  String get onlineSearchHint;

  /// Accessible label while online search is loading
  ///
  /// In en, this message translates to:
  /// **'Searching YouTube...'**
  String get onlineLoading;

  /// Online search returned no tracks
  ///
  /// In en, this message translates to:
  /// **'No tracks found'**
  String get onlineNoResults;

  /// An artist name on a streamed track did not resolve to a YouTube page
  ///
  /// In en, this message translates to:
  /// **'No YouTube artist found for that name.'**
  String get onlineArtistNotFound;

  /// An album name on a streamed track did not resolve to a YouTube page
  ///
  /// In en, this message translates to:
  /// **'No YouTube album found for that name.'**
  String get onlineAlbumNotFound;

  /// Fallback when a YouTube request fails without a more specific cause
  ///
  /// In en, this message translates to:
  /// **'Could not load from YouTube.'**
  String get onlineYoutubeError;

  /// YouTube request failed at the network level
  ///
  /// In en, this message translates to:
  /// **'Could not reach YouTube. Check your connection.'**
  String get onlineYoutubeErrorNetwork;

  /// YouTube returned 429 or is cooling down
  ///
  /// In en, this message translates to:
  /// **'YouTube is rate limiting requests. Wait a moment and try again.'**
  String get onlineYoutubeErrorRateLimited;

  /// The video was removed, private, or refused by YouTube
  ///
  /// In en, this message translates to:
  /// **'This video is not available on YouTube.'**
  String get onlineYoutubeErrorUnavailable;

  /// YouTube demanded a signature or bot check this build cannot satisfy
  ///
  /// In en, this message translates to:
  /// **'YouTube refused this track. Try another result.'**
  String get onlineYoutubeErrorBlocked;

  /// YouTube returned something that is not the expected JSON
  ///
  /// In en, this message translates to:
  /// **'YouTube returned an unexpected response.'**
  String get onlineYoutubeErrorResponse;

  /// A cached online track is no longer available to stream
  ///
  /// In en, this message translates to:
  /// **'Unavailable online'**
  String get onlineUnavailable;

  /// Save a single streamed track to the library
  ///
  /// In en, this message translates to:
  /// **'Add to library'**
  String get onlineLibraryAdd;

  /// Drop a single streamed track out of the library
  ///
  /// In en, this message translates to:
  /// **'Remove from library'**
  String get onlineLibraryRemove;

  /// Confirmation after saving a streamed track to the library
  ///
  /// In en, this message translates to:
  /// **'Added {title} to your library'**
  String onlineLibraryAdded(String title);

  /// Confirmation after removing a streamed track from the library
  ///
  /// In en, this message translates to:
  /// **'Removed {title} from your library'**
  String onlineLibraryRemoved(String title);

  /// Shown when a streamed track could not be written to the library
  ///
  /// In en, this message translates to:
  /// **'Could not save {title} to your library'**
  String onlineLibraryAddFailed(String title);

  /// Search screen empty state before typing
  ///
  /// In en, this message translates to:
  /// **'Search your music collection'**
  String get searchEmptyTitle;

  /// Search screen empty state body
  ///
  /// In en, this message translates to:
  /// **'Find songs, artists, albums, playlists, and lyrics.'**
  String get searchEmptyMessage;

  /// Search error state title
  ///
  /// In en, this message translates to:
  /// **'Could not search'**
  String get searchFailed;

  /// Empty-state title when search returns no results
  ///
  /// In en, this message translates to:
  /// **'No results found for \"{query}\"'**
  String searchNoResults(String query);

  /// Body under the no-results title
  ///
  /// In en, this message translates to:
  /// **'Try different keywords or check your filters.'**
  String get searchNoResultsHint;

  /// Section header for artist search results with count
  ///
  /// In en, this message translates to:
  /// **'Artists ({count})'**
  String searchArtistsSection(int count);

  /// Section header for playlist search results with count
  ///
  /// In en, this message translates to:
  /// **'Playlists ({count})'**
  String searchPlaylistsSection(int count);

  /// Comma-separated names and spellings that find the Favorites list in search
  ///
  /// In en, this message translates to:
  /// **'favorites,favourites,liked songs'**
  String get searchFavoritesAliases;

  /// Section header for album search results with count
  ///
  /// In en, this message translates to:
  /// **'Albums ({count})'**
  String searchAlbumsSection(int count);

  /// Section header for song search results with count
  ///
  /// In en, this message translates to:
  /// **'Songs ({count})'**
  String searchSongsSection(int count);

  /// Subtitle for an album result showing artist and track count
  ///
  /// In en, this message translates to:
  /// **'{artist}, {count, plural, =1{1 song} other{{count} songs}}'**
  String searchAlbumSubtitle(String artist, int count);

  /// Status title while checking for updates
  ///
  /// In en, this message translates to:
  /// **'Checking for updates…'**
  String get aboutChecking;

  /// Status title when an update is available
  ///
  /// In en, this message translates to:
  /// **'Update available: {version}'**
  String aboutUpdateAvailable(String version);

  /// Status title when the app is up to date
  ///
  /// In en, this message translates to:
  /// **'You are up to date'**
  String get aboutUpToDate;

  /// Status title prompting to check for updates
  ///
  /// In en, this message translates to:
  /// **'Check for updates'**
  String get aboutCheckForUpdates;

  /// Subtitle while checking for updates
  ///
  /// In en, this message translates to:
  /// **'wispie is checking GitHub Releases.'**
  String get aboutCheckingSubtitle;

  /// Subtitle when an update is available
  ///
  /// In en, this message translates to:
  /// **'A newer version is available on GitHub.'**
  String get aboutUpdateAvailableSubtitle;

  /// Subtitle showing the latest release version
  ///
  /// In en, this message translates to:
  /// **'Latest release: {version}'**
  String aboutLatestRelease(String version);

  /// Subtitle prompting to check manually
  ///
  /// In en, this message translates to:
  /// **'Tap below to check manually.'**
  String get aboutTapToCheck;

  /// Label showing the current app version
  ///
  /// In en, this message translates to:
  /// **'Version {version}'**
  String aboutVersion(String version);

  /// Unknown label shared by the about screen and play history
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get aboutUnknown;

  /// Button label to check for updates now
  ///
  /// In en, this message translates to:
  /// **'Check now'**
  String get aboutCheckNow;

  /// Button label to view the release page
  ///
  /// In en, this message translates to:
  /// **'View release'**
  String get aboutViewRelease;

  /// Group heading for the feedback and issue links
  ///
  /// In en, this message translates to:
  /// **'Support'**
  String get aboutSupportGroup;

  /// Row that opens the developer contact page
  ///
  /// In en, this message translates to:
  /// **'Contact me'**
  String get aboutContactTitle;

  /// Subtitle under the contact row
  ///
  /// In en, this message translates to:
  /// **'Bugs, ideas, or anything else'**
  String get aboutContactSubtitle;

  /// Row that opens the GitHub issue tracker
  ///
  /// In en, this message translates to:
  /// **'Report an issue'**
  String get aboutIssuesTitle;

  /// Subtitle under the issue tracker row
  ///
  /// In en, this message translates to:
  /// **'Opens the wispie repository on GitHub'**
  String get aboutIssuesSubtitle;

  /// Shown when a link in the About screen cannot be opened
  ///
  /// In en, this message translates to:
  /// **'Could not open the link'**
  String get aboutLinkFailed;

  /// Group header for debug options
  ///
  /// In en, this message translates to:
  /// **'Debug'**
  String get aboutDebugGroup;

  /// Title of the debug toggle to persist writes
  ///
  /// In en, this message translates to:
  /// **'Persist writes'**
  String get aboutPersistWrites;

  /// Subtitle explaining the persist writes debug toggle
  ///
  /// In en, this message translates to:
  /// **'Debug builds keep changes in a throwaway copy by default. Applies on next launch.'**
  String get aboutPersistWritesSubtitle;

  /// Name of the default app icon, a crayon ghost with pink cheeks, in the app icon picker
  ///
  /// In en, this message translates to:
  /// **'Blushing'**
  String get appIconBlushing;

  /// Name of the original waving ghost icon in the app icon picker
  ///
  /// In en, this message translates to:
  /// **'Classic'**
  String get appIconClassic;

  /// Name of the pink icon that shows the word wispie, in the app icon picker
  ///
  /// In en, this message translates to:
  /// **'Wordmark'**
  String get appIconWordmark;

  /// Message that more app icons are coming soon
  ///
  /// In en, this message translates to:
  /// **'More icons coming soon'**
  String get appIconMoreSoon;

  /// Note about desktop app icon behaviour
  ///
  /// In en, this message translates to:
  /// **'Desktop launchers and file managers keep the default icon; the window and Dock icon follow your choice.'**
  String get appIconDesktopNote;

  /// Group header for disk storage settings
  ///
  /// In en, this message translates to:
  /// **'Disk'**
  String get storageSettingsDiskGroup;

  /// Group header for indexes and caches settings
  ///
  /// In en, this message translates to:
  /// **'Indexes & Caches'**
  String get storageSettingsIndexesGroup;

  /// Home label shared by the bottom navigation tab and the folder picker shortcut
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get shellNavHome;

  /// Tooltip for the search button in the wide navigation rail
  ///
  /// In en, this message translates to:
  /// **'Search (Ctrl+K)'**
  String get shellSearchTooltip;

  /// Tooltip and message for the button that shows the side panel
  ///
  /// In en, this message translates to:
  /// **'Show sidebar'**
  String get shellShowSidebar;

  /// Tooltip for the button that hides the side panel
  ///
  /// In en, this message translates to:
  /// **'Hide sidebar'**
  String get shellHideSidebar;

  /// Text shown in the queue panel when nothing is up next
  ///
  /// In en, this message translates to:
  /// **'Nothing up next'**
  String get shellNothingUpNext;

  /// Label for the next track shown in the queue panel
  ///
  /// In en, this message translates to:
  /// **'Next in queue'**
  String get shellNextInQueue;

  /// Tooltip for the play-next button on a queue item
  ///
  /// In en, this message translates to:
  /// **'Play next'**
  String get shellPlayNext;

  /// Text shown in the player when no song is playing
  ///
  /// In en, this message translates to:
  /// **'Nothing playing'**
  String get playerNothingPlaying;

  /// Label for the Queue pane tab in the player
  ///
  /// In en, this message translates to:
  /// **'Queue'**
  String get playerPaneQueue;

  /// Tooltip for the close button in the player (Esc)
  ///
  /// In en, this message translates to:
  /// **'Close (Esc)'**
  String get playerCloseEsc;

  /// Tooltip for the song options menu in the player
  ///
  /// In en, this message translates to:
  /// **'Song options'**
  String get playerSongOptions;

  /// Show artwork label shared by the full-bleed player and the now playing bar
  ///
  /// In en, this message translates to:
  /// **'Show artwork'**
  String get playerShowArtwork;

  /// Show video label shared by the full-bleed player and the now playing bar
  ///
  /// In en, this message translates to:
  /// **'Show video'**
  String get playerShowVideo;

  /// Label for the Queue History entry in the app drawer
  ///
  /// In en, this message translates to:
  /// **'Queue History'**
  String get drawerQueueHistory;

  /// Tooltip for the shuffle button in the now playing bar
  ///
  /// In en, this message translates to:
  /// **'Shuffle (hold for a new shuffle)'**
  String get nowPlayingBarShuffleTooltip;

  /// Menu item to shuffle after the current song
  ///
  /// In en, this message translates to:
  /// **'Shuffle after current song'**
  String get shuffleButtonAfterSong;

  /// Menu item to shuffle after the current queue
  ///
  /// In en, this message translates to:
  /// **'Shuffle after current queue'**
  String get shuffleButtonAfterQueue;

  /// Tooltip while scanning the library for shuffle (percentage)
  ///
  /// In en, this message translates to:
  /// **'Scanning library ({percentage}%)'**
  String shuffleButtonScanningTooltip(String percentage);

  /// Semantics label while scanning the library for shuffle
  ///
  /// In en, this message translates to:
  /// **'Scanning library {percentage} percent complete'**
  String shuffleButtonScanningSemantics(String percentage);

  /// Snackbar message while scanning the library for shuffle
  ///
  /// In en, this message translates to:
  /// **'Scanning library: {percentage}%'**
  String shuffleButtonScanningMessage(String percentage);

  /// Menu item to remove a song from a playlist (with playlist name)
  ///
  /// In en, this message translates to:
  /// **'Remove from {name}'**
  String heartMenuRemoveFromPlaylist(String name);

  /// Snackbar shown after removing a song from a playlist
  ///
  /// In en, this message translates to:
  /// **'Removed from {name}'**
  String heartMenuRemovedFromPlaylist(String name);

  /// Tooltip for the sort menu button
  ///
  /// In en, this message translates to:
  /// **'Sort by'**
  String get sortBy;

  /// Sort option: title A to Z
  ///
  /// In en, this message translates to:
  /// **'Title (A-Z)'**
  String get sortTitleAZ;

  /// Sort option: date added
  ///
  /// In en, this message translates to:
  /// **'Date Added'**
  String get sortDateAdded;

  /// Sort option: song date oldest to newest
  ///
  /// In en, this message translates to:
  /// **'Song Date (Old - New)'**
  String get sortSongDateOldNew;

  /// Sort option: song date newest to oldest
  ///
  /// In en, this message translates to:
  /// **'Song Date (New - Old)'**
  String get sortSongDateNewOld;

  /// Sort option: most played
  ///
  /// In en, this message translates to:
  /// **'Most Played'**
  String get sortMostPlayed;

  /// Sort option: recently played
  ///
  /// In en, this message translates to:
  /// **'Recently Played'**
  String get sortRecentlyPlayed;

  /// Sort option: recommended
  ///
  /// In en, this message translates to:
  /// **'Recommended'**
  String get sortRecommended;

  /// Artists label shared by search filter chips and the library artists tab
  ///
  /// In en, this message translates to:
  /// **'Artists'**
  String get searchFilterArtists;

  /// Title of the playlist selector dialog for a single song
  ///
  /// In en, this message translates to:
  /// **'Add to...'**
  String get playlistDialogAddTo;

  /// Title of the playlist selector dialog for multiple songs
  ///
  /// In en, this message translates to:
  /// **'Bulk Add to...'**
  String get playlistDialogBulkAddTo;

  /// Snackbar shown after updating playlist selections
  ///
  /// In en, this message translates to:
  /// **'Updated selections'**
  String get playlistDialogUpdatedSelections;

  /// Title of the 'All songs' album card in the album selector
  ///
  /// In en, this message translates to:
  /// **'All songs'**
  String get albumCardAllSongs;

  /// Label prompting the user to type text to confirm a destructive action
  ///
  /// In en, this message translates to:
  /// **'Type \"{text}\" to confirm'**
  String dangerDialogTypeToConfirm(String text);

  /// Label showing countdown on the confirm button of a danger dialog
  ///
  /// In en, this message translates to:
  /// **'{label} ({seconds})'**
  String dangerDialogCountdown(String label, int seconds);

  /// Default label for the confirm button in app dialogs
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get appDialogConfirm;

  /// Placeholder hint for a name input in app dialogs
  ///
  /// In en, this message translates to:
  /// **'Enter name...'**
  String get appDialogEnterName;

  /// Tooltip and state label for repeat off
  ///
  /// In en, this message translates to:
  /// **'Repeat off'**
  String get transportRepeatOff;

  /// Tooltip and state label for repeat all
  ///
  /// In en, this message translates to:
  /// **'Repeat all'**
  String get transportRepeatAll;

  /// Tooltip and state label for repeat one
  ///
  /// In en, this message translates to:
  /// **'Repeat one'**
  String get transportRepeatOne;

  /// Text showing song count and total duration
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 song} other{{count} songs}}, {duration}'**
  String durationSongsWithTotal(int count, String duration);

  /// Label for scrub delta in minutes and seconds on the waveform
  ///
  /// In en, this message translates to:
  /// **'{minutes}m {seconds}s'**
  String waveformDeltaMinutes(String minutes, String seconds);

  /// Label for scrub delta in seconds on the waveform
  ///
  /// In en, this message translates to:
  /// **'{value}s'**
  String waveformDeltaSeconds(String value);

  /// Label for zero scrub delta on the waveform
  ///
  /// In en, this message translates to:
  /// **'0s'**
  String get waveformDeltaZero;

  /// Text showing a lyric line contains the search query
  ///
  /// In en, this message translates to:
  /// **'contains \"{line}\"'**
  String lyricsMatchContains(String line);

  /// Prefix text before the matched lyric line
  ///
  /// In en, this message translates to:
  /// **'contains \"'**
  String get lyricsMatchPrefix;

  /// Lyric timing readout when its offset is zero
  ///
  /// In en, this message translates to:
  /// **'In sync'**
  String get lyricsTimingInSync;

  /// Signed lyric timing offset with its unit
  ///
  /// In en, this message translates to:
  /// **'{value} s'**
  String lyricsTimingSeconds(String value);

  /// Title of the lyric timing sheet
  ///
  /// In en, this message translates to:
  /// **'Lyric timing'**
  String get lyricsTimingTitle;

  /// Label for the later side of the timing slider
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get lyricsTimingLater;

  /// Button label to sync timing to the current line
  ///
  /// In en, this message translates to:
  /// **'Sync to this line'**
  String get lyricsTimingSyncToLine;

  /// Button label to reset lyric timing
  ///
  /// In en, this message translates to:
  /// **'Reset timing'**
  String get lyricsTimingReset;

  /// Snackbar shown after snapping timing to a line
  ///
  /// In en, this message translates to:
  /// **'Snapped to {value}'**
  String lyricsTimingSnapped(String value);

  /// Label above the long-range lyric timing slider
  ///
  /// In en, this message translates to:
  /// **'Range (up to 60 s either way)'**
  String get lyricsTimingRangeLabel;

  /// Label above the precise lyric timing slider
  ///
  /// In en, this message translates to:
  /// **'Fine (5 s either side, 0.01 s steps)'**
  String get lyricsTimingFineLabel;

  /// Tooltip for double-tap to reset timing to zero
  ///
  /// In en, this message translates to:
  /// **'Double-tap to reset to 0.00'**
  String get lyricsTimingResetTooltip;

  /// Quick Actions label shared by the quick actions settings screen and the settings search entry
  ///
  /// In en, this message translates to:
  /// **'Quick actions'**
  String get quickActionsTitle;

  /// Header for the enabled quick actions section (with count)
  ///
  /// In en, this message translates to:
  /// **'ENABLED ({count})'**
  String quickActionsEnabledHeader(int count);

  /// Header for the disabled quick actions section (with count)
  ///
  /// In en, this message translates to:
  /// **'DISABLED ({count})'**
  String quickActionsDisabledHeader(int count);

  /// Label for the Go to Album quick action
  ///
  /// In en, this message translates to:
  /// **'Go to album'**
  String get quickActionsGoToAlbum;

  /// Label for the Go to Artist quick action
  ///
  /// In en, this message translates to:
  /// **'Go to artist'**
  String get quickActionsGoToArtist;

  /// Title of the update available dialog
  ///
  /// In en, this message translates to:
  /// **'Update Available'**
  String get updateAvailableTitle;

  /// Label for the current version in the update dialog
  ///
  /// In en, this message translates to:
  /// **'Current'**
  String get updateCurrentLabel;

  /// Body text of the update available dialog
  ///
  /// In en, this message translates to:
  /// **'A newer version of wispie is ready to download.'**
  String get updateAvailableBody;

  /// Button label to skip the current update version
  ///
  /// In en, this message translates to:
  /// **'Skip this version'**
  String get updateSkipVersion;

  /// Link label to view what's new in the update
  ///
  /// In en, this message translates to:
  /// **'What\'s new?'**
  String get updateWhatsNew;

  /// Button label to add an externally opened file to the library
  ///
  /// In en, this message translates to:
  /// **'Add to library'**
  String get externalOpenAddToLibrary;

  /// Column header for track time in the wide track table
  ///
  /// In en, this message translates to:
  /// **'Time'**
  String get wideTrackTime;

  /// Tooltip for next in the floating dock
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get floatingDockNext;

  /// Semantics label for the seek bar
  ///
  /// In en, this message translates to:
  /// **'Seek'**
  String get barSeekLabel;

  /// Indexer operation name
  ///
  /// In en, this message translates to:
  /// **'Optimize Databases'**
  String get indexerOpOptimizeDatabasesTitle;

  /// Indexer operation description
  ///
  /// In en, this message translates to:
  /// **'Clean and optimize all app databases'**
  String get indexerOpOptimizeDatabasesDesc;

  /// Indexer operation name
  ///
  /// In en, this message translates to:
  /// **'Repair Library Links'**
  String get indexerOpRepairLinksTitle;

  /// Indexer operation description
  ///
  /// In en, this message translates to:
  /// **'Re-link album art and file paths after a restore or new device'**
  String get indexerOpRepairLinksDesc;

  /// Indexer operation name
  ///
  /// In en, this message translates to:
  /// **'Match Songs by Audio'**
  String get indexerOpMatchIdentityTitle;

  /// Indexer operation description
  ///
  /// In en, this message translates to:
  /// **'Fingerprint every file so renamed songs keep their favourites, playlists and stats, and match across synced devices'**
  String get indexerOpMatchIdentityDesc;

  /// Indexer operation name
  ///
  /// In en, this message translates to:
  /// **'Rebuild Cover Caches'**
  String get indexerOpCoverCacheTitle;

  /// Indexer operation description
  ///
  /// In en, this message translates to:
  /// **'Extract and cache embedded album artwork'**
  String get indexerOpCoverCacheDesc;

  /// Indexer operation name
  ///
  /// In en, this message translates to:
  /// **'Rebuild Search Indexes'**
  String get indexerOpSearchIndexTitle;

  /// Indexer operation description
  ///
  /// In en, this message translates to:
  /// **'Rebuild the search index for all songs'**
  String get indexerOpSearchIndexDesc;

  /// Indexer operation name
  ///
  /// In en, this message translates to:
  /// **'Rebuild Lyrics Cache'**
  String get indexerOpLyricsCacheTitle;

  /// Indexer operation description
  ///
  /// In en, this message translates to:
  /// **'Extract and cache lyrics for all songs'**
  String get indexerOpLyricsCacheDesc;

  /// Indexer operation name
  ///
  /// In en, this message translates to:
  /// **'Rebuild Waveform Cache'**
  String get indexerOpWaveformCacheTitle;

  /// Indexer operation description
  ///
  /// In en, this message translates to:
  /// **'Generate waveform data for all songs'**
  String get indexerOpWaveformCacheDesc;

  /// Indexer operation name
  ///
  /// In en, this message translates to:
  /// **'Rebuild App Theme on Cover Cache'**
  String get indexerOpColorCacheTitle;

  /// Indexer operation description
  ///
  /// In en, this message translates to:
  /// **'Extract color themes from all covers'**
  String get indexerOpColorCacheDesc;

  /// Indexer operation name
  ///
  /// In en, this message translates to:
  /// **'Rebuild Blurred Background Cache'**
  String get indexerOpBlurredCacheTitle;

  /// Indexer operation description
  ///
  /// In en, this message translates to:
  /// **'Pre-generate optimized blurred backgrounds'**
  String get indexerOpBlurredCacheDesc;

  /// Indexer operation name
  ///
  /// In en, this message translates to:
  /// **'Rebuild Recommendations'**
  String get indexerOpRecommendationsTitle;

  /// Indexer operation description
  ///
  /// In en, this message translates to:
  /// **'Force rebuild all recommendation playlists'**
  String get indexerOpRecommendationsDesc;

  /// Indexer operation name
  ///
  /// In en, this message translates to:
  /// **'Fetch Artist & Album Covers'**
  String get indexerOpArtistAlbumArtTitle;

  /// Indexer operation description
  ///
  /// In en, this message translates to:
  /// **'Fetch missing artist and album covers online, biggest collections first'**
  String get indexerOpArtistAlbumArtDesc;

  /// Status while an indexer cache is being counted
  ///
  /// In en, this message translates to:
  /// **'Counting...'**
  String get indexerCounting;

  /// Status while an indexer task runs without measurable progress
  ///
  /// In en, this message translates to:
  /// **'Working...'**
  String get indexerWorking;

  /// Status after the user asked a running indexer operation to stop
  ///
  /// In en, this message translates to:
  /// **'Stopping...'**
  String get indexerStopping;

  /// Progress subtitle when only a percentage is known
  ///
  /// In en, this message translates to:
  /// **'Processing {percent}%'**
  String indexerProgressPercent(int percent);

  /// Progress subtitle including failures
  ///
  /// In en, this message translates to:
  /// **'Processing {done}/{total} ({failed} failed)'**
  String indexerProgressFailed(int done, int total, int failed);

  /// Status and snackbar after an indexer operation was stopped
  ///
  /// In en, this message translates to:
  /// **'Stopped at {done}/{total}'**
  String indexerStoppedAt(int done, int total);

  /// Snackbar after an indexer operation finished
  ///
  /// In en, this message translates to:
  /// **'Done: {processed} processed, {failed} failed'**
  String indexerFinished(int processed, int failed);

  /// Snackbar when an indexer run had no items to process
  ///
  /// In en, this message translates to:
  /// **'Nothing to do, already up to date'**
  String get indexerNothingToDo;

  /// Error when the same work is already running elsewhere
  ///
  /// In en, this message translates to:
  /// **'Already running in the background'**
  String get indexerErrorBusy;

  /// Error when cover fetching lost connectivity
  ///
  /// In en, this message translates to:
  /// **'Went offline, the rest resumes automatically'**
  String get indexerErrorOffline;

  /// Tooltip for the button that stops a running indexer operation
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get indexerStop;

  /// Screen title and entry point for the signed-in YouTube account
  ///
  /// In en, this message translates to:
  /// **'YouTube account'**
  String get youtubeAccountTitle;

  /// Progress label while the account or its playlists load
  ///
  /// In en, this message translates to:
  /// **'Loading your YouTube account...'**
  String get youtubeAccountLoading;

  /// Heading on the signed-out account screen
  ///
  /// In en, this message translates to:
  /// **'Bring your YouTube playlists here'**
  String get youtubeAccountSignedOutTitle;

  /// Explanation of what signing in adds
  ///
  /// In en, this message translates to:
  /// **'Signing in lets you import your YouTube playlists into this library. Search, playback, favorites and listening stats work without an account.'**
  String get youtubeAccountSignedOutBody;

  /// Button that opens Google sign-in in the in-app browser
  ///
  /// In en, this message translates to:
  /// **'Sign in with Google'**
  String get youtubeAccountSignIn;

  /// Secondary action on platforms where Google blocks in-app sign-in
  ///
  /// In en, this message translates to:
  /// **'Try in-app sign-in'**
  String get youtubeAccountSignInTryWeb;

  /// How the in-app sign-in works
  ///
  /// In en, this message translates to:
  /// **'Opens Google\'s own sign-in page in the app. Wispie keeps the resulting YouTube session on this device and never sees your password.'**
  String get youtubeAccountSignInHint;

  /// How the cookie import works on platforms without an in-app browser
  ///
  /// In en, this message translates to:
  /// **'Sign in to YouTube in a browser, then bring the session cookies over: the account screen imports a Cookie header, a cookies.txt export or cookie JSON. The cookies stay on this device and are the only thing wispie needs.'**
  String get youtubeAccountSignInHintManual;

  /// Title of the in-app browser screen that hosts Google sign-in
  ///
  /// In en, this message translates to:
  /// **'Google sign-in'**
  String get youtubeAccountWebTitle;

  /// Button under the in-app browser that switches to pasting cookies
  ///
  /// In en, this message translates to:
  /// **'Trouble signing in? Use cookies instead'**
  String get youtubeAccountWebTrouble;

  /// Tooltip on the action that switches to pasting cookies
  ///
  /// In en, this message translates to:
  /// **'Use cookies'**
  String get youtubeAccountWebTroubleAction;

  /// Shown when the Google sign-in page fails to load
  ///
  /// In en, this message translates to:
  /// **'That page could not load. Check your connection, or use cookies instead.'**
  String get youtubeAccountWebFailed;

  /// Shown when the WebView screen is opened on a platform without WebView support
  ///
  /// In en, this message translates to:
  /// **'This platform has no in-app browser.'**
  String get youtubeAccountWebUnsupported;

  /// Title of the dialog shown when Google refuses WebView sign-in
  ///
  /// In en, this message translates to:
  /// **'Google blocked the in-app sign-in'**
  String get youtubeAccountWebBlockedTitle;

  /// Explains the Google embedded-browser block and the cookie path
  ///
  /// In en, this message translates to:
  /// **'Google will not sign in from inside other apps, so a password typed here cannot be accepted. Sign in to YouTube in your browser, then import the session cookies on the account screen: the result is the same and your password is never typed into wispie.'**
  String get youtubeAccountWebBlockedBody;

  /// Title of the hint shown when Google's sign-in page offers only a passkey
  ///
  /// In en, this message translates to:
  /// **'Google is asking for a passkey'**
  String get youtubeAccountWebPasskeyTitle;

  /// Explains why Google's passkey step cannot complete in the in-app browser
  ///
  /// In en, this message translates to:
  /// **'A passkey cannot be used from inside another app, so that step cannot finish here. Sign in with your password instead; the rest of the flow works normally.'**
  String get youtubeAccountWebPasskeyBody;

  /// Button that opens Google's other verification methods instead of a passkey
  ///
  /// In en, this message translates to:
  /// **'Use my password'**
  String get youtubeAccountWebPasskeyAction;

  /// Button that opens youtube.com so the user can sign in
  ///
  /// In en, this message translates to:
  /// **'Open youtube.com'**
  String get youtubeAccountOpenYouTube;

  /// Section heading for playable tracks in YouTube search results
  ///
  /// In en, this message translates to:
  /// **'Songs'**
  String get youtubeSearchSongs;

  /// Section heading for album results in YouTube search
  ///
  /// In en, this message translates to:
  /// **'Albums'**
  String get youtubeSearchAlbums;

  /// Section heading for artist results in YouTube search
  ///
  /// In en, this message translates to:
  /// **'Artists'**
  String get youtubeSearchArtists;

  /// Shown when an album or playlist has no playable tracks
  ///
  /// In en, this message translates to:
  /// **'Nothing to play in here.'**
  String get youtubeCollectionEmpty;

  /// Button that removes the stored YouTube session
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get youtubeAccountSignOut;

  /// Label on the signed-in card
  ///
  /// In en, this message translates to:
  /// **'Signed in as {name}'**
  String youtubeAccountSignedInAs(String name);

  /// Shown when YouTube stopped accepting the stored cookies
  ///
  /// In en, this message translates to:
  /// **'Your YouTube session expired. Sign in again to keep syncing playlists.'**
  String get youtubeAccountSessionExpired;

  /// Title of the screen that imports a browser cookie jar
  ///
  /// In en, this message translates to:
  /// **'Paste YouTube cookies'**
  String get youtubeAccountCookiesTitle;

  /// Instructions for importing cookies
  ///
  /// In en, this message translates to:
  /// **'Sign in to YouTube in a browser, then copy the Cookie request header of any youtube.com request (devtools: Network -> Headers), or export a cookies.txt file, and paste it here. Only the youtube.com cookies are kept.'**
  String get youtubeAccountCookiesBody;

  /// Placeholder inside the cookie input field
  ///
  /// In en, this message translates to:
  /// **'Cookie header, cookies.txt, or exported cookie JSON'**
  String get youtubeAccountCookiesHint;

  /// Button that imports the pasted cookies
  ///
  /// In en, this message translates to:
  /// **'Import cookies'**
  String get youtubeAccountCookiesImport;

  /// Button that reads a cookie file from disk
  ///
  /// In en, this message translates to:
  /// **'Choose a cookies.txt file'**
  String get youtubeAccountCookiesFile;

  /// Shown when the pasted text does not parse as cookies
  ///
  /// In en, this message translates to:
  /// **'No cookies found in that text.'**
  String get youtubeAccountCookiesEmpty;

  /// Shown when the chosen cookie file cannot be opened
  ///
  /// In en, this message translates to:
  /// **'That file could not be read.'**
  String get youtubeAccountCookiesUnreadable;

  /// Heading above the account's YouTube playlists
  ///
  /// In en, this message translates to:
  /// **'Your playlists'**
  String get youtubeAccountPlaylistsTitle;

  /// Section header for the signed-in YouTube recommendations feed
  ///
  /// In en, this message translates to:
  /// **'For you'**
  String get youtubeFeedForYou;

  /// Section header for recommendations built from the local library
  ///
  /// In en, this message translates to:
  /// **'From artists you play'**
  String get youtubeFeedFromLibrary;

  /// Sheet title and tooltip for filtering playlists on the YouTube tab
  ///
  /// In en, this message translates to:
  /// **'Choose playlists'**
  String get youtubeFeedFilterPlaylists;

  /// Shown when every playlist in the YouTube rail is filtered out
  ///
  /// In en, this message translates to:
  /// **'All playlists are hidden on this tab.'**
  String get youtubeFeedPlaylistsHidden;

  /// Section header for the account's YouTube playlists
  ///
  /// In en, this message translates to:
  /// **'Your playlists'**
  String get youtubeFeedPlaylists;

  /// Card title inviting the user to sign in to YouTube
  ///
  /// In en, this message translates to:
  /// **'Sign in for your own feed'**
  String get youtubeFeedSignInTitle;

  /// Card body explaining what signing in adds to the YouTube tab
  ///
  /// In en, this message translates to:
  /// **'Your YouTube home feed follows what you watch and subscribe to. Signing in also lets you preview and import your playlists.'**
  String get youtubeFeedSignInBody;

  /// Button on the YouTube tab that opens the account screen
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get youtubeFeedSignInAction;

  /// Shown when a YouTube tab section has no results
  ///
  /// In en, this message translates to:
  /// **'Nothing here yet. Search for something above.'**
  String get youtubeFeedEmpty;

  /// Shown when a YouTube playlist preview has nothing to play
  ///
  /// In en, this message translates to:
  /// **'This playlist has no playable tracks.'**
  String get youtubePreviewEmpty;

  /// Button that starts a YouTube playlist preview from the top
  ///
  /// In en, this message translates to:
  /// **'Play all'**
  String get youtubePreviewPlayAll;

  /// Name used for the account's liked videos, which YouTube does not expose as a playlist
  ///
  /// In en, this message translates to:
  /// **'Liked videos'**
  String get youtubeAccountLikedVideos;

  /// Track count under a YouTube playlist
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No tracks} =1{1 track} other{{count} tracks}}'**
  String youtubeAccountPlaylistTracks(int count);

  /// Button that imports a YouTube playlist into the local library
  ///
  /// In en, this message translates to:
  /// **'Import'**
  String get youtubeAccountImport;

  /// Button that adds new tracks from an already imported YouTube playlist
  ///
  /// In en, this message translates to:
  /// **'Sync'**
  String get youtubeAccountSync;

  /// Button that syncs every linked playlist
  ///
  /// In en, this message translates to:
  /// **'Sync all imported playlists'**
  String get youtubeAccountSyncAll;

  /// Explains the additive sync behaviour
  ///
  /// In en, this message translates to:
  /// **'Syncing only adds tracks. Nothing is ever removed from your playlists.'**
  String get youtubeAccountSyncHint;

  /// Snackbar after importing a YouTube playlist
  ///
  /// In en, this message translates to:
  /// **'Imported {count} tracks from {name}'**
  String youtubeAccountImportDone(int count, String name);

  /// Snackbar after a playlist sync added tracks
  ///
  /// In en, this message translates to:
  /// **'Added {count} new tracks to {name}'**
  String youtubeAccountSyncDone(int count, String name);

  /// Snackbar when a sync found nothing new
  ///
  /// In en, this message translates to:
  /// **'{name} is up to date'**
  String youtubeAccountSyncUpToDate(String name);

  /// Shown when a playlist exceeded the per-import track limit
  ///
  /// In en, this message translates to:
  /// **'Only the first {count} new tracks were added. Sync again for the rest.'**
  String youtubeAccountSyncLimited(int count);

  /// Shown when a YouTube playlist turned out to be empty or unplayable
  ///
  /// In en, this message translates to:
  /// **'That playlist has no playable tracks.'**
  String get youtubeAccountPlaylistEmpty;

  /// Shown when the account playlist list fails to load
  ///
  /// In en, this message translates to:
  /// **'Could not load your playlists.'**
  String get youtubeAccountLoadFailed;

  /// Button that retries a failed account request
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get youtubeAccountTryAgain;

  /// A YouTube request failed at the network level
  ///
  /// In en, this message translates to:
  /// **'Could not reach YouTube. Check your connection and try again.'**
  String get youtubeAccountErrorNetwork;

  /// The stored cookies are missing or were rejected
  ///
  /// In en, this message translates to:
  /// **'Your YouTube session is no longer valid. Sign in again.'**
  String get youtubeAccountErrorUnauthorized;

  /// The YouTube response could not be read
  ///
  /// In en, this message translates to:
  /// **'YouTube returned an unexpected response.'**
  String get youtubeAccountErrorResponse;

  /// YouTube answered with a throttling status
  ///
  /// In en, this message translates to:
  /// **'YouTube is limiting requests right now. Try again in a few minutes.'**
  String get youtubeAccountErrorRateLimited;

  /// The OS keychain refused to store the session
  ///
  /// In en, this message translates to:
  /// **'Could not store the session securely on this device.'**
  String get youtubeAccountErrorStorage;

  /// Fallback for an unexpected account request failure
  ///
  /// In en, this message translates to:
  /// **'Could not reach your YouTube account.'**
  String get youtubeAccountErrorGeneric;

  /// Playlist option that pulls new tracks from the linked YouTube playlist
  ///
  /// In en, this message translates to:
  /// **'Sync from YouTube'**
  String get playlistSyncFromYoutube;

  /// App bar title for the Batch Replace screen
  ///
  /// In en, this message translates to:
  /// **'Batch Replace'**
  String get batchReplaceTitle;

  /// Explanation at the top of the Batch Replace screen
  ///
  /// In en, this message translates to:
  /// **'Pick a folder to compare against your library. Songs whose files match will be proposed for replacement.'**
  String get batchReplaceIntro;

  /// Label above the chosen comparison folder path
  ///
  /// In en, this message translates to:
  /// **'Folder to compare'**
  String get batchReplaceFolderLabel;

  /// Shown where the comparison folder path goes before one is picked
  ///
  /// In en, this message translates to:
  /// **'No folder selected'**
  String get batchReplaceNoFolder;

  /// Button that opens the folder picker
  ///
  /// In en, this message translates to:
  /// **'Choose folder'**
  String get batchReplaceChooseFolder;

  /// Button that replaces the already chosen comparison folder
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get batchReplaceChangeFolder;

  /// Toggle for reading nested folders during the comparison
  ///
  /// In en, this message translates to:
  /// **'Include subfolders'**
  String get batchReplaceSubfolders;

  /// Warning when the chosen comparison folder is one the library already scans
  ///
  /// In en, this message translates to:
  /// **'That folder is already part of your library. Pick a folder outside it.'**
  String get batchReplaceInsideLibrary;

  /// Progress phase while the comparison folder is being listed
  ///
  /// In en, this message translates to:
  /// **'Listing files'**
  String get batchReplacePhaseListing;

  /// Progress phase while tags are read from the comparison folder
  ///
  /// In en, this message translates to:
  /// **'Reading tags'**
  String get batchReplacePhaseReading;

  /// Progress phase while the confirmed replacements are applied
  ///
  /// In en, this message translates to:
  /// **'Replacing songs'**
  String get batchReplacePhaseReplacing;

  /// Shown once the user has asked to stop a running batch replace
  ///
  /// In en, this message translates to:
  /// **'Stopping'**
  String get batchReplaceStopping;

  /// Error shown when the comparison folder cannot be read
  ///
  /// In en, this message translates to:
  /// **'Could not compare that folder: {error}'**
  String batchReplaceCompareError(Object error);

  /// Summary of how many songs the comparison proposed to replace
  ///
  /// In en, this message translates to:
  /// **'{count} songs matched'**
  String batchReplaceMatched(int count);

  /// Summary of how much was compared
  ///
  /// In en, this message translates to:
  /// **'Compared {files} files against {songs} library songs'**
  String batchReplaceCompared(int files, int songs);

  /// Selects every proposed replacement
  ///
  /// In en, this message translates to:
  /// **'Select all'**
  String get batchReplaceSelectAll;

  /// Clears the selection of proposed replacements
  ///
  /// In en, this message translates to:
  /// **'Select none'**
  String get batchReplaceSelectNone;

  /// How confident the match is, as a percentage
  ///
  /// In en, this message translates to:
  /// **'{percent}%'**
  String batchReplaceConfidence(int percent);

  /// Match signal: both files carry the same title tag
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get batchReplaceSignalTitle;

  /// Match signal: the two file names read the same
  ///
  /// In en, this message translates to:
  /// **'File name'**
  String get batchReplaceSignalFilename;

  /// Match signal: both files carry the same artist
  ///
  /// In en, this message translates to:
  /// **'Artist'**
  String get batchReplaceSignalArtist;

  /// Match signal: both files carry the same album
  ///
  /// In en, this message translates to:
  /// **'Album'**
  String get batchReplaceSignalAlbum;

  /// Match signal: both files report the same duration
  ///
  /// In en, this message translates to:
  /// **'Length'**
  String get batchReplaceSignalDuration;

  /// Warning on a proposal whose two files report different lengths
  ///
  /// In en, this message translates to:
  /// **'length differs'**
  String get batchReplaceLengthDiffers;

  /// Heading for the files in the folder that no library song claimed
  ///
  /// In en, this message translates to:
  /// **'{count} files matched nothing'**
  String batchReplaceUnmatched(int count);

  /// Overflow indicator for unmatched files not listed
  ///
  /// In en, this message translates to:
  /// **'and {count} more'**
  String batchReplaceAndMore(int count);

  /// Re-runs the comparison after the library changed
  ///
  /// In en, this message translates to:
  /// **'Compare again'**
  String get batchReplaceCompareAgain;

  /// Title shown when the comparison proposed nothing
  ///
  /// In en, this message translates to:
  /// **'No matches'**
  String get batchReplaceNoMatchesTitle;

  /// Body shown when the comparison proposed nothing
  ///
  /// In en, this message translates to:
  /// **'None of the {files} files in that folder looked like songs already in your library.'**
  String batchReplaceNoMatchesMessage(int files);

  /// Warning when Replace is pressed with no proposal selected
  ///
  /// In en, this message translates to:
  /// **'Nothing is selected'**
  String get batchReplaceNothingSelected;

  /// Title of the question asked before a batch replace writes over existing files
  ///
  /// In en, this message translates to:
  /// **'Files already exist'**
  String get batchReplaceCollisionTitle;

  /// Body of the question asked before a batch replace writes over existing files
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{One replacement file already exists where it would be copied. Replace it or skip it?} other{{count} replacement files already exist where they would be copied. Replace them or skip them?}}'**
  String batchReplaceCollisionMessage(int count);

  /// Answers the collision question by overwriting the existing files
  ///
  /// In en, this message translates to:
  /// **'Replace'**
  String get batchReplaceCollisionReplace;

  /// Answers the collision question by leaving the existing files alone
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get batchReplaceCollisionSkip;

  /// Title of the sheet choosing how the batch replacement runs
  ///
  /// In en, this message translates to:
  /// **'Replace songs'**
  String get batchReplaceOptionsTitle;

  /// Section label for how the replacement files arrive
  ///
  /// In en, this message translates to:
  /// **'New files'**
  String get batchReplaceTransportSection;

  /// Option that copies the replacement file into the library
  ///
  /// In en, this message translates to:
  /// **'Copy into the library'**
  String get batchReplaceTransportCopy;

  /// Description under the copy-into-library option
  ///
  /// In en, this message translates to:
  /// **'The folder you compared keeps its copies'**
  String get batchReplaceTransportCopyHint;

  /// Option that moves the replacement file into the library
  ///
  /// In en, this message translates to:
  /// **'Move into the library'**
  String get batchReplaceTransportMove;

  /// Description under the move-into-library option
  ///
  /// In en, this message translates to:
  /// **'The folder you compared loses the files that were used'**
  String get batchReplaceTransportMoveHint;

  /// Section label for what happens to the replaced files
  ///
  /// In en, this message translates to:
  /// **'Old files'**
  String get batchReplaceOriginalSection;

  /// Option that leaves the replaced files on disk but out of the library
  ///
  /// In en, this message translates to:
  /// **'Keep them, hidden'**
  String get batchReplaceOriginalHide;

  /// Description under the keep-hidden option
  ///
  /// In en, this message translates to:
  /// **'The files stay on disk, out of the library'**
  String get batchReplaceOriginalHideHint;

  /// Option that deletes the replaced files from disk
  ///
  /// In en, this message translates to:
  /// **'Delete them'**
  String get batchReplaceOriginalDelete;

  /// Description under the delete option
  ///
  /// In en, this message translates to:
  /// **'The files are deleted from disk for good'**
  String get batchReplaceOriginalDeleteHint;

  /// Button that starts the replacement for the selected count
  ///
  /// In en, this message translates to:
  /// **'Replace {count} songs'**
  String batchReplaceRun(int count);

  /// Title of the confirmation before deleting replaced files
  ///
  /// In en, this message translates to:
  /// **'Delete the old files?'**
  String get batchReplaceDeleteTitle;

  /// Body of the confirmation before deleting replaced files
  ///
  /// In en, this message translates to:
  /// **'{count} original files will be deleted from disk. This cannot be undone.'**
  String batchReplaceDeleteMessage(int count);

  /// Confirms deleting the replaced files
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get batchReplaceDeleteConfirm;

  /// Title of the dialog reporting what the batch replacement did
  ///
  /// In en, this message translates to:
  /// **'Batch replace'**
  String get batchReplaceOutcomeTitle;

  /// Result message when every replacement succeeded
  ///
  /// In en, this message translates to:
  /// **'Replaced {count} songs.'**
  String batchReplaceOutcomeDone(int count);

  /// Result message when some replacements failed
  ///
  /// In en, this message translates to:
  /// **'Replaced {count} songs, {failed} could not be replaced.'**
  String batchReplaceOutcomeDoneFailed(int count, int failed);

  /// Result message when the batch was stopped early
  ///
  /// In en, this message translates to:
  /// **'Stopped after replacing {count} songs.'**
  String batchReplaceOutcomeStopped(int count);

  /// Result message when the batch was stopped early with failures
  ///
  /// In en, this message translates to:
  /// **'Stopped after replacing {count} songs, {failed} could not be replaced.'**
  String batchReplaceOutcomeStoppedFailed(int count, int failed);

  /// Shown for a replacement that failed for a reason the file system reported
  ///
  /// In en, this message translates to:
  /// **'{error}'**
  String batchReplaceFailureError(Object error);

  /// Title of the Batch Replace Songs row in Library settings
  ///
  /// In en, this message translates to:
  /// **'Batch Replace Songs'**
  String get settingsSearchBatchReplaceTitle;

  /// Subtitle of the Batch Replace Songs row in Library settings
  ///
  /// In en, this message translates to:
  /// **'Swap songs for better files from another folder'**
  String get settingsSearchBatchReplaceSubtitle;

  /// Storage category for Wispie-generated cache files.
  ///
  /// In en, this message translates to:
  /// **'wispie cache'**
  String get storageWispieCacheTitle;

  /// Explains that the Wispie cache can be rebuilt and does not contain user data.
  ///
  /// In en, this message translates to:
  /// **'Rebuilt on demand. Nothing here is your data.'**
  String get storageWispieCacheSubtitle;

  /// Action that removes unused or oversized cache files.
  ///
  /// In en, this message translates to:
  /// **'Clean up'**
  String get storageCleanCacheAction;

  /// Confirmation dialog title for cleaning the cache.
  ///
  /// In en, this message translates to:
  /// **'Clean up cache?'**
  String get storageCleanCacheTitle;

  /// Confirmation details describing which cache files will be removed.
  ///
  /// In en, this message translates to:
  /// **'Deletes cached files nothing refers to, empty files, and anything over its size limit. Everything is rebuilt when needed.'**
  String get storageCleanCacheBody;

  /// Success message after cleaning the cache; {size} is the amount of storage reclaimed.
  ///
  /// In en, this message translates to:
  /// **'Cleaned {size}'**
  String storageCleanCacheSuccess(String size);

  /// Status shown when the cache-cleaning operation has nothing to remove.
  ///
  /// In en, this message translates to:
  /// **'Cache is already tidy'**
  String get storageCleanCacheNothing;

  /// Error message when cache cleaning fails; {error} contains the failure detail.
  ///
  /// In en, this message translates to:
  /// **'Error cleaning cache: {error}'**
  String storageCleanCacheError(String error);

  /// Size label shown when a cache bucket contains no data.
  ///
  /// In en, this message translates to:
  /// **'Empty'**
  String get storageCacheEmpty;

  /// Confirmation dialog title for clearing a cache category; {name} is the category name.
  ///
  /// In en, this message translates to:
  /// **'Clear {name}?'**
  String storageClearBucketTitle(String name);

  /// Confirmation detail explaining that cleared bucket files will be rebuilt when needed.
  ///
  /// In en, this message translates to:
  /// **'These files are rebuilt the next time they are needed.'**
  String get storageClearBucketBody;

  /// Success message after clearing a cache category; {name} is the category name.
  ///
  /// In en, this message translates to:
  /// **'Cleared {name}'**
  String storageClearBucketSuccess(String name);

  /// Confirmation dialog title for clearing the entire Wispie cache.
  ///
  /// In en, this message translates to:
  /// **'Clear wispie cache?'**
  String get storageClearWispieCacheTitle;

  /// Confirmation detail explaining that clearing cache leaves the library and statistics intact.
  ///
  /// In en, this message translates to:
  /// **'Every cached file is deleted and rebuilt when needed. Your library, playlists and statistics are untouched.'**
  String get storageClearWispieCacheBody;

  /// Success message shown after the Wispie cache has been cleared.
  ///
  /// In en, this message translates to:
  /// **'wispie cache cleared'**
  String get storageClearWispieCacheSuccess;

  /// Storage category for artwork downloaded from online sources.
  ///
  /// In en, this message translates to:
  /// **'Downloaded Artwork'**
  String get storageRemoteArtTitle;

  /// Explains that this artwork is fetched online for themes.
  ///
  /// In en, this message translates to:
  /// **'Artwork fetched online for themes'**
  String get storageRemoteArtSubtitle;

  /// Storage category for cover images used in media notifications.
  ///
  /// In en, this message translates to:
  /// **'Notification Art'**
  String get storageNotificationCacheTitle;

  /// Explains that the notification cache stores square cover images.
  ///
  /// In en, this message translates to:
  /// **'Square covers for the media notification'**
  String get storageNotificationCacheSubtitle;

  /// Storage category for cached online pages and feed data.
  ///
  /// In en, this message translates to:
  /// **'Online Pages'**
  String get storageYoutubeCacheTitle;

  /// Explains that cached YouTube pages and the home feed are stored here.
  ///
  /// In en, this message translates to:
  /// **'Cached YouTube pages and the home feed'**
  String get storageYoutubeCacheSubtitle;

  /// Backup location label; {path} is the folder where backups are saved.
  ///
  /// In en, this message translates to:
  /// **'Saved in {path}'**
  String storageBackupsLocation(String path);

  /// Name a generated Quick Picks mix is saved under when it is first created; Flutter and the desktop client both pass it to the core. A renamed mix keeps its own name.
  ///
  /// In en, this message translates to:
  /// **'Quick Picks'**
  String get recommendationMixQuickPicks;

  /// Description saved with a new Quick Picks mix, shown under its name on Home.
  ///
  /// In en, this message translates to:
  /// **'Personalized for you right now.'**
  String get recommendationMixQuickPicksDescription;

  /// Name a generated Top Hits mix is saved under when it is first created; Flutter and the desktop client both pass it to the core. A renamed mix keeps its own name.
  ///
  /// In en, this message translates to:
  /// **'Top Hits'**
  String get recommendationMixTopHits;

  /// Description saved with a new Top Hits mix, shown under its name on Home.
  ///
  /// In en, this message translates to:
  /// **'Your all-time favorites.'**
  String get recommendationMixTopHitsDescription;

  /// Name a generated Fresh Finds mix is saved under when it is first created; Flutter and the desktop client both pass it to the core. A renamed mix keeps its own name.
  ///
  /// In en, this message translates to:
  /// **'Fresh Finds'**
  String get recommendationMixFreshFinds;

  /// Description saved with a new Fresh Finds mix, shown under its name on Home.
  ///
  /// In en, this message translates to:
  /// **'Newly added to your library.'**
  String get recommendationMixFreshFindsDescription;

  /// Name a generated Forgotten Favorites mix is saved under when it is first created; Flutter and the desktop client both pass it to the core. A renamed mix keeps its own name.
  ///
  /// In en, this message translates to:
  /// **'Forgotten Favorites'**
  String get recommendationMixForgottenFavorites;

  /// Description saved with a new Forgotten Favorites mix, shown under its name on Home.
  ///
  /// In en, this message translates to:
  /// **'Songs you haven\'t heard in a while.'**
  String get recommendationMixForgottenFavoritesDescription;

  /// Name a generated Quick Refresh mix is saved under when it is first created; Flutter and the desktop client both pass it to the core. A renamed mix keeps its own name.
  ///
  /// In en, this message translates to:
  /// **'Quick Refresh'**
  String get recommendationMixQuickRefresh;

  /// Description saved with a new Quick Refresh mix, shown under its name on Home.
  ///
  /// In en, this message translates to:
  /// **'Give these tracks another spin.'**
  String get recommendationMixQuickRefreshDescription;

  /// Name a generated Artist Mix mix is saved under when it is first created; Flutter and the desktop client both pass it to the core. A renamed mix keeps its own name.
  ///
  /// In en, this message translates to:
  /// **'Artist Mix'**
  String get recommendationMixArtistMix;

  /// Description saved with a new Artist Mix mix, shown under its name on Home. The mix centers on one artist and mixes in related artists.
  ///
  /// In en, this message translates to:
  /// **'An artist you love, plus the ones you play alongside them.'**
  String get recommendationMixArtistMixDescription;

  /// Name a generated On Repeat mix (the songs played most over the last few weeks) is saved under; Flutter and the desktop client both pass it to the core. A renamed mix keeps its own name.
  ///
  /// In en, this message translates to:
  /// **'On Repeat'**
  String get recommendationMixOnRepeat;

  /// Description saved with the On Repeat mix, shown under its name on Home.
  ///
  /// In en, this message translates to:
  /// **'The songs you keep coming back to lately.'**
  String get recommendationMixOnRepeatDescription;

  /// Name a generated Deep Cuts mix (library songs never played that sit close to the listener's taste) is saved under; Flutter and the desktop client both pass it to the core. A renamed mix keeps its own name.
  ///
  /// In en, this message translates to:
  /// **'Deep Cuts'**
  String get recommendationMixDeepCuts;

  /// Description saved with the Deep Cuts mix, shown under its name on Home.
  ///
  /// In en, this message translates to:
  /// **'Songs you haven\'t played yet that fit your taste.'**
  String get recommendationMixDeepCutsDescription;

  /// Name a generated Right Now mix (songs the listener tends to play at the current time of day; rebuilt as the day moves on) is saved under; Flutter and the desktop client both pass it to the core. A renamed mix keeps its own name.
  ///
  /// In en, this message translates to:
  /// **'Right Now'**
  String get recommendationMixRightNow;

  /// Description saved with the Right Now mix, shown under its name on Home.
  ///
  /// In en, this message translates to:
  /// **'Picked for what you usually play at this time of day.'**
  String get recommendationMixRightNowDescription;

  /// Name a generated Keep Going mix (songs similar to the listener's latest listening session) is saved under; Flutter and the desktop client both pass it to the core. A renamed mix keeps its own name.
  ///
  /// In en, this message translates to:
  /// **'Keep Going'**
  String get recommendationMixKeepGoing;

  /// Description saved with the Keep Going mix, shown under its name on Home.
  ///
  /// In en, this message translates to:
  /// **'More like what you played last.'**
  String get recommendationMixKeepGoingDescription;

  /// Home section heading above the albums played in the last seven days
  ///
  /// In en, this message translates to:
  /// **'This week'**
  String get homeThisWeek;

  /// Home section heading above the albums played in the thirty days before the last seven
  ///
  /// In en, this message translates to:
  /// **'Earlier'**
  String get homeEarlier;

  /// Tooltip for the play button beside a row of albums on Home; it plays all of them shuffled
  ///
  /// In en, this message translates to:
  /// **'Shuffle these albums'**
  String get homeShuffleAlbums;

  /// Accessibility label for the strip of letters beside the alphabetical song list
  ///
  /// In en, this message translates to:
  /// **'Jump to letter'**
  String get libraryAlphabetRail;

  /// Number of albums in a Home section or in the library's Albums tab
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 album} other{{count} albums}}'**
  String libraryAlbumCount(int count);

  /// Number of artists shown above the library's Artists tab
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 artist} other{{count} artists}}'**
  String libraryArtistCount(int count);

  /// Tooltip for the button and the next song at the bottom of the player, both of which open the queue
  ///
  /// In en, this message translates to:
  /// **'Open queue'**
  String get playerOpenQueue;

  /// Quiet word in front of the title of the song that plays after this one, at the bottom of the player
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get playerNextLabel;

  /// Time until the playing song ends, shown under its title on the player's queue page
  ///
  /// In en, this message translates to:
  /// **'{time} left'**
  String playerTimeLeft(String time);

  /// Tooltip for the current lyric line on the player, which opens the full lyrics
  ///
  /// In en, this message translates to:
  /// **'Open lyrics'**
  String get playerOpenLyrics;

  /// Tooltip for the arrow on the queue page, and the lit lyrics button, both of which return to the cover
  ///
  /// In en, this message translates to:
  /// **'Back to player'**
  String get playerBackToPlayer;

  /// Action under the queue that saves the current song and everything after it as a new playlist
  ///
  /// In en, this message translates to:
  /// **'Save as playlist'**
  String get queueSaveAsPlaylist;

  /// Heading of the listening overview on the profile page
  ///
  /// In en, this message translates to:
  /// **'Last 30 days'**
  String get profileThisMonth;

  /// Heading above the covers of the most played songs of the last 30 days on the profile page
  ///
  /// In en, this message translates to:
  /// **'Most played'**
  String get profileTopSongs;

  /// Short label of the song menu tile that opens the playlist picker
  ///
  /// In en, this message translates to:
  /// **'Playlist'**
  String get songMenuPlaylistTile;

  /// Tip in the selection bar while exactly one song is selected
  ///
  /// In en, this message translates to:
  /// **'Hold another song to select everything in between'**
  String get bulkRangeHint;

  /// Tooltip of the menu button on the player's queue page, holding save, shuffle and clear
  ///
  /// In en, this message translates to:
  /// **'Queue options'**
  String get playerQueueOptions;

  /// Tab on an artist page listing the artist's most played songs
  ///
  /// In en, this message translates to:
  /// **'Most played'**
  String get detailMostPlayed;

  /// Tab on an artist page listing every song by the artist
  ///
  /// In en, this message translates to:
  /// **'All songs'**
  String get detailAllSongs;

  /// Tooltip of the button on an album, artist or playlist page that opens its actions, such as sorting and changing the cover
  ///
  /// In en, this message translates to:
  /// **'More options'**
  String get detailMoreOptions;

  /// Two short facts on one line of an album or artist page, such as an artist and a year, or an album count and a song count
  ///
  /// In en, this message translates to:
  /// **'{first}, {second}'**
  String detailFactPair(String first, String second);

  /// Label of the last tab in the bottom bar and title of its page: the listener's own stats and most played songs
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get shellNavYou;

  /// Small label on the Home card that resumes the current queue, above the album name
  ///
  /// In en, this message translates to:
  /// **'Keep listening'**
  String get homeKeepListening;

  /// How much of the current queue is still to come, on the Home card that resumes it
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Last song} =1{1 song left} other{{count} songs left}}'**
  String homeSongsLeft(int count);

  /// Heading on Home above the songs played most recently
  ///
  /// In en, this message translates to:
  /// **'Played last'**
  String get homePlayedLast;

  /// Explains the Keep listening block in the list where the listener arranges Home
  ///
  /// In en, this message translates to:
  /// **'Resume what was playing'**
  String get homeSectionKeepListeningSubtitle;

  /// Explains the Played last block in the list where the listener arranges Home
  ///
  /// In en, this message translates to:
  /// **'Your most recent songs'**
  String get homeSectionPlayedLastSubtitle;

  /// Small heading in the side menu above the pages about past listening
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get drawerGroupHistory;

  /// Small heading in the side menu above the sleep timer and settings
  ///
  /// In en, this message translates to:
  /// **'App'**
  String get drawerGroupApp;

  /// State shown beside Sleep Timer in the side menu when no timer is running
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get drawerSleepOff;

  /// State shown beside Sleep Timer in the side menu while a timer is running
  ///
  /// In en, this message translates to:
  /// **'On'**
  String get drawerSleepOn;

  /// Caption under a rank such as #2 in the song info panel: how this song ranks by plays in the library
  ///
  /// In en, this message translates to:
  /// **'most played'**
  String get songMenuStatRank;

  /// Song menu row that opens the choice between hiding a song and deleting its file
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get songMenuRemove;

  /// Heading of the page that asks how to remove a song
  ///
  /// In en, this message translates to:
  /// **'Remove this song?'**
  String get songMenuRemoveTitle;

  /// Choice to take a song out of the library while keeping its file
  ///
  /// In en, this message translates to:
  /// **'Hide from library'**
  String get songMenuHide;

  /// Explains what hiding a song from the library means
  ///
  /// In en, this message translates to:
  /// **'The file stays on your phone'**
  String get songMenuHideDetail;

  /// Choice to delete a song file from the device for good
  ///
  /// In en, this message translates to:
  /// **'Delete file'**
  String get songMenuDeleteFile;

  /// Warns that deleting a song file is permanent
  ///
  /// In en, this message translates to:
  /// **'Gone for good, cannot be undone'**
  String get songMenuDeleteFileDetail;

  /// Button that leaves the remove page without removing the song
  ///
  /// In en, this message translates to:
  /// **'Keep it'**
  String get songMenuKeep;

  /// Under the Move to folder row of the song editor: the folder the file is in now
  ///
  /// In en, this message translates to:
  /// **'Now in {folder}'**
  String metadataCurrentFolder(String folder);
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['de', 'en', 'es', 'fr', 'pt'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when language+country codes are specified.
  switch (locale.languageCode) {
    case 'pt':
      {
        switch (locale.countryCode) {
          case 'PT':
            return AppLocalizationsPtPt();
        }
        break;
      }
  }

  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'de':
      return AppLocalizationsDe();
    case 'en':
      return AppLocalizationsEn();
    case 'es':
      return AppLocalizationsEs();
    case 'fr':
      return AppLocalizationsFr();
    case 'pt':
      return AppLocalizationsPt();
  }

  throw FlutterError(
      'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
      'an issue with the localizations generation tool. Please file an issue '
      'on GitHub with a reproducible sample app and the gen-l10n configuration '
      'that was used.');
}

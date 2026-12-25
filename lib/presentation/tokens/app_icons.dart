import 'package:hugeicons/hugeicons.dart';

/// The app's icon type. Hugeicons are SVG path-data (`List<List<dynamic>>`),
/// not font glyphs, so this is *not* [IconData] — render it with [AppIcon]
/// (see `components/app_icon.dart`), never Flutter's [Icon].
typedef AppIconData = List<List<dynamic>>;

/// The app's iconography, by meaning. The everyday glyphs are drawn for wispie
/// with one round pen; Hugeicons fills in the rare ones.
///
/// An element with a `role` is not stroked with the caller's width: `solid` is
/// filled, `line` keeps its own stroke, `cut` is left out of the shapes under
/// it and `blush` is the ghost's cheeks.
abstract final class AppIcons {
  static const AppIconData play = [
    [
      'path',
      {
        'd': 'M7 4.5l12.5 7.5L7 19.5z',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData pause = HugeIcons.strokeRoundedPause;
  static const AppIconData stop = HugeIcons.strokeRoundedStop;
  static const AppIconData playCircle = HugeIcons.strokeRoundedPlayCircle;
  static const AppIconData skipNext = HugeIcons.strokeRoundedNext;
  static const AppIconData skipPrevious = HugeIcons.strokeRoundedPrevious;
  static const AppIconData repeat = [
    [
      'path',
      {
        'd':
            'M4 11V9c0-2 1-3 3-3h13M17 3l3 3-3 3M20 13v2c0 2-1 3-3 3H4M7 15l-3 3 3 3',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData repeatOne = [
    [
      'path',
      {
        'd':
            'M4 11V9c0-2 1-3 3-3h13M17 3l3 3-3 3M20 13v2c0 2-1 3-3 3H4M7 15l-3 3 3 3M11 10.5l1.5-1v5',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData shuffle = [
    [
      'path',
      {
        'd':
            'M3 7h3.5c5 0 6 10 11 10H21M3 17h3.5c5 0 6-10 11-10H21M18 4l3 3-3 3M18 14l3 3-3 3',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData volumeUp = HugeIcons.strokeRoundedVolumeHigh;
  static const AppIconData volumeDown = HugeIcons.strokeRoundedVolumeLow;
  static const AppIconData volumeOff = HugeIcons.strokeRoundedVolumeOff;
  static const AppIconData queue = [
    [
      'path',
      {
        'd': 'M4 6h16M4 12h16M4 18h9',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData queuePlayNext = [
    [
      'path',
      {
        'd': 'M5 5l10 7-10 7zM19 5v14',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData playlist = [
    [
      'path',
      {
        'd': 'M4 6h16M4 12h16M4 18h9',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData playlistAdd = [
    [
      'path',
      {
        'd': 'M4 6h16M4 12h9M4 18h6M17.5 13v8M13.5 17h8',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData playlistRemove =
      HugeIcons.strokeRoundedPlayListRemove;
  static const AppIconData musicNote = HugeIcons.strokeRoundedMusicNote01;
  // Used for "no songs found" empty states, so it wants to read as *absence* —
  // a plain note in a square (now [library]) said the opposite.
  static const AppIconData musicOff = HugeIcons.strokeRoundedFolderOff;
  static const AppIconData album = [
    [
      'path',
      {
        'd': 'M4 17V4h13M7.5 7.5h13v13h-13zM14 12.5a1.5 1.5 0 1 0 .01 0',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  // A music note enclosed in a rounded square. This drives the Library nav tab,
  // the Library settings group, the library screen and the scan banner, so it
  // has to say "your music" at both tab and inline size — the book-shaped
  // glyphs it used before said "reading".
  //
  // One of the few enclosed glyphs kept on purpose (see the note above): the
  // enclosure is what distinguishes it from [musicNote], which is the bare
  // note.
  static const AppIconData library = HugeIcons.strokeRoundedMusicNoteSquare01;
  static const AppIconData libraryAdd = [
    [
      'path',
      {
        'd': 'M4 6h16M4 12h9M4 18h6M17.5 13v8M13.5 17h8',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  // Only used for the "Include Videos" filter, so it wants to read as video
  // rather than as a second library.
  static const AppIconData videoLibrary = HugeIcons.strokeRoundedVideo01;
  static const AppIconData collectionsBookmark =
      HugeIcons.strokeRoundedBookmark02;
  static const AppIconData home = [
    [
      'path',
      {
        'd': 'M4 11.5L12 4l8 7.5V20H4zM9.5 15.5q2.5 2 5 0',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData person = [
    [
      'path',
      {
        'd': 'M12 4a4 4 0 1 0 .01 0M4.5 20.5c0-9 15-9 15 0',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData personAdd = HugeIcons.strokeRoundedUserAdd01;
  static const AppIconData search = [
    [
      'path',
      {
        'd': 'M10.5 4a6.5 6.5 0 1 0 .01 0M15.5 15.5L20.5 20.5',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData searchOff = HugeIcons.strokeRoundedSearchRemove;
  static const AppIconData manageSearch = HugeIcons.strokeRoundedSearchList01;
  static const AppIconData imageSearch = HugeIcons.strokeRoundedSearchVisual;
  static const AppIconData travelExplore = HugeIcons.strokeRoundedGlobalSearch;
  static const AppIconData explore = HugeIcons.strokeRoundedCompass;
  static const AppIconData settings = [
    [
      'path',
      {
        'd':
            'M4 7h9M17 7h3M4 17h3M11 17h9M15 4.8a2.2 2.2 0 1 0 .01 0M9 14.8a2.2 2.2 0 1 0 .01 0',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData more = [
    [
      'path',
      {
        'd': 'M5 12h.01M12 12h.01M19 12h.01',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round',
        'strokeWidth': '3.6',
        'role': 'line'
      }
    ],
  ];
  static const AppIconData moreVert = [
    [
      'path',
      {
        'd': 'M5 12h.01M12 12h.01M19 12h.01',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round',
        'strokeWidth': '3.6',
        'role': 'line'
      }
    ],
  ];
  static const AppIconData close = [
    [
      'path',
      {
        'd': 'M6 6l12 12M18 6L6 18',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData tick = [
    [
      'path',
      {
        'd': 'M5 12.5l4.5 4.5L19 7.5',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData checkCircle =
      HugeIcons.strokeRoundedCheckmarkCircle02;
  static const AppIconData circle = HugeIcons.strokeRoundedCircle;
  static const AppIconData add = [
    [
      'path',
      {
        'd': 'M12 4v16M4 12h16',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData minus = HugeIcons.strokeRoundedMinusSign;
  static const AppIconData arrowBack = [
    [
      'path',
      {
        'd': 'M15 5l-7 7 7 7',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData arrowForward = [
    [
      'path',
      {'d': 'M9 5l7 7-7 7', 'strokeLinecap': 'round', 'strokeLinejoin': 'round'}
    ],
  ];
  static const AppIconData chevronRight = [
    [
      'path',
      {
        'd': 'M9.5 6l6 6-6 6',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData arrowDown = [
    [
      'path',
      {
        'd': 'M5.5 9l6.5 6.5L18.5 9',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData arrowUp = [
    [
      'path',
      {
        'd': 'M5.5 15.5L12 9l6.5 6.5',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData refresh = [
    [
      'path',
      {
        'd': 'M19.5 12a7.5 7.5 0 1 1-2.5-5.5L20 9M20 4v5h-5',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData restore = HugeIcons.strokeRoundedArrowTurnBackward;
  // Bare heart, not FavouriteCircle: the enclosed variant filled its badge edge
  // to edge and was visibly the largest thing in the drawer.
  static const AppIconData favorite = [
    [
      'path',
      {
        'd':
            'M12 20C3 14 2.5 9.5 4.5 6.5 7 3.5 11 4.5 12 8c1-3.5 5-4.5 7.5-1.5 2 3 1.5 7.5-7.5 13.5z',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData heartBroken = [
    [
      'path',
      {
        'd':
            'M12 20C3 14 2.5 9.5 4.5 6.5 7 3.5 11 4.5 12 8c1-3.5 5-4.5 7.5-1.5 2 3 1.5 7.5-7.5 13.5zM12 8l-2 3.5 3.5 2L12 17',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData star = HugeIcons.strokeRoundedStar;
  static const AppIconData pushPin = HugeIcons.strokeRoundedPin;
  static const AppIconData folder = [
    [
      'path',
      {
        'd': 'M3.5 19V5.5h6l2 2.5h9v11z',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData folderOff = HugeIcons.strokeRoundedFolderBlock;
  static const AppIconData folderAdd = HugeIcons.strokeRoundedFolderAdd;
  static const AppIconData folderMove = [
    [
      'path',
      {
        'd': 'M3.5 6h6l2 2.5h9V19h-17zM9 13.7h6M12.8 11.3l2.4 2.4-2.4 2.4',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData folderZip = HugeIcons.strokeRoundedFolderZip;
  static const AppIconData save = HugeIcons.strokeRoundedFloppyDisk;
  static const AppIconData download = HugeIcons.strokeRoundedDownload01;
  static const AppIconData upload = HugeIcons.strokeRoundedUpload01;
  static const AppIconData cloudUpload = HugeIcons.strokeRoundedCloudUpload;
  static const AppIconData softwareUpdate = HugeIcons.strokeRoundedCloudUpload;
  static const AppIconData storage = HugeIcons.strokeRoundedDatabase;
  static const AppIconData dataUsage = HugeIcons.strokeRoundedPieChart;
  static const AppIconData dataObject = HugeIcons.strokeRoundedSourceCode;
  static const AppIconData copy = HugeIcons.strokeRoundedCopy01;
  static const AppIconData fingerprint = HugeIcons.strokeRoundedFingerprintScan;
  static const AppIconData linkOff = HugeIcons.strokeRoundedUnlink01;
  static const AppIconData merge = HugeIcons.strokeRoundedGitMerge;
  static const AppIconData swapHoriz =
      HugeIcons.strokeRoundedArrowDataTransferHorizontal;
  static const AppIconData swapVert =
      HugeIcons.strokeRoundedArrowDataTransferVertical;
  static const AppIconData syncAlt =
      HugeIcons.strokeRoundedArrowDataTransferHorizontal;
  static const AppIconData share = [
    [
      'path',
      {
        'd': 'M12 15V3.5M7.5 8L12 3.5 16.5 8M5 13v7h14v-7',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData openInNew = HugeIcons.strokeRoundedLinkSquare01;
  static const AppIconData clock = [
    [
      'path',
      {
        'd': 'M12 3.5a8.5 8.5 0 1 0 .01 0M12 7.5V12l3.5 2',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData timer = HugeIcons.strokeRoundedTimer01;
  static const AppIconData bedtime = [
    [
      'path',
      {
        'd': 'M19.5 14.5A8 8 0 1 1 9.5 4.5a6.5 6.5 0 0 0 10 10z',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData hourglass = HugeIcons.strokeRoundedTimer01;
  static const AppIconData analytics = [
    [
      'path',
      {
        'd': 'M5 20v-7M12 20V4M19 20V10',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData graphicEq = HugeIcons.strokeRoundedAudioWave01;
  static const AppIconData waves = HugeIcons.strokeRoundedAudioWave02;
  static const AppIconData blur = HugeIcons.strokeRoundedBlur;
  static const AppIconData tune = HugeIcons.strokeRoundedPreferenceHorizontal;
  static const AppIconData filterList = HugeIcons.strokeRoundedFilterHorizontal;
  static const AppIconData sort = [
    [
      'path',
      {
        'd': 'M7 4v16M3.5 16.5L7 20l3.5-3.5M14 6h7M14 12h5M14 18h3',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData viewList =
      HugeIcons.strokeRoundedLeftToRightListBullet;
  static const AppIconData gridView = HugeIcons.strokeRoundedGrid;
  static const AppIconData palette = HugeIcons.strokeRoundedColors;
  static const AppIconData autoAwesome = HugeIcons.strokeRoundedSparkles;
  static const AppIconData autoFix = HugeIcons.strokeRoundedMagicWand01;
  static const AppIconData edit = [
    [
      'path',
      {
        'd': 'M4.5 19.5l1-4.5L16 4.5l3.5 3.5L9 18.5z',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData delete = [
    [
      'path',
      {
        'd': 'M4.5 7h15M9 7V4.5h6V7M6.5 7l1 13h9l1-13',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData deleteForever = HugeIcons.strokeRoundedDelete03;
  static const AppIconData deleteSweep = HugeIcons.strokeRoundedDeleteThrow;
  static const AppIconData dragHandle = [
    [
      'path',
      {
        'd': 'M4.5 9.5h15M4.5 14.5h15',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData info = [
    [
      'path',
      {
        'd': 'M12 3.5a8.5 8.5 0 1 0 .01 0M12 11v5.5M12 7.6h.01',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData help = HugeIcons.strokeRoundedHelpCircle;
  static const AppIconData error = HugeIcons.strokeRoundedAlertCircle;
  static const AppIconData warning = HugeIcons.strokeRoundedAlert02;
  static const AppIconData security = HugeIcons.strokeRoundedShield01;
  static const AppIconData verified = HugeIcons.strokeRoundedCheckmarkBadge01;
  static const AppIconData visibilityOff = [
    [
      'path',
      {
        'd':
            'M3 12c4-7.5 14-7.5 18 0-4 7.5-14 7.5-18 0M12 9.5a2.5 2.5 0 1 0 .01 0M5 20L19 4',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData screenLock = HugeIcons.strokeRoundedSquareLock01;
  static const AppIconData touchApp = HugeIcons.strokeRoundedTap01;
  static const AppIconData flashOn = HugeIcons.strokeRoundedFlash;
  // Setting06 is a hexagon crossed by a slash — it reads as "prohibited", not
  // "miscellaneous".
  static const AppIconData misc = cog;
  static const AppIconData photoSize = HugeIcons.strokeRoundedImageCrop;
  static const AppIconData image = [
    [
      'path',
      {
        'd': 'M4 5h16v14H4zM4 16l5-4.5 4 3.5 3-2.5 4 3.5M15 9h.01',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData lyrics = [
    [
      'path',
      {
        'd': 'M4 6.5h16M4 12h16M4 17.5h9',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData subtitles = [
    [
      'path',
      {
        'd': 'M4 6.5h16M4 12h16M4 17.5h9',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData translate = HugeIcons.strokeRoundedTranslate;

  static const AppIconData upNext = [
    [
      'path',
      {
        'd': 'M4 6h16M4 11h9M4 16h6M16 19.5a2 2 0 1 1-.01 0M18 17.5v-6.5l3 1',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData cog = [
    [
      'path',
      {
        'd':
            'M12 8.8a3.2 3.2 0 1 0 .01 0M12 3v2.3M12 18.7V21M3 12h2.3M18.7 12H21M5.6 5.6l1.7 1.7M16.7 16.7l1.7 1.7M18.4 5.6l-1.7 1.7M7.3 16.7l-1.7 1.7',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData history = [
    [
      'path',
      {
        'd': 'M4.5 12a7.8 7.8 0 1 0 2.3-5.5L4 9M4 4.5V9h4.5M12 8v4.5l3 1.8',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData sessions = [
    [
      'path',
      {
        'd': 'M4 5h16v14H4zM10 9.5l5 2.7-5 2.8z',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];
  static const AppIconData youtube = [
    [
      'path',
      {
        'd':
            'M7 6h10a4 4 0 0 1 4 4v4a4 4 0 0 1-4 4H7a4 4 0 0 1-4-4v-4a4 4 0 0 1 4-4zM10 9.8l4.5 2.2-4.5 2.2z',
        'strokeLinecap': 'round',
        'strokeLinejoin': 'round'
      }
    ],
  ];

  // Filled glyphs: transport, hearts and the tabs.
  static const AppIconData playSolid = [
    [
      'path',
      {'d': 'M7.2 4.8L19.2 12L7.2 19.2z', 'role': 'solid', 'strokeWidth': '2.2'}
    ],
  ];
  static const AppIconData pauseSolid = [
    [
      'rect',
      {
        'x': '4.8',
        'y': '3',
        'width': '4.8',
        'height': '18',
        'rx': '1.3',
        'role': 'solid'
      }
    ],
    [
      'rect',
      {
        'x': '14.4',
        'y': '3',
        'width': '4.8',
        'height': '18',
        'rx': '1.3',
        'role': 'solid'
      }
    ],
  ];
  static const AppIconData skipNextSolid = [
    [
      'path',
      {'d': 'M4.6 5.4L14.6 12L4.6 18.6z', 'role': 'solid', 'strokeWidth': '2'}
    ],
    [
      'rect',
      {
        'x': '17.6',
        'y': '4.2',
        'width': '2.9',
        'height': '15.6',
        'rx': '1.3',
        'role': 'solid'
      }
    ],
  ];
  static const AppIconData skipPreviousSolid = [
    [
      'path',
      {'d': 'M19.4 5.4L9.4 12L19.4 18.6z', 'role': 'solid', 'strokeWidth': '2'}
    ],
    [
      'rect',
      {
        'x': '3.5',
        'y': '4.2',
        'width': '2.9',
        'height': '15.6',
        'rx': '1.3',
        'role': 'solid'
      }
    ],
  ];
  static const AppIconData fastForwardSolid = [
    [
      'path',
      {'d': 'M3.2 6L11.4 12L3.2 18z', 'role': 'solid', 'strokeWidth': '1.8'}
    ],
    [
      'path',
      {'d': 'M12.6 6L20.8 12L12.6 18z', 'role': 'solid', 'strokeWidth': '1.8'}
    ],
  ];
  static const AppIconData favoriteSolid = [
    [
      'path',
      {
        'd':
            'M12 20C3 14 2.5 9.5 4.5 6.5 7 3.5 11 4.5 12 8c1-3.5 5-4.5 7.5-1.5 2 3 1.5 7.5-7.5 13.5z',
        'role': 'solid',
        'strokeWidth': '2'
      }
    ],
  ];
  static const AppIconData navHome = [
    [
      'path',
      {
        'd': 'M3.6 21V12.2C3.6 6 7 2.6 12 2.6S20.4 6 20.4 12.2V21z',
        'role': 'solid',
        'strokeWidth': '1'
      }
    ],
    [
      'ellipse',
      {'cx': '9.2', 'cy': '11.3', 'rx': '1.35', 'ry': '1.9', 'role': 'cut'}
    ],
    [
      'ellipse',
      {'cx': '14.8', 'cy': '11.3', 'rx': '1.35', 'ry': '1.9', 'role': 'cut'}
    ],
  ];
  static const AppIconData navHomeSelected = [
    [
      'path',
      {
        'd': 'M3.6 21V12.2C3.6 6 7 2.6 12 2.6S20.4 6 20.4 12.2V21z',
        'role': 'solid',
        'strokeWidth': '1'
      }
    ],
    [
      'ellipse',
      {'cx': '9.2', 'cy': '11.3', 'rx': '1.35', 'ry': '1.9', 'role': 'cut'}
    ],
    [
      'ellipse',
      {'cx': '14.8', 'cy': '11.3', 'rx': '1.35', 'ry': '1.9', 'role': 'cut'}
    ],
    [
      'ellipse',
      {'cx': '6.9', 'cy': '14.8', 'rx': '1.5', 'ry': '.95', 'role': 'blush'}
    ],
    [
      'ellipse',
      {'cx': '17.1', 'cy': '14.8', 'rx': '1.5', 'ry': '.95', 'role': 'blush'}
    ],
  ];
  static const AppIconData navLibrary = [
    [
      'rect',
      {
        'x': '3.5',
        'y': '4',
        'width': '4.6',
        'height': '16',
        'rx': '2',
        'role': 'solid'
      }
    ],
    [
      'rect',
      {
        'x': '9.7',
        'y': '4',
        'width': '4.6',
        'height': '16',
        'rx': '2',
        'role': 'solid'
      }
    ],
    [
      'path',
      {'d': 'M17.4 6L19.6 18.3', 'role': 'line', 'strokeWidth': '4.4'}
    ],
  ];
  static const AppIconData navSearch = [
    [
      'circle',
      {
        'cx': '10.8',
        'cy': '10.8',
        'r': '6.3',
        'role': 'line',
        'strokeWidth': '3'
      }
    ],
    [
      'path',
      {'d': 'M15.7 15.7L20.2 20.2', 'role': 'line', 'strokeWidth': '3.4'}
    ],
  ];
  static const AppIconData navYou = [
    [
      'circle',
      {'cx': '12', 'cy': '8', 'r': '4.5', 'role': 'solid'}
    ],
    [
      'path',
      {'d': 'M3.8 20.5c0-9 16.4-9 16.4 0z', 'role': 'solid', 'strokeWidth': '1'}
    ],
  ];
}

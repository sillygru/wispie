import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../providers/providers.dart';
import '../../providers/settings_provider.dart';
import '../components/heading_tabs.dart';
import '../components/tab_switch_transition.dart';
import '../routes/shell_tab_navigator.dart';
import '../tokens/app_tokens.dart';
import '../utils/wide_layout.dart';
import 'library_screen.dart';
import 'online_screen.dart';

/// The library tab. On phones YouTube is its second page, picked by the
/// headings at the top; wide windows give YouTube its own place in the rail.
class LibraryHub extends ConsumerStatefulWidget {
  final ScrollController libraryScroll;
  final ScrollController youtubeScroll;

  /// Which page is in front; the shell reads it to scroll the right one.
  final ValueNotifier<bool> showsYouTube;

  const LibraryHub({
    super.key,
    required this.libraryScroll,
    required this.youtubeScroll,
    required this.showsYouTube,
  });

  @override
  ConsumerState<LibraryHub> createState() => _LibraryHubState();
}

class _LibraryHubState extends ConsumerState<LibraryHub> {
  /// YouTube is only built, and only goes online, once it is asked for.
  bool _youtubeBuilt = false;

  void _show(bool youtube) {
    if (widget.showsYouTube.value == youtube) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      widget.showsYouTube.value = youtube;
      _youtubeBuilt |= youtube;
    });
  }

  @override
  Widget build(BuildContext context) {
    final bool offered = !WideLayout.isWide(context) &&
        ref.watch(settingsProvider.select((s) => s.youtubeEnabled));
    final bool youtube = offered && widget.showsYouTube.value;

    ref.listen(libraryNavigationProvider, (_, next) {
      if (next != null) _show(false);
    });

    final Widget? heading = offered
        ? HeadingTabs(
            labels: [context.l10n.libraryTitle, context.l10n.onlineTab],
            selected: youtube ? 1 : 0,
            onSelected: (index) => _show(index == 1),
            style: AppTokens.screenTitle(context),
          )
        : null;

    return Stack(
      children: [
        TabSwitchTransition(
          key: const ValueKey('library'),
          active: !youtube,
          direction: -1,
          child: LibraryScreen(
            scrollController: widget.libraryScroll,
            heading: heading,
          ),
        ),
        if (offered && _youtubeBuilt)
          TabSwitchTransition(
            key: const ValueKey('youtube'),
            active: youtube,
            direction: 1,
            // Sign-in and the account cover the dock, as they do elsewhere.
            child: ShellTabScope(
              hostsEveryPage: false,
              child: OnlineScreen(
                scrollController: widget.youtubeScroll,
                heading: heading,
              ),
            ),
          ),
      ],
    );
  }
}

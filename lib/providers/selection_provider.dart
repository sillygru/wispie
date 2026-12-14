import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/song.dart';

class SelectionState {
  final bool isSelectionMode;

  /// Insertion-ordered, so actions like play next keep the order of taps.
  final Set<String> selectedFilenames;

  SelectionState({
    this.isSelectionMode = false,
    Set<String>? selectedFilenames,
  }) : selectedFilenames = selectedFilenames ?? <String>{};

  int get count => selectedFilenames.length;

  bool contains(String filename) => selectedFilenames.contains(filename);

  SelectionState copyWith({
    bool? isSelectionMode,
    Set<String>? selectedFilenames,
  }) {
    return SelectionState(
      isSelectionMode: isSelectionMode ?? this.isSelectionMode,
      selectedFilenames: selectedFilenames ?? this.selectedFilenames,
    );
  }
}

class SelectionNotifier extends Notifier<SelectionState> {
  /// The list the user is selecting from, captured from the row they touched,
  /// so select all and range selection mean that list and not the library.
  List<Song>? _scope;

  /// The last row toggled; a range selection runs from here.
  String? _anchor;

  @override
  SelectionState build() {
    return SelectionState();
  }

  List<Song>? get scope => _scope;

  void setScope(List<Song>? songs) {
    if (songs != null) _scope = songs;
  }

  void toggleSelectionMode() {
    if (state.isSelectionMode) {
      exitSelectionMode();
    } else {
      state = SelectionState(isSelectionMode: true);
    }
  }

  void enterSelectionMode(String initialFilename, {List<Song>? scope}) {
    _scope = scope;
    _anchor = initialFilename;
    state = SelectionState(
      isSelectionMode: true,
      selectedFilenames: <String>{initialFilename},
    );
  }

  void exitSelectionMode() {
    _scope = null;
    _anchor = null;
    if (!state.isSelectionMode && state.selectedFilenames.isEmpty) return;
    state = SelectionState();
  }

  void toggleSelection(String filename) {
    final current = <String>{...state.selectedFilenames};
    if (!current.remove(filename)) current.add(filename);
    _anchor = filename;
    if (current.isEmpty) {
      exitSelectionMode();
      return;
    }
    state = state.copyWith(isSelectionMode: true, selectedFilenames: current);
  }

  /// Selects every row between the anchor and [filename] in [ordered].
  /// Returns false when there is no range to select, so the caller can fall
  /// back to its own long-press behaviour.
  bool selectRangeTo(String filename, List<Song> ordered) {
    final anchor = _anchor;
    if (anchor == null || anchor == filename) return false;
    var from = -1;
    var to = -1;
    for (var i = 0; i < ordered.length; i++) {
      final name = ordered[i].filename;
      if (name == anchor) from = i;
      if (name == filename) to = i;
      if (from >= 0 && to >= 0) break;
    }
    if (from < 0 || to < 0) return false;
    final start = from < to ? from : to;
    final end = from < to ? to : from;
    final current = <String>{...state.selectedFilenames};
    for (var i = start; i <= end; i++) {
      current.add(ordered[i].filename);
    }
    _anchor = filename;
    state = state.copyWith(isSelectionMode: true, selectedFilenames: current);
    return true;
  }

  void selectAll(List<String> filenames) {
    state = state.copyWith(
      isSelectionMode: true,
      selectedFilenames: <String>{...state.selectedFilenames, ...filenames},
    );
  }

  /// Drops [filenames] from the selection; leaves selection mode when nothing
  /// is left.
  void deselectAll(Iterable<String> filenames) {
    final current = <String>{...state.selectedFilenames}..removeAll(filenames);
    if (current.isEmpty) {
      exitSelectionMode();
      return;
    }
    state = state.copyWith(selectedFilenames: current);
  }

  List<String> getOrderedSelection() {
    return state.selectedFilenames.toList();
  }
}

final selectionProvider =
    NotifierProvider<SelectionNotifier, SelectionState>(() {
  return SelectionNotifier();
});

import 'package:flutter_riverpod/flutter_riverpod.dart';

class SetupNotifier extends Notifier<bool> {
  @override
  bool build() {
    return false; // Default, overridden in main
  }

  void setComplete(bool value) {
    state = value;
  }
}

final setupProvider = NotifierProvider<SetupNotifier, bool>(() {
  return SetupNotifier();
});

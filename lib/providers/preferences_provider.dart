import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Loaded before the first frame and overridden in main, so anything that
/// shapes the screen reads its saved value instead of flashing a default.
final sharedPreferencesProvider = Provider<SharedPreferences>(
  (_) => throw StateError('sharedPreferencesProvider is overridden in main'),
);

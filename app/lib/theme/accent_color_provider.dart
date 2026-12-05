import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../shared/local_preferences.dart';
import '../shared/preference_writes.dart';

const _accentKey = 'accent_color';

class AccentColorNotifier extends Notifier<Color?> {
  late PreferenceWrites<Color?> _writes;
  bool _changed = false;

  @override
  Color? build() {
    final prefs = ref.watch(localPreferencesProvider);
    final initial = prefs == null ? null : _read(prefs);
    _changed = false;
    _writes = PreferenceWrites(initial);
    if (prefs == null) _load(_writes);
    return initial;
  }

  Color? _read(SharedPreferences prefs) {
    final value = prefs.getInt(_accentKey);
    return value == null ? null : Color(value);
  }

  Future<void> _load(PreferenceWrites<Color?> writes) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!ref.mounted || !identical(writes, _writes)) return;
      final saved = _read(prefs);
      writes.persisted = saved;
      if (!_changed) state = saved;
    } catch (_) {
      // The default palette remains available without the local store.
    }
  }

  Future<void> setAccent(Color? color) {
    _changed = true;
    final writes = _writes;
    final suppliedPrefs = ref.read(localPreferencesProvider);
    state = color;
    return writes.save(
      color,
      () async {
        final prefs = suppliedPrefs ?? await SharedPreferences.getInstance();
        return color == null
            ? prefs.remove(_accentKey)
            : prefs.setInt(_accentKey, color.toARGB32());
      },
      (saved) {
        if (ref.mounted && identical(writes, _writes)) state = saved;
      },
    );
  }
}

final accentColorProvider = NotifierProvider<AccentColorNotifier, Color?>(
  AccentColorNotifier.new,
);

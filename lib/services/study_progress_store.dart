import 'package:shared_preferences/shared_preferences.dart';

import '../models/study_progress.dart';

abstract interface class PreferenceValues {
  Future<String?> read(String key);

  Future<void> write(String key, String value);

  Future<void> remove(String key);
}

class SharedPreferencesValues implements PreferenceValues {
  SharedPreferencesValues({SharedPreferencesAsync? preferences})
    : _preferences = preferences ?? SharedPreferencesAsync();

  final SharedPreferencesAsync _preferences;

  @override
  Future<String?> read(String key) => _preferences.getString(key);

  @override
  Future<void> write(String key, String value) =>
      _preferences.setString(key, value);

  @override
  Future<void> remove(String key) => _preferences.remove(key);
}

class StudyProgressStore {
  StudyProgressStore({PreferenceValues? values})
    : _values = values ?? SharedPreferencesValues();

  static const storageKey = 'study_progress_v1';

  final PreferenceValues _values;

  Future<StudyProgress> load() async {
    final value = await _values.read(storageKey);
    if (value == null || value.isEmpty) return StudyProgress.initial();

    try {
      return StudyProgress.fromJson(value);
    } on FormatException {
      return StudyProgress.initial();
    }
  }

  Future<void> save(StudyProgress progress) {
    return _values.write(storageKey, progress.toJson());
  }

  Future<void> reset() => _values.remove(storageKey);
}

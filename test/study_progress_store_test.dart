import 'package:flutter_test/flutter_test.dart';
import 'package:vocab_mini/models/study_progress.dart';
import 'package:vocab_mini/services/study_progress_store.dart';

class _MemoryPreferences implements PreferenceValues {
  final Map<String, String> values = <String, String>{};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> remove(String key) async => values.remove(key);
}

void main() {
  test('saves and restores progress from the same preferences store', () async {
    final preferences = _MemoryPreferences();
    final store = StudyProgressStore(values: preferences);
    final progress = StudyProgress(
      currentIndex: 3,
    ).answer('apple', true).answer('book', false);

    await store.save(progress);
    final restored = await StudyProgressStore(values: preferences).load();

    expect(restored.currentIndex, 3);
    expect(restored.rememberedCount, 1);
    expect(restored.notRememberedCount, 1);
  });

  test('resets the saved progress', () async {
    final preferences = _MemoryPreferences();
    final store = StudyProgressStore(values: preferences);
    await store.save(StudyProgress.initial().answer('apple', true));

    await store.reset();

    expect(await store.load(), isA<StudyProgress>());
    expect((await store.load()).studiedCount, 0);
  });

  test('recovers from malformed stored JSON', () async {
    final preferences = _MemoryPreferences()
      ..values[StudyProgressStore.storageKey] = '{invalid';
    final store = StudyProgressStore(values: preferences);

    final progress = await store.load();

    expect(progress.currentIndex, 0);
    expect(progress.studiedCount, 0);
  });
}

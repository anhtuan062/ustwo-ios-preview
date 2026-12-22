import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vocab_mini/data/vocabulary.dart';
import 'package:vocab_mini/models/study_progress.dart';
import 'package:vocab_mini/screens/home_screen.dart';
import 'package:vocab_mini/screens/result_screen.dart';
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

StudyProgressStore _store([StudyProgress? initial]) {
  final values = _MemoryPreferences();
  if (initial != null) {
    values.values[StudyProgressStore.storageKey] = initial.toJson();
  }
  return StudyProgressStore(values: values);
}

Future<void> _pumpHome(WidgetTester tester, StudyProgressStore store) async {
  await tester.pumpWidget(CupertinoApp(home: HomeScreen(store: store)));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows the first English flashcard and flips to its meaning', (
    tester,
  ) async {
    await _pumpHome(tester, _store());

    expect(find.text('apple'), findsOneWidget);
    expect(find.text('quả táo'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('flashcard')));
    await tester.pumpAndSettle();

    expect(find.text('quả táo'), findsOneWidget);
    expect(
      find.textContaining('She packed an apple for lunch.'),
      findsOneWidget,
    );
  });

  testWidgets('marks a word as remembered and updates progress', (
    tester,
  ) async {
    await _pumpHome(tester, _store());

    await tester.tap(find.byKey(const ValueKey('mark-remembered')));
    await tester.pumpAndSettle();

    expect(find.text('Đã học 1/10'), findsOneWidget);
  });

  testWidgets('marks a word as not remembered and updates progress', (
    tester,
  ) async {
    await _pumpHome(tester, _store());

    await tester.tap(find.byKey(const ValueKey('mark-not-remembered')));
    await tester.pumpAndSettle();

    expect(find.text('Đã học 1/10'), findsOneWidget);
  });

  testWidgets('moves to the next word', (tester) async {
    await _pumpHome(tester, _store());

    await tester.tap(find.byKey(const ValueKey('next-word')));
    await tester.pumpAndSettle();

    expect(find.text('book'), findsOneWidget);
    expect(find.text('Từ 2 trên 10'), findsOneWidget);
  });

  testWidgets('restores the last saved word and resets the study', (
    tester,
  ) async {
    final store = _store(StudyProgress(currentIndex: 2).answer('apple', true));
    await _pumpHome(tester, store);

    expect(find.text(vocabulary[2].english), findsOneWidget);
    expect(find.text('Đã học 1/10'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('reset-progress')));
    await tester.pumpAndSettle();

    expect(find.text('apple'), findsOneWidget);
    expect(find.text('Đã học 0/10'), findsOneWidget);
    expect((await store.load()).studiedCount, 0);
  });

  testWidgets('shows the result counts and completion rate', (tester) async {
    final progress = StudyProgress.initial()
        .answer('apple', true)
        .answer('book', false);
    await tester.pumpWidget(
      CupertinoApp(
        home: ResultScreen(
          progress: progress,
          wordCount: 10,
          store: _store(progress),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('20%'), findsOneWidget);
    expect(find.text('Tổng số từ đã học'), findsOneWidget);
    expect(find.text('Số từ đã nhớ'), findsOneWidget);
    expect(find.text('Số từ chưa nhớ'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('1'), findsNWidgets(2));
  });

  testWidgets('restarts and returns home when reset from the result screen', (
    tester,
  ) async {
    final store = _store(StudyProgress(currentIndex: 9).answer('apple', true));
    await _pumpHome(tester, store);

    await tester.tap(find.byKey(const ValueKey('next-word')));
    await tester.pumpAndSettle();
    expect(find.text('Kết quả học tập'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('restart-from-results')));
    await tester.pumpAndSettle();

    expect(find.text('apple'), findsOneWidget);
    expect(find.text('Đã học 0/10'), findsOneWidget);
    expect((await store.load()).studiedCount, 0);
  });

  testWidgets('follows the system dark appearance', (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

    await _pumpHome(tester, _store());

    final context = tester.element(find.text('Vocab Mini'));
    expect(CupertinoTheme.brightnessOf(context), Brightness.dark);
  });

  testWidgets('fits the iPhone XS logical viewport without overflow', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 812);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpHome(tester, _store());

    expect(tester.takeException(), isNull);
  });
}

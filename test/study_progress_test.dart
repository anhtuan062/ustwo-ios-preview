import 'package:flutter_test/flutter_test.dart';
import 'package:vocab_mini/models/study_progress.dart';

void main() {
  group('StudyProgress', () {
    test('counts remembered and not remembered words once each', () {
      final progress = StudyProgress.initial()
          .answer('apple', true)
          .answer('book', false)
          .answer('apple', false);

      expect(progress.studiedCount, 2);
      expect(progress.rememberedCount, 0);
      expect(progress.notRememberedCount, 2);
    });

    test('calculates completion from the number of rated words', () {
      final progress = StudyProgress.initial()
          .answer('apple', true)
          .answer('book', false);

      expect(progress.completionRate(10), 0.2);
      expect(progress.completionRate(0), 0);
    });

    test('moves forward and stays within the deck', () {
      final first = StudyProgress.initial();
      final second = first.next(10);
      final last = StudyProgress(currentIndex: 9).next(10);

      expect(second.currentIndex, 1);
      expect(last.currentIndex, 9);
    });

    test('round trips progress through JSON', () {
      final progress = StudyProgress(
        currentIndex: 4,
      ).answer('apple', true).answer('book', false);

      final restored = StudyProgress.fromJson(progress.toJson());

      expect(restored.currentIndex, 4);
      expect(restored.answers, <String, bool>{'apple': true, 'book': false});
    });
  });
}

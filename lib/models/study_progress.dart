import 'dart:convert';

class StudyProgress {
  StudyProgress({
    required this.currentIndex,
    Map<String, bool> answers = const <String, bool>{},
  }) : answers = Map<String, bool>.unmodifiable(answers);

  factory StudyProgress.initial() => StudyProgress(currentIndex: 0);

  factory StudyProgress.fromJson(String source) {
    final decoded = jsonDecode(source);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Tiến độ học không hợp lệ.');
    }

    final index = decoded['currentIndex'];
    final rawAnswers = decoded['answers'];
    final answers = <String, bool>{};
    if (rawAnswers is Map<String, dynamic>) {
      for (final entry in rawAnswers.entries) {
        if (entry.value is bool) answers[entry.key] = entry.value as bool;
      }
    }

    return StudyProgress(
      currentIndex: index is int && index >= 0 ? index : 0,
      answers: answers,
    );
  }

  final int currentIndex;
  final Map<String, bool> answers;

  int get studiedCount => answers.length;

  int get rememberedCount =>
      answers.values.where((remembered) => remembered).length;

  int get notRememberedCount => studiedCount - rememberedCount;

  double completionRate(int wordCount) {
    if (wordCount <= 0) return 0;
    return (studiedCount / wordCount).clamp(0.0, 1.0).toDouble();
  }

  StudyProgress answer(String wordId, bool remembered) {
    return StudyProgress(
      currentIndex: currentIndex,
      answers: <String, bool>{...answers, wordId: remembered},
    );
  }

  StudyProgress atIndex(int index) =>
      StudyProgress(currentIndex: index, answers: answers);

  StudyProgress next(int wordCount) {
    if (wordCount <= 0) return this;
    return atIndex((currentIndex + 1).clamp(0, wordCount - 1));
  }

  String toJson() => jsonEncode(<String, Object>{
    'currentIndex': currentIndex,
    'answers': answers,
  });
}

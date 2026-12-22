class VocabularyWord {
  const VocabularyWord({
    required this.id,
    required this.english,
    required this.ipa,
    required this.partOfSpeech,
    required this.vietnamese,
    required this.example,
    required this.exampleTranslation,
  });

  final String id;
  final String english;
  final String ipa;
  final String partOfSpeech;
  final String vietnamese;
  final String example;
  final String exampleTranslation;
}

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../data/vocabulary.dart';
import '../models/study_progress.dart';
import '../models/vocabulary_word.dart';
import '../services/study_progress_store.dart';
import '../widgets/flashcard.dart';
import 'result_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.store, this.words = vocabulary});

  final StudyProgressStore store;
  final List<VocabularyWord> words;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final Future<StudyProgress> _initialProgress;
  StudyProgress? _progress;

  @override
  void initState() {
    super.initState();
    _initialProgress = _restoreProgress();
  }

  Future<StudyProgress> _restoreProgress() async {
    final restored = _bounded(await widget.store.load());
    _progress = restored;
    return restored;
  }

  StudyProgress _bounded(StudyProgress progress) {
    if (widget.words.isEmpty) return StudyProgress.initial();
    return progress.atIndex(
      progress.currentIndex.clamp(0, widget.words.length - 1),
    );
  }

  Future<void> _save(StudyProgress next) async {
    setState(() => _progress = next);
    await widget.store.save(next);
  }

  Future<void> _mark(bool remembered) async {
    if (widget.words.isEmpty) return;
    final current = _progress ?? StudyProgress.initial();
    if (defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.android) {
      unawaited(HapticFeedback.selectionClick());
    }
    await _save(
      current.answer(widget.words[current.currentIndex].id, remembered),
    );
  }

  Future<void> _next() async {
    if (widget.words.isEmpty) return;
    final current = _progress ?? StudyProgress.initial();
    if (current.currentIndex == widget.words.length - 1) {
      await Navigator.of(context).push<void>(
        CupertinoPageRoute<void>(
          builder: (_) => ResultScreen(
            progress: current,
            wordCount: widget.words.length,
            store: widget.store,
            onRestart: _resetInMemory,
          ),
        ),
      );
      return;
    }
    await _save(current.next(widget.words.length));
  }

  Future<void> _reset() async {
    await widget.store.reset();
    _resetInMemory();
  }

  void _resetInMemory() {
    if (!mounted) return;
    setState(() => _progress = StudyProgress.initial());
  }

  void _showResults(StudyProgress progress) {
    Navigator.of(context).push<void>(
      CupertinoPageRoute<void>(
        builder: (_) => ResultScreen(
          progress: progress,
          wordCount: widget.words.length,
          store: widget.store,
          onRestart: _resetInMemory,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      child: SafeArea(
        child: FutureBuilder<StudyProgress>(
          future: _initialProgress,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CupertinoActivityIndicator());
            }
            final progress =
                _progress ?? _bounded(snapshot.data ?? StudyProgress.initial());
            if (widget.words.isEmpty) {
              return const Center(child: Text('Chưa có từ vựng để học.'));
            }
            final word = widget.words[progress.currentIndex];
            return ListView(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 18),
              children: <Widget>[
                _Header(onResults: () => _showResults(progress)),
                const SizedBox(height: 18),
                _ProgressSummary(
                  progress: progress,
                  wordCount: widget.words.length,
                ),
                const SizedBox(height: 18),
                Flashcard(key: ValueKey(word.id), word: word),
                const SizedBox(height: 16),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: CupertinoButton(
                        key: const ValueKey('mark-not-remembered'),
                        padding: const EdgeInsets.symmetric(
                          vertical: 13,
                          horizontal: 8,
                        ),
                        color: CupertinoColors.tertiarySystemFill.resolveFrom(
                          context,
                        ),
                        onPressed: () => _mark(false),
                        child: const Text(
                          'Chưa nhớ',
                          maxLines: 1,
                          style: TextStyle(color: CupertinoColors.systemRed),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: CupertinoButton.filled(
                        key: const ValueKey('mark-remembered'),
                        padding: const EdgeInsets.symmetric(
                          vertical: 13,
                          horizontal: 8,
                        ),
                        onPressed: () => _mark(true),
                        child: const Text('Đã nhớ', maxLines: 1),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                CupertinoButton(
                  key: const ValueKey('next-word'),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  onPressed: _next,
                  child: Text(
                    progress.currentIndex == widget.words.length - 1
                        ? 'Xem kết quả'
                        : 'Từ tiếp theo',
                  ),
                ),
                const SizedBox(height: 6),
                CupertinoButton(
                  key: const ValueKey('reset-progress'),
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  onPressed: _reset,
                  child: const Text(
                    'Học lại từ đầu',
                    style: TextStyle(color: CupertinoColors.secondaryLabel),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.onResults});

  final VoidCallback onResults;

  @override
  Widget build(BuildContext context) {
    final theme = CupertinoTheme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'Vocab Mini',
                style: theme.navLargeTitleTextStyle.copyWith(fontSize: 31),
              ),
              const SizedBox(height: 3),
              Text(
                'Một chút mỗi ngày.',
                style: theme.textStyle.copyWith(
                  color: CupertinoColors.secondaryLabel.resolveFrom(context),
                  fontSize: 14,
                ),
              ),
            ],
          ),
        ),
        CupertinoButton(
          key: const ValueKey('open-results'),
          padding: const EdgeInsets.only(left: 10),
          onPressed: onResults,
          child: const Text('Kết quả'),
        ),
      ],
    );
  }
}

class _ProgressSummary extends StatelessWidget {
  const _ProgressSummary({required this.progress, required this.wordCount});

  final StudyProgress progress;
  final int wordCount;

  @override
  Widget build(BuildContext context) {
    final rate = progress.completionRate(wordCount);
    final theme = CupertinoTheme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                'Từ ${progress.currentIndex + 1} trên $wordCount',
                style: theme.textStyle.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            Text(
              'Đã học ${progress.studiedCount}/$wordCount',
              style: theme.textStyle.copyWith(
                color: CupertinoColors.secondaryLabel.resolveFrom(context),
                fontSize: 13,
              ),
            ),
          ],
        ),
        const SizedBox(height: 9),
        _ProgressBar(rate: rate),
      ],
    );
  }
}

class _ProgressBar extends StatelessWidget {
  const _ProgressBar({required this.rate});

  final double rate;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(99),
      child: Container(
        height: 5,
        color: CupertinoColors.systemGrey5.resolveFrom(context),
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: rate,
          child: Container(color: CupertinoColors.systemBlue),
        ),
      ),
    );
  }
}

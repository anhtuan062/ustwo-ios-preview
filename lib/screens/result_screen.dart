import 'package:cupertino_ui/cupertino_ui.dart';

import '../models/study_progress.dart';
import '../services/study_progress_store.dart';

class ResultScreen extends StatelessWidget {
  const ResultScreen({
    super.key,
    required this.progress,
    required this.wordCount,
    required this.store,
    this.onRestart,
  });

  final StudyProgress progress;
  final int wordCount;
  final StudyProgressStore store;
  final VoidCallback? onRestart;

  @override
  Widget build(BuildContext context) {
    final rate = progress.completionRate(wordCount);
    return CupertinoPageScaffold(
      navigationBar: CupertinoNavigationBar(
        middle: const Text('Kết quả học tập'),
        leading: CupertinoButton(
          key: const ValueKey('close-results'),
          padding: EdgeInsets.zero,
          onPressed: () => Navigator.of(context).pop(),
          child: const Icon(CupertinoIcons.chevron_back),
        ),
      ),
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
          children: <Widget>[
            const Icon(
              CupertinoIcons.checkmark_seal_fill,
              color: CupertinoColors.systemBlue,
              size: 48,
            ),
            const SizedBox(height: 16),
            Text(
              'Tiến độ của bạn',
              textAlign: TextAlign.center,
              style: CupertinoTheme.of(
                context,
              ).textTheme.navLargeTitleTextStyle.copyWith(fontSize: 29),
            ),
            const SizedBox(height: 6),
            Text(
              'Mỗi từ mới là một bước tiến.',
              textAlign: TextAlign.center,
              style: CupertinoTheme.of(context).textTheme.textStyle.copyWith(
                color: CupertinoColors.secondaryLabel.resolveFrom(context),
              ),
            ),
            const SizedBox(height: 26),
            _CompletionPanel(rate: rate),
            const SizedBox(height: 18),
            _ResultRow(
              label: 'Tổng số từ đã học',
              value: '${progress.studiedCount}',
            ),
            _ResultRow(
              label: 'Số từ đã nhớ',
              value: '${progress.rememberedCount}',
            ),
            _ResultRow(
              label: 'Số từ chưa nhớ',
              value: '${progress.notRememberedCount}',
            ),
            const SizedBox(height: 28),
            CupertinoButton.filled(
              key: const ValueKey('restart-from-results'),
              onPressed: () async {
                await store.reset();
                if (context.mounted) {
                  onRestart?.call();
                  Navigator.of(context).popUntil((route) => route.isFirst);
                }
              },
              child: const Text('Học lại từ đầu'),
            ),
          ],
        ),
      ),
    );
  }
}

class _CompletionPanel extends StatelessWidget {
  const _CompletionPanel({required this.rate});

  final double rate;

  @override
  Widget build(BuildContext context) {
    final percent = (rate * 100).round();
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: CupertinoColors.secondarySystemGroupedBackground.resolveFrom(
          context,
        ),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Expanded(child: Text('Tỷ lệ hoàn thành')),
              Text(
                '$percent%',
                style: CupertinoTheme.of(context).textTheme.textStyle.copyWith(
                  color: CupertinoColors.systemBlue,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _ProgressBar(rate: rate),
        ],
      ),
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
        height: 6,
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

class _ResultRow extends StatelessWidget {
  const _ResultRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final style = CupertinoTheme.of(context).textTheme.textStyle;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 13),
      child: Row(
        children: <Widget>[
          Expanded(child: Text(label, style: style)),
          Text(value, style: style.copyWith(fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

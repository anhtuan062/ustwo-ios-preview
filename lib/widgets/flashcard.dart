import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../models/vocabulary_word.dart';

class Flashcard extends StatefulWidget {
  const Flashcard({super.key, required this.word});

  final VocabularyWord word;

  @override
  State<Flashcard> createState() => _FlashcardState();
}

class _FlashcardState extends State<Flashcard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );
  late final Animation<double> _rotation = Tween<double>(
    begin: 0,
    end: math.pi,
  ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOutCubic));

  bool get _isShowingBack => _controller.value >= 0.5;

  void _flip() {
    if (_controller.isAnimating) return;
    if (_isShowingBack) {
      _controller.reverse();
    } else {
      _controller.forward();
    }
  }

  @override
  void didUpdateWidget(covariant Flashcard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.word.id != widget.word.id) _controller.reset();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = CupertinoTheme.of(context).textTheme;
    return Semantics(
      key: const ValueKey('flashcard'),
      button: true,
      label: _isShowingBack
          ? '${widget.word.english}: ${widget.word.vietnamese}'
          : 'Thẻ từ ${widget.word.english}, chạm để xem nghĩa tiếng Việt',
      onTap: _flip,
      child: GestureDetector(
        onTap: _flip,
        child: AnimatedBuilder(
          animation: _rotation,
          builder: (context, child) {
            final showBack = _rotation.value >= math.pi / 2;
            return Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.0012)
                ..rotateY(_rotation.value),
              child: Transform(
                alignment: Alignment.center,
                transform: Matrix4.rotationY(showBack ? math.pi : 0),
                child: showBack
                    ? _CardSurface(
                        child: _CardBack(
                          word: widget.word,
                          textTheme: textTheme,
                        ),
                      )
                    : _CardSurface(
                        child: _CardFront(
                          word: widget.word,
                          textTheme: textTheme,
                        ),
                      ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _CardSurface extends StatelessWidget {
  const _CardSurface({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 288),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 22),
      decoration: BoxDecoration(
        color: CupertinoColors.secondarySystemGroupedBackground.resolveFrom(
          context,
        ),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(
          color: CupertinoColors.separator.resolveFrom(context),
        ),
      ),
      child: child,
    );
  }
}

class _CardFront extends StatelessWidget {
  const _CardFront({required this.word, required this.textTheme});

  final VocabularyWord word;
  final CupertinoTextThemeData textTheme;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        const Icon(
          CupertinoIcons.book,
          color: CupertinoColors.systemBlue,
          size: 25,
        ),
        const SizedBox(height: 13),
        Text(
          word.partOfSpeech,
          style: textTheme.textStyle.copyWith(
            color: CupertinoColors.secondaryLabel.resolveFrom(context),
            fontSize: 14,
          ),
        ),
        const SizedBox(height: 8),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            word.english,
            maxLines: 1,
            style: textTheme.navLargeTitleTextStyle.copyWith(fontSize: 39),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          word.ipa,
          style: textTheme.textStyle.copyWith(
            color: CupertinoColors.secondaryLabel.resolveFrom(context),
            fontSize: 17,
          ),
        ),
        const SizedBox(height: 24),
        Text(
          'Chạm để xem nghĩa',
          style: textTheme.textStyle.copyWith(
            color: CupertinoColors.systemBlue,
            fontSize: 14,
          ),
        ),
      ],
    );
  }
}

class _CardBack extends StatelessWidget {
  const _CardBack({required this.word, required this.textTheme});

  final VocabularyWord word;
  final CupertinoTextThemeData textTheme;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        Text(
          'NGHĨA TIẾNG VIỆT',
          style: textTheme.textStyle.copyWith(
            color: CupertinoColors.secondaryLabel.resolveFrom(context),
            fontSize: 12,
            fontWeight: FontWeight.w600,
            letterSpacing: 1.1,
          ),
        ),
        const SizedBox(height: 11),
        Text(
          word.vietnamese,
          textAlign: TextAlign.center,
          style: textTheme.navLargeTitleTextStyle.copyWith(fontSize: 30),
        ),
        const SizedBox(height: 19),
        Container(
          height: 1,
          color: CupertinoColors.separator.resolveFrom(context),
        ),
        const SizedBox(height: 16),
        Text(
          'Ví dụ',
          style: textTheme.textStyle.copyWith(
            color: CupertinoColors.systemBlue,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '“${word.example}”',
          textAlign: TextAlign.center,
          style: textTheme.textStyle.copyWith(fontSize: 16, height: 1.35),
        ),
        const SizedBox(height: 5),
        Text(
          word.exampleTranslation,
          textAlign: TextAlign.center,
          style: textTheme.textStyle.copyWith(
            color: CupertinoColors.secondaryLabel.resolveFrom(context),
            fontSize: 14,
            height: 1.35,
          ),
        ),
      ],
    );
  }
}

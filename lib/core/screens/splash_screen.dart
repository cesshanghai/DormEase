import 'package:flutter/material.dart';

import '../theme.dart';
import '../widgets.dart';

/// DormEase splash screen: logo pops in, then the name and tagline fade up.
class DormSplash extends StatefulWidget {
  /// Show the small loading spinner at the bottom.
  final bool showLoader;

  /// false = show the finished splash straight away (used while the app is loading
  /// after the intro, so the animation does not play twice).
  final bool animate;
  const DormSplash({super.key, this.showLoader = true, this.animate = true});

  @override
  State<DormSplash> createState() => _DormSplashState();
}

class _DormSplashState extends State<DormSplash>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1400));

  late final Animation<double> _logoScale = CurvedAnimation(
      parent: _c, curve: const Interval(0.0, 0.55, curve: Curves.elasticOut));
  late final Animation<double> _logoFade = CurvedAnimation(
      parent: _c, curve: const Interval(0.0, 0.3, curve: Curves.easeOut));
  late final Animation<double> _textFade = CurvedAnimation(
      parent: _c, curve: const Interval(0.45, 0.85, curve: Curves.easeOut));
  late final Animation<Offset> _textSlide =
      Tween(begin: const Offset(0, 0.4), end: Offset.zero).animate(
          CurvedAnimation(
              parent: _c,
              curve: const Interval(0.45, 0.85, curve: Curves.easeOut)));

  @override
  void initState() {
    super.initState();
    if (widget.animate) {
      _c.forward();
    } else {
      _c.value = 1;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: SizedBox(
          width: double.infinity,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const Spacer(flex: 5),
              // ── Logo mark (animated pop-in) ────────────────────────────
              FadeTransition(
                opacity: _logoFade,
                child: ScaleTransition(
                  scale: _logoScale,
                  child: const DormEaseDMark(size: 96),
                ),
              ),
              const SizedBox(height: 18),
              // ── Wordmark ──────────────────────────────────────────────
              FadeTransition(
                opacity: _logoFade,
                child: const Text(
                  'DormEase',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: kMaroon,
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.5,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              // ── Tagline ───────────────────────────────────────────────
              FadeTransition(
                opacity: _textFade,
                child: SlideTransition(
                  position: _textSlide,
                  child: const Text(
                    'A simpler way to run a dormitory',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Color(0x99821D2A),
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
              const Spacer(flex: 4),
              if (widget.showLoader)
                const Padding(
                  padding: EdgeInsets.only(bottom: 36),
                  child: SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                        strokeWidth: 2.4, color: kMaroon),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shows [DormSplash] for at least [minDuration], then fades into [child].
class SplashGate extends StatefulWidget {
  final Widget child;
  final Duration minDuration;
  const SplashGate(
      {super.key,
      required this.child,
      this.minDuration = const Duration(milliseconds: 2200)});

  @override
  State<SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends State<SplashGate> {
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(widget.minDuration, () {
      if (mounted) setState(() => _ready = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 450),
      child: _ready
          ? KeyedSubtree(key: const ValueKey('app'), child: widget.child)
          : const DormSplash(key: ValueKey('splash')),
    );
  }
}

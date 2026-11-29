import 'package:flutter/material.dart';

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
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF2E0B14), Color(0xFF86173A)],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              const Spacer(flex: 5),
              FadeTransition(
                opacity: _logoFade,
                child: ScaleTransition(
                  scale: _logoScale,
                  child: Container(
                    width: 104,
                    height: 104,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(30),
                      boxShadow: const [
                        BoxShadow(
                            color: Color(0x55000000),
                            blurRadius: 30,
                            offset: Offset(0, 12)),
                      ],
                    ),
                    child: const Center(
                      child: DormEaseMark(
                        color: Color(0xFF862846),
                        size: 58,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 28),
              FadeTransition(
                opacity: _textFade,
                child: SlideTransition(
                  position: _textSlide,
                  child: const Column(
                    children: [
                      Text('DormEase',
                          style: TextStyle(
                              color: Colors.white,
                              fontSize: 34,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.5)),
                      SizedBox(height: 8),
                      Text('A simpler way to run a dormitory',
                          style: TextStyle(
                              color: Color(0xB3FFFFFF), fontSize: 14)),
                    ],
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
                        strokeWidth: 2.4, color: Color(0xCCFFFFFF)),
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

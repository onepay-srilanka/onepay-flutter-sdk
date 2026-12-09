import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/onepay_motion.dart';
import '../../theme/onepay_tokens.dart';

/// Fade + translate (+ optional scale) entrance played once on mount, after an
/// optional delay. Mirrors the canvas `rowIn`, `chipIn`, `screenIn`, `pop`
/// and `brandIn` keyframes.
class Entrance extends StatefulWidget {
  const Entrance({
    required this.duration,
    required this.child,
    this.delay = Duration.zero,
    this.dy = 0,
    this.fromScale = 1,
    this.curve = OnepayMotion.curve,
    super.key,
  });

  final Duration duration;
  final Duration delay;

  /// Starting vertical offset in logical pixels (positive = below).
  final double dy;
  final double fromScale;
  final Curve curve;
  final Widget child;

  @override
  State<Entrance> createState() => _EntranceState();
}

class _EntranceState extends State<Entrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: widget.duration,
  );
  late final CurvedAnimation _curved = CurvedAnimation(
    parent: _c,
    curve: widget.curve,
  );
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (widget.duration == Duration.zero) {
      _c.value = 1;
    } else if (widget.delay == Duration.zero) {
      _c.forward();
    } else {
      _timer = Timer(widget.delay, () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _curved.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _curved,
      child: widget.child,
      builder: (context, child) {
        final v = _curved.value;
        final scale = widget.fromScale + (1 - widget.fromScale) * v;
        Widget w = Opacity(opacity: v.clamp(0.0, 1.0), child: child);
        if (widget.dy != 0 || widget.fromScale != 1) {
          w = Transform.translate(
            offset: Offset(0, widget.dy * (1 - v)),
            child: Transform.scale(scale: scale, child: w),
          );
        }
        return w;
      },
    );
  }
}

/// Press feedback: scales the child while the pointer is down, and shows the
/// focus ring (2 px leaf, 2 px offset) for keyboard users.
class Pressable extends StatefulWidget {
  const Pressable({
    required this.onPressed,
    required this.child,
    this.pressedScale = 0.985,
    this.semanticLabel,
    this.enabled = true,
    this.borderRadius = BorderRadius.zero,
    super.key,
  });

  final VoidCallback? onPressed;
  final Widget child;
  final double pressedScale;
  final String? semanticLabel;
  final bool enabled;
  final BorderRadius borderRadius;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;
  bool _focused = false;

  bool get _active => widget.enabled && widget.onPressed != null;

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    final m = OnepayMotion.of(context);
    return Semantics(
      button: true,
      enabled: _active,
      label: widget.semanticLabel,
      child: FocusableActionDetector(
        enabled: _active,
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onPressed?.call();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: _active ? (_) => setState(() => _down = true) : null,
          onTapUp: _active ? (_) => setState(() => _down = false) : null,
          onTapCancel: _active ? () => setState(() => _down = false) : null,
          onTap: _active ? widget.onPressed : null,
          child: AnimatedScale(
            scale: _down ? widget.pressedScale : 1,
            duration: m.press,
            curve: Curves.easeOut,
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: widget.borderRadius,
                border: _focused ? Border.all(color: t.leaf, width: 2) : null,
              ),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

/// Rotating ring used on the processing and wallet-wait screens.
class OnepaySpinner extends StatefulWidget {
  const OnepaySpinner({required this.size, required this.stroke, super.key});

  final double size;
  final double stroke;

  @override
  State<OnepaySpinner> createState() => _OnepaySpinnerState();
}

class _OnepaySpinnerState extends State<OnepaySpinner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = OnepayMotion.of(context).reduced;
    if (reduced) {
      _c.stop();
      _started = false;
    } else if (!_started) {
      _c.repeat();
      _started = true;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _c,
        builder:
            (context, _) => CustomPaint(
              size: Size.square(widget.size),
              painter: _RingPainter(
                track: t.line,
                arc: t.leaf,
                stroke: widget.stroke,
                turns: _c.value,
              ),
            ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.track,
    required this.arc,
    required this.stroke,
    required this.turns,
  });

  final Color track;
  final Color arc;
  final double stroke;
  final double turns;

  @override
  void paint(Canvas canvas, Size size) {
    final r = (size.width - stroke) / 2;
    final rect = Rect.fromCircle(center: size.center(Offset.zero), radius: r);
    final base =
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke;
    canvas
      ..drawCircle(rect.center, r, base..color = track)
      ..drawArc(
        rect,
        -math.pi / 2 + turns * 2 * math.pi,
        math.pi / 2,
        false,
        base
          ..color = arc
          ..strokeCap = StrokeCap.round,
      );
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.turns != turns;
}

/// Opacity pulse (1 → .45 → 1, 1.6 s) for the wallet countdown.
class Pulse extends StatefulWidget {
  const Pulse({required this.child, super.key});

  final Widget child;

  @override
  State<Pulse> createState() => _PulseState();
}

class _PulseState extends State<Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 800),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (OnepayMotion.of(context).reduced) {
      _c.stop();
      _started = false;
    } else if (!_started) {
      _c.repeat(reverse: true);
      _started = true;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final opacity = Tween<double>(
      begin: 1,
      end: 0.45,
    ).animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut));
    return FadeTransition(opacity: opacity, child: widget.child);
  }
}

/// Placeholder bar with the canvas shimmer (line2 → line → line2 sweep).
class ShimmerBox extends StatefulWidget {
  const ShimmerBox({
    required this.height,
    this.widthFactor = 1,
    this.radius = 6,
    super.key,
  });

  final double height;
  final double widthFactor;
  final double radius;

  @override
  State<ShimmerBox> createState() => _ShimmerBoxState();
}

class _ShimmerBoxState extends State<ShimmerBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (OnepayMotion.of(context).reduced) {
      _c.stop();
      _started = false;
    } else if (!_started) {
      _c.repeat();
      _started = true;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = OnepayTokens.of(context);
    return ExcludeSemantics(
      child: FractionallySizedBox(
        widthFactor: widget.widthFactor,
        alignment: Alignment.centerLeft,
        child: SizedBox(
          height: widget.height,
          child: AnimatedBuilder(
            animation: _c,
            builder:
                (context, _) => CustomPaint(
                  painter: _ShimmerPainter(
                    a: t.line2,
                    b: t.line,
                    // background-position 100% -> 0 over a 400% wide gradient
                    progress: _c.value,
                    radius: widget.radius,
                  ),
                ),
          ),
        ),
      ),
    );
  }
}

class _ShimmerPainter extends CustomPainter {
  _ShimmerPainter({
    required this.a,
    required this.b,
    required this.progress,
    required this.radius,
  });

  final Color a;
  final Color b;
  final double progress;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final dx = -3 * size.width * (1 - progress);
    final gradientRect = Rect.fromLTWH(dx, 0, size.width * 4, size.height);
    final paint =
        Paint()
          ..shader = LinearGradient(
            colors: [a, a, b, a, a],
            stops: const [0, 0.25, 0.5, 0.75, 1],
          ).createShader(gradientRect);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)),
      paint,
    );
  }

  @override
  bool shouldRepaint(_ShimmerPainter old) => old.progress != progress;
}

/// Checkmark whose stroke draws in (500 ms after a 250 ms pause).
class AnimatedTick extends StatefulWidget {
  const AnimatedTick({
    this.size = 24,
    this.color = Colors.white,
    this.cross = false,
    super.key,
  });

  final double size;
  final Color color;

  /// Draws an X (failure) instead of a check mark.
  final bool cross;

  @override
  State<AnimatedTick> createState() => _AnimatedTickState();
}

class _AnimatedTickState extends State<AnimatedTick>
    with SingleTickerProviderStateMixin {
  AnimationController? _c;
  Timer? _timer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c != null) return;
    final m = OnepayMotion.of(context);
    final c = AnimationController(vsync: this, duration: m.tickDraw);
    _c = c;
    if (m.reduced) {
      c.value = 1;
    } else {
      _timer = Timer(m.tickDelay, () {
        if (mounted) c.forward();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c!;
    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: c,
        builder:
            (context, _) => CustomPaint(
              size: Size.square(widget.size),
              painter: _TickPainter(
                progress: Curves.easeOut.transform(c.value),
                color: widget.color,
                cross: widget.cross,
              ),
            ),
      ),
    );
  }
}

class _TickPainter extends CustomPainter {
  _TickPainter({
    required this.progress,
    required this.color,
    this.cross = false,
  });

  final double progress;
  final Color color;
  final bool cross;

  @override
  void paint(Canvas canvas, Size size) {
    final box = cross ? 22.0 : 24.0;
    canvas.scale(size.width / box, size.height / box);
    final path = Path();
    if (cross) {
      path
        ..moveTo(6, 6)
        ..lineTo(16, 16)
        ..moveTo(16, 6)
        ..lineTo(6, 16);
    } else {
      path
        ..moveTo(5, 12.5)
        ..lineTo(9.5, 17)
        ..lineTo(19, 7.5);
    }
    final paint =
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
    for (final metric in path.computeMetrics()) {
      canvas.drawPath(metric.extractPath(0, metric.length * progress), paint);
    }
  }

  @override
  bool shouldRepaint(_TickPainter old) =>
      old.progress != progress || old.cross != cross;
}

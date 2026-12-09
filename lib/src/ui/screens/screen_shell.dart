import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../theme/onepay_motion.dart';
import '../widgets/motion_widgets.dart';

/// Entrance for a whole step: fade + 10 px lift over 340 ms. The previous step
/// is removed instantly (as on the canvas), so the new one fades in.
class ScreenIn extends StatelessWidget {
  const ScreenIn({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final m = OnepayMotion.of(context);
    return Entrance(
      duration: m.screenIn,
      dy: OnepayMotion.screenLift,
      child: child,
    );
  }
}

/// Fills the remaining sheet height; scrolls when the keyboard or a large text
/// scale leaves too little room. Children may use [Spacer].
class ScrollableBody extends StatelessWidget {
  const ScrollableBody({
    required this.children,
    this.padding = const EdgeInsets.fromLTRB(16, 18, 16, 0),
    this.onNaturalHeight,
    super.key,
  });

  final List<Widget> children;
  final EdgeInsets padding;

  /// Called after layout with the height the content needs, spacers excluded,
  /// and again whenever that changes.
  final ValueChanged<double>? onNaturalHeight;

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      physics: const ClampingScrollPhysics(),
      slivers: [
        SliverFillRemaining(
          hasScrollBody: false,
          child: _NaturalHeight(
            onChanged: onNaturalHeight,
            child: Padding(
              padding: padding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Reports the height its child would take if nothing stretched it.
class _NaturalHeight extends SingleChildRenderObjectWidget {
  const _NaturalHeight({required this.onChanged, required super.child});

  final ValueChanged<double>? onChanged;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderNaturalHeight(onChanged);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderNaturalHeight renderObject,
  ) => renderObject.onChanged = onChanged;
}

class _RenderNaturalHeight extends RenderProxyBox {
  _RenderNaturalHeight(this.onChanged);

  ValueChanged<double>? onChanged;
  double? _reported;

  @override
  void performLayout() {
    super.performLayout();
    if (onChanged == null || child == null) return;
    // Asking for the intrinsic height also makes this run again when the
    // content changes size.
    final height = child!.getMaxIntrinsicHeight(constraints.maxWidth);
    if (height == _reported) return;
    _reported = height;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (attached) onChanged?.call(height);
    });
  }
}

/// Staggers a list of rows in 60 ms apart, starting 260 ms after the step
/// mounts.
class StaggerRow extends StatelessWidget {
  const StaggerRow({required this.index, required this.child, super.key});

  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final m = OnepayMotion.of(context);
    return Entrance(
      duration: m.rowIn,
      delay: m.rowDelay(index),
      dy: 14,
      child: child,
    );
  }
}

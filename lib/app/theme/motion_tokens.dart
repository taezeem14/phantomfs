import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Material 3 Expressive motion physics & timing tokens tuned for 60/120fps.
abstract final class PhantomMotion {
  static const Curve emphasized = Cubic(0.2, 0.0, 0.0, 1.0);
  static const Curve emphasizedDecelerate = Cubic(0.05, 0.7, 0.1, 1.0);
  static const Curve emphasizedAccelerate = Cubic(0.3, 0.0, 0.8, 0.15);

  static const SpringDescription springDescription = SpringDescription(
    mass: 1.0,
    stiffness: 320.0,
    damping: 28.0,
  );

  static const Duration short = Duration(milliseconds: 180);
  static const Duration medium = Duration(milliseconds: 340);
  static const Duration long = Duration(milliseconds: 520);
  static const Duration morph = Duration(milliseconds: 460);
}

/// Horizontal Material shared-axis transition for peer navigation destinations.
class PhantomSharedAxisTransition extends StatelessWidget {
  const PhantomSharedAxisTransition({
    super.key,
    required this.child,
    required this.reverse,
    this.duration = PhantomMotion.medium,
  });

  final Widget child;
  final bool reverse;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: duration,
      reverseDuration: PhantomMotion.short,
      switchInCurve: PhantomMotion.emphasizedDecelerate,
      switchOutCurve: PhantomMotion.emphasizedAccelerate,
      layoutBuilder: (currentChild, previousChildren) {
        return Stack(
          fit: StackFit.expand,
          children: <Widget>[...previousChildren, ?currentChild],
        );
      },
      transitionBuilder: (widget, animation) {
        final isIncoming = widget.key == child.key;
        final direction = reverse ? -1.0 : 1.0;
        final beginOffset = isIncoming
            ? Offset(0.08 * direction, 0)
            : Offset(-0.08 * direction, 0);

        final slide = Tween<Offset>(begin: beginOffset, end: Offset.zero)
            .animate(
              CurvedAnimation(
                parent: animation,
                curve: PhantomMotion.emphasizedDecelerate,
                reverseCurve: PhantomMotion.emphasizedAccelerate,
              ),
            );

        final fade = CurvedAnimation(
          parent: animation,
          curve: const Interval(0.12, 1.0, curve: Curves.easeOut),
        );

        return FadeTransition(
          opacity: fade,
          child: SlideTransition(position: slide, child: widget),
        );
      },
      child: child,
    );
  }
}

/// Container scale + lift + fade morph route for Unlock -> Workspace and
/// File Card -> In-Memory Viewer transitions.
class PhantomMorphRoute<T> extends PageRouteBuilder<T> {
  PhantomMorphRoute({required WidgetBuilder builder, super.settings})
    : super(
        transitionDuration: PhantomMotion.morph,
        reverseTransitionDuration: PhantomMotion.medium,
        pageBuilder: (context, animation, secondaryAnimation) =>
            builder(context),
        transitionsBuilder: _buildMorphTransition,
      );

  static Widget _buildMorphTransition(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: PhantomMotion.emphasizedDecelerate,
      reverseCurve: PhantomMotion.emphasizedAccelerate,
    );

    final scale = Tween<double>(begin: 0.94, end: 1.0).animate(curved);
    final slide = Tween<Offset>(
      begin: const Offset(0, 0.03),
      end: Offset.zero,
    ).animate(curved);
    final fade = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: animation,
        curve: const Interval(0.0, 0.72, curve: Curves.easeOut),
      ),
    );

    return FadeTransition(
      opacity: fade,
      child: SlideTransition(
        position: slide,
        child: ScaleTransition(scale: scale, child: child),
      ),
    );
  }
}

/// `GoRouter` compatible morph page matching [PhantomMorphRoute].
class PhantomMorphPage<T> extends CustomTransitionPage<T> {
  const PhantomMorphPage({required super.child, super.key, super.name})
    : super(
        transitionDuration: PhantomMotion.morph,
        reverseTransitionDuration: PhantomMotion.medium,
        transitionsBuilder: PhantomMorphRoute._buildMorphTransition,
      );
}

/// Staggered slide-up + fade-in entrance driven by an `Interval` curve.
class StaggeredEntrance extends StatefulWidget {
  const StaggeredEntrance({
    super.key,
    required this.child,
    this.index = 0,
    this.maxStaggerIndex = 8,
    this.duration = PhantomMotion.long,
    this.offsetY = 18.0,
  });

  final Widget child;
  final int index;
  final int maxStaggerIndex;
  final Duration duration;
  final double offsetY;

  @override
  State<StaggeredEntrance> createState() => _StaggeredEntranceState();
}

class _StaggeredEntranceState extends State<StaggeredEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  late final Animation<double> _translateY;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
    final clampedIndex = widget.index.clamp(0, widget.maxStaggerIndex);
    final start = (clampedIndex * 0.06).clamp(0.0, 0.45);
    final end = (start + 0.55).clamp(0.55, 1.0);
    final curve = CurvedAnimation(
      parent: _controller,
      curve: Interval(start, end, curve: PhantomMotion.emphasizedDecelerate),
    );
    _opacity = Tween<double>(begin: 0.0, end: 1.0).animate(curve);
    _translateY = Tween<double>(begin: widget.offsetY, end: 0.0).animate(curve);
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        return Opacity(
          opacity: _opacity.value,
          child: Transform.translate(
            offset: Offset(0, _translateY.value),
            child: child,
          ),
        );
      },
    );
  }
}

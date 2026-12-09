import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart' show TickerCanceled;

enum VideoSwipeReaction { like, dislike }

/// Horizontal gestures compete normally with PageView and child controls.
/// A reaction is committed only after a real pointer release and exit
/// animation; short, cancelled and multitouch gestures never react.
class VideoReactionSwipe extends StatefulWidget {
  const VideoReactionSwipe({
    super.key,
    required this.enabled,
    required this.onReaction,
    required this.child,
  });
  final bool enabled;
  final ValueChanged<VideoSwipeReaction> onReaction;
  final Widget child;

  @override
  State<VideoReactionSwipe> createState() => _VideoReactionSwipeState();
}

class _VideoReactionSwipeState extends State<VideoReactionSwipe>
    with SingleTickerProviderStateMixin {
  static const _threshold = 60.0;
  late final AnimationController _offset;
  double _dx = 0;
  bool _tracking = false;
  bool _released = false;
  bool _settling = false;
  int _generation = 0;
  int? _pointer;
  VideoSwipeReaction? _pendingReaction;
  final _pressedPointers = <int>{};

  @override
  void initState() {
    super.initState();
    _offset = AnimationController.unbounded(vsync: this);
  }

  void _resetTracking() {
    _dx = 0;
    _tracking = false;
    _released = false;
    _pointer = null;
    _pendingReaction = null;
  }

  void _stopAnimation() {
    _generation++;
    _settling = false;
    _offset.stop();
    _offset.value = 0;
    _resetTracking();
  }

  Future<void> _settle(double target, VideoSwipeReaction? reaction) async {
    _resetTracking();
    if (_settling || !mounted) return;
    if (reaction == null && _offset.value == 0) return;
    final generation = ++_generation;
    _settling = true;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    try {
      await _offset.animateTo(target,
        duration: Duration(milliseconds: reduceMotion ? 1 : (reaction == null ? 220 : 180)),
        curve: reaction == null ? Curves.easeOutBack : Curves.easeInCubic,
      ).orCancel;
      if (!mounted || generation != _generation) return;
      // Reset before the callback: the existing page may remain visible if
      // its queue is exhausted or the asynchronous refill is still running.
      _offset.value = 0;
      _settling = false;
      if (reaction != null && widget.enabled) widget.onReaction(reaction);
    } on TickerCanceled {
      // A new page, disabled gesture or disposal must not commit a reaction.
    } finally {
      if (mounted && generation == _generation) _settling = false;
    }
  }

  void _returnToCenter() {
    if (_settling) return;
    unawaited(_settle(0, null));
  }

  // The recognizer and raw PointerUpEvent can arrive in either order.
  // Never start the exit animation on a cancelled accepted drag.
  void _commitIfReleased(double width) {
    final reaction = _pendingReaction;
    if (!_released || reaction == null || _settling) return;
    final direction = reaction == VideoSwipeReaction.like ? 1.0 : -1.0;
    unawaited(_settle(direction * width * 1.25, reaction));
  }

  @override
  void didUpdateWidget(covariant VideoReactionSwipe oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && oldWidget.enabled) _stopAnimation();
  }

  @override
  void dispose() {
    _generation++;
    _offset.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.hasBoundedWidth && constraints.maxWidth > 0
          ? constraints.maxWidth : MediaQuery.sizeOf(context).width;
      final reduceMotion = MediaQuery.disableAnimationsOf(context);
      return Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (event) {
          _pressedPointers.add(event.pointer);
          if (_settling) return;
          if (_pressedPointers.length != 1) {
            _returnToCenter();
            return;
          }
          _resetTracking();
          if (widget.enabled) _pointer = event.pointer;
        },
        onPointerUp: (event) {
          _pressedPointers.remove(event.pointer);
          if (_pointer != event.pointer) return;
          _released = true;
          _commitIfReleased(width);
        },
        onPointerCancel: (event) {
          _pressedPointers.remove(event.pointer);
          if (_pointer == event.pointer) _returnToCenter();
        },
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          dragStartBehavior: DragStartBehavior.down,
          onHorizontalDragStart: widget.enabled ? (_) {
            if (_settling) return;
            _dx = 0;
            _tracking = _pointer != null;
          } : null,
          onHorizontalDragUpdate: widget.enabled ? (details) {
            if (!_tracking || _settling) return;
            _dx += details.delta.dx;
            _offset.value = _dx.clamp(-width, width).toDouble();
          } : null,
          onHorizontalDragCancel: widget.enabled ? _returnToCenter : null,
          onHorizontalDragEnd: widget.enabled ? (_) {
            if (_settling) return;
            final distance = _dx;
            if (!_tracking || _pointer == null || distance.abs() < _threshold) {
              _returnToCenter();
              return;
            }
            _tracking = false;
            _pendingReaction = distance > 0
                ? VideoSwipeReaction.like : VideoSwipeReaction.dislike;
            _commitIfReleased(width);
          } : null,
          child: ClipRect(
            child: AnimatedBuilder(
              animation: _offset,
              child: RepaintBoundary(child: widget.child),
              builder: (context, child) {
                final dx = _offset.value;
                final strength = (dx.abs() / (width * .42)).clamp(0.0, 1.0).toDouble();
                final visible = dx.abs() > 1;
                final positive = dx >= 0;
                final color = positive ? const Color(0xFF70F0CE) : const Color(0xFFFF637E);
                // Keep the video subtree mounted at the same position in the
                // widget tree. Only its paint transform and feedback change.
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(color: Color.lerp(Colors.black, color, strength * .18)!),
                    Transform.translate(
                      offset: Offset(dx, 0),
                      transformHitTests: false,
                      child: Transform.rotate(
                        angle: reduceMotion ? 0 : (dx / width).clamp(-1.0, 1.0).toDouble() * .12,
                        transformHitTests: false,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            child!,
                            if (visible)
                              Positioned.fill(
                                child: IgnorePointer(
                                  child: ExcludeSemantics(
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          begin: positive ? Alignment.centerLeft : Alignment.centerRight,
                                          end: positive ? Alignment.centerRight : Alignment.centerLeft,
                                          colors: [color.withValues(alpha: strength * .28), Colors.transparent],
                                        ),
                                        border: Border.all(color: color.withValues(alpha: strength * .7), width: 3),
                                      ),
                                      child: Center(
                                        child: Opacity(
                                          opacity: math.min(1.0, strength * 2.4),
                                          child: Transform.scale(
                                            scale: .75 + strength * .4,
                                            child: Container(
                                              key: const ValueKey('swipe-feedback'),
                                              padding: const EdgeInsets.all(20),
                                              decoration: BoxDecoration(
                                                color: const Color(0xD91B1E23),
                                                shape: BoxShape.circle,
                                                border: Border.all(color: color, width: 3),
                                                boxShadow: [BoxShadow(color: color.withValues(alpha: .3), blurRadius: 24)],
                                              ),
                                              child: Icon(positive ? Icons.favorite_rounded : Icons.thumb_down_rounded,
                                                color: color, size: 46),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      );
    },
  );
}

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';

enum VideoSwipeReaction { like, dislike }

/// A deliberate horizontal drag, independent of the vertical PageView.
/// Child controls (e.g. sliders) win the gesture arena for their own drags.
/// Short/cancelled drags and taps never generate reactions.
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

class _VideoReactionSwipeState extends State<VideoReactionSwipe> {
  double _dx = 0;
  bool _tracking = false;

  void _reset() {
    _dx = 0;
    _tracking = false;
  }

  @override
  void didUpdateWidget(covariant VideoReactionSwipe oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled) _reset();
  }

  @override
  Widget build(BuildContext context) => Listener(
    // Flutter may finish an accepted drag via onDragEnd even on a raw
    // PointerCancelEvent. Clear tracking before gesture-arena dispatch.
    onPointerCancel: (_) => _reset(),
    child: GestureDetector(
    behavior: HitTestBehavior.translucent,
    dragStartBehavior: DragStartBehavior.down,
    onHorizontalDragStart: widget.enabled ? (_) {
      _dx = 0;
      _tracking = true;
    } : null,
    onHorizontalDragUpdate: widget.enabled ? (details) {
      if (_tracking) _dx += details.delta.dx;
    } : null,
    onHorizontalDragCancel: widget.enabled ? _reset : null,
    onHorizontalDragEnd: widget.enabled ? (_) {
      final distance = _dx;
      final accepted = _tracking && distance.abs() >= 60;
      _reset();
      if (accepted && widget.enabled) {
        widget.onReaction(distance > 0
            ? VideoSwipeReaction.like : VideoSwipeReaction.dislike);
      }
    } : null,
    child: widget.child,
    ),
  );
}

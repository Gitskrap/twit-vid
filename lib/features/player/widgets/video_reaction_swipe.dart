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
  bool _released = false;
  int? _pointer;
  VideoSwipeReaction? _pendingReaction;
  final _pressedPointers = <int>{};

  void _reset() {
    _dx = 0;
    _tracking = false;
    _released = false;
    _pointer = null;
    _pendingReaction = null;
  }

  // A recognized drag is not enough: Flutter can invoke onDragEnd on
  // PointerCancelEvent. Commit only when BOTH the recognizer accepts the
  // distance AND the raw pointer is actually released. These callbacks
  // may arrive in either order during dispatch of the same PointerUpEvent.
  void _commitIfReleased() {
    final reaction = _pendingReaction;
    if (!_released || reaction == null) return;
    _reset();
    if (mounted && widget.enabled) widget.onReaction(reaction);
  }

  @override
  void didUpdateWidget(covariant VideoReactionSwipe oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled) _reset();
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: (event) {
      _pressedPointers.add(event.pointer);
      _reset();
      if (widget.enabled && _pressedPointers.length == 1) {
        _pointer = event.pointer;
      }
    },
    onPointerUp: (event) {
      _pressedPointers.remove(event.pointer);
      if (_pointer != event.pointer) return;
      _released = true;
      _commitIfReleased();
    },
    onPointerCancel: (event) {
      _pressedPointers.remove(event.pointer);
      if (_pointer == event.pointer) _reset();
    },
    child: GestureDetector(
      behavior: HitTestBehavior.translucent,
      dragStartBehavior: DragStartBehavior.down,
      onHorizontalDragStart: widget.enabled ? (_) {
        _dx = 0;
        _tracking = _pointer != null;
      } : null,
      onHorizontalDragUpdate: widget.enabled ? (details) {
        if (_tracking) _dx += details.delta.dx;
      } : null,
      onHorizontalDragCancel: widget.enabled ? _reset : null,
      onHorizontalDragEnd: widget.enabled ? (_) {
        final distance = _dx;
        if (!_tracking || _pointer == null || distance.abs() < 60) {
          _reset();
          return;
        }
        _tracking = false;
        _pendingReaction = distance > 0
            ? VideoSwipeReaction.like : VideoSwipeReaction.dislike;
        _commitIfReleased();
      } : null,
      child: widget.child,
    ),
  );
}

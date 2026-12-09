import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../video_audio_provider.dart';

/// Shared local sound control, deliberately outside screen-specific headers.
class VideoAudioButton extends ConsumerWidget {
  const VideoAudioButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final muted = ref.watch(videoMutedProvider);
    return IconButton.filledTonal(
      style: IconButton.styleFrom(
        backgroundColor: const Color(0xF2191B20),
        foregroundColor: muted ? Colors.white : const Color(0xFF70F0CE),
        minimumSize: const Size(48, 48),
        side: const BorderSide(color: Colors.white54),
      ),
      tooltip: muted ? 'Activer le son' : 'Couper le son',
      onPressed: () => ref.read(videoMutedProvider.notifier).toggle(),
      icon: Icon(muted ? Icons.volume_off_rounded : Icons.volume_up_rounded, size: 26),
    );
  }
}

/// Sound is an independent, persistent control, including when captions or
/// the timeline are hidden. It never changes receiver volume during Cast.
class LocalVideoAudioOverlay extends StatelessWidget {
  const LocalVideoAudioOverlay({super.key, required this.visible, required this.child});
  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.paddingOf(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        if (visible)
          Positioned(
            right: insets.right + 9,
            bottom: insets.bottom + 6,
            child: const VideoAudioButton(),
          ),
      ],
    );
  }
}

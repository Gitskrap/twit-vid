import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/models/tweet.dart';
import '../../feed/local_video_reactions_provider.dart';
import '../../feed/x_like_counter.dart';

/// Same private reaction and optimistic state in every orientation and route.
/// Unlike a right swipe, a tap on an already liked heart toggles it off.
class VideoReactionButton extends ConsumerWidget {
  const VideoReactionButton({super.key, required this.tweet,
    this.dislike = false, this.compact = false, this.onDislike});
  final Tweet tweet;
  final bool dislike;
  final bool compact;
  final VoidCallback? onDislike;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reaction = ref.watch(localVideoReactionsProvider).value?[tweet.id]?.value ?? 0;
    final selected = reaction == (dislike ? -1 : 1);
    final color = selected
        ? (dislike ? const Color(0xFFFFB47E) : const Color(0xFFFF637E))
        : Colors.white;
    final icon = dislike
        ? (selected ? Icons.thumb_down_rounded : Icons.thumb_down_outlined)
        : (selected ? Icons.favorite : Icons.favorite_border);
    final label = dislike ? 'Pas pour moi' : publicXLikeCountLabel(tweet);
    final tooltip = dislike ? 'Pas pour moi'
        : selected ? 'Retirer mon J’aime' : 'J’aime';
    void press() {
      final notifier = ref.read(localVideoReactionsProvider.notifier);
      final save = dislike ? notifier.reject(tweet) : notifier.toggle(tweet, 1);
      unawaited(save.catchError((Object error) {
        debugPrint('Unable to save local reaction: $error');
        if (context.mounted) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(
            content: Text('Impossible d’enregistrer ton choix sur le téléphone.'),
          ));
        }
      }));
      if (dislike) onDislike?.call();
    }
    if (compact) {
      return IconButton.filledTonal(
        tooltip: tooltip,
        onPressed: press,
        icon: Icon(icon, color: color),
        style: IconButton.styleFrom(backgroundColor: const Color(0xD91B1E23)),
      );
    }
    return Tooltip(
      message: dislike ? tooltip : '$tooltip dans Twitter vidéo. '
          'Le chiffre reste le nombre public de J’aime sur X, jamais modifié.',
      child: VideoActionButton(icon: icon, color: color, label: label, onTap: press),
    );
  }
}

class VideoActionButton extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback onTap;

  const VideoActionButton({
    super.key,
    required this.icon,
    this.color = Colors.white,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: 60,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.transparent,
              ),
              child: Icon(
                icon,
                color: color,
                size: 32,
                shadows: const [
                  Shadow(
                      offset: Offset(0, 1), blurRadius: 4, color: Colors.black),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                shadows: [
                  Shadow(
                      offset: Offset(0, 1),
                      blurRadius: 2,
                      color: Colors.black54),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

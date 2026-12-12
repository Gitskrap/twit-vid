import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:intl/intl.dart';
import '../../cast/cast_video_button.dart';
import '../../../core/models/tweet.dart';
import '../../../core/navigation/navigation_provider.dart';
import '../../../core/utils/app_logger.dart';
import '../../../core/database/entities.dart';
import '../../subscriptions/subscription_list_screen.dart';
import 'package:flutter/foundation.dart';
import '../../player/widgets/video_reaction_button.dart';
import '../../player/widgets/video_download_button.dart';
import '../persistent_fullscreen_provider.dart';
import '../tweet_detail_screen.dart';

class TweetTextOverlay extends ConsumerStatefulWidget {
  final Tweet tweet;
  final VoidCallback? onFullscreen;
  final bool isFullscreen;
  final VoidCallback? onDislike;

  const TweetTextOverlay({
    super.key,
    required this.tweet,
    this.onFullscreen,
    this.isFullscreen = false,
    this.onDislike,
  });

  @override
  ConsumerState<TweetTextOverlay> createState() => _TweetTextOverlayState();
}

class _TweetTextOverlayState extends ConsumerState<TweetTextOverlay> {
  @override
  Widget build(BuildContext context) {
    // Keep the author card and action column clear of the seek bar.
    final bottomPadding = widget.isFullscreen
        ? 48.0
        : 94.0 + MediaQuery.paddingOf(context).bottom;
    final rightPadding = widget.isFullscreen ? 24.0 : 8.0;

    final immersive = ref.watch(persistentFullscreenProvider);
    final landscape = MediaQuery.orientationOf(context) == Orientation.landscape;
    final insets = MediaQuery.paddingOf(context);
    return Stack(
      children: [
        // Accessible above the video without overlapping the author card.
        Positioned(
          top: landscape ? insets.top + 8 : immersive ? 14 : insets.top + 65,
          right: landscape ? insets.right + 10 : 10,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              VideoDownloadButton(tweet: widget.tweet),
              if (widget.onFullscreen != null) ...[
                IconButton.filledTonal(
                  tooltip: immersive ? 'Quitter le plein écran'
                      : 'Rester en plein écran en changeant de vidéo',
                  onPressed: widget.onFullscreen,
                  icon: Icon(immersive
                      ? Icons.fullscreen_exit : Icons.fullscreen),
                ),
              ],
            ],
          ),
        ),
        // The entire author/caption card is portrait-only.
        if (!landscape) Positioned(
          bottom: bottomPadding,
          left: 12,
          right: widget.isFullscreen ? 100 : 78,
          child: Container(
            decoration: BoxDecoration(
              color: const Color(0xE91B1E23),
              border: Border.all(color: const Color(0x70FFFFFF)),
              borderRadius: BorderRadius.circular(16),
              boxShadow: const [
                BoxShadow(color: Colors.black54, blurRadius: 18, offset: Offset(0, 5)),
              ],
            ),
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildUserHeader(context),
                if (widget.tweet.text.trim().isNotEmpty) ...[
                  const SizedBox(height: 8),
                  _buildTweetText(),
                ],
              ],
            ),
          ),
        ),
        // Action Buttons (Right Side)
        Positioned(
          right: landscape ? insets.right + 10 : rightPadding,
          bottom: landscape ? insets.bottom + 84 : widget.isFullscreen
              ? 60 : 100.0 + insets.bottom,
          child: _buildActionButtons(compact: landscape),
        ),
      ],
    );
  }

  Widget _buildRetrievalIndicator() {
    final via = widget.tweet.retrievedVia;
    final cached = via == null || via.isEmpty;
    final isPublic = via == 'Public';
    final label = cached
        ? 'Cache ancien'
        : isPublic
            ? 'Public'
            : via.startsWith('@') ? via : '@$via';
    return Tooltip(
      message: cached
          ? 'Vidéo enregistrée avant le suivi des comptes : '
              'impossible de déterminer le compte utilisé'
          : isPublic
              ? 'Récupérée sans compte X (service public)'
              : 'Récupérée avec le compte X $label',
      child: Container(
        constraints: const BoxConstraints(maxWidth: 165),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0xB8293238),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              cached ? Icons.storage_outlined
                  : isPublic ? Icons.public : Icons.account_circle_outlined,
              color: const Color(0xFF70F0CE),
              size: 12,
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white70, fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActionButtons({required bool compact}) {
    final replies = widget.tweet.replyCountKnown
        ? _formatCount(widget.tweet.replyCount) : '—';
    return Flex(
      direction: compact ? Axis.horizontal : Axis.vertical,
      mainAxisSize: MainAxisSize.min,
      children: [
        VideoReactionButton(tweet: widget.tweet, compact: compact),
        SizedBox(width: compact ? 4 : 0, height: compact ? 0 : 7),
        VideoReactionButton(tweet: widget.tweet, dislike: true,
            compact: compact, onDislike: widget.onDislike),
        SizedBox(width: compact ? 4 : 0, height: compact ? 0 : 7),
        if (compact)
          IconButton.filledTonal(
            tooltip: 'Réponses : $replies',
            onPressed: () => TweetRepliesSheet.show(context, widget.tweet),
            icon: const Icon(Icons.chat_bubble_outline, color: Colors.white),
            style: IconButton.styleFrom(backgroundColor: const Color(0xD91B1E23)),
          )
        else
          VideoActionButton(icon: Icons.chat_bubble_outline, label: replies,
            onTap: () => TweetRepliesSheet.show(context, widget.tweet)),
        SizedBox(width: compact ? 4 : 0, height: compact ? 0 : 7),
        CastVideoButton(tweet: widget.tweet, compact: compact),
      ],
    );
  }

  String _formatCount(int count) {
    if (count >= 1000000) {
      return '${(count / 1000000).toStringAsFixed(1)}M';
    } else if (count >= 1000) {
      return '${(count / 1000).toStringAsFixed(1)}K';
    }
    return count.toString();
  }

  Widget _buildUserHeader(BuildContext context) {
    final subscriptionState = ref.watch(subscriptionListProvider);
    final isSubscribed = subscriptionState.isSubscribed(widget.tweet.userHandle);

    String dateStr = 'Date indisponible';
    if (widget.tweet.createdAt != null) {
      try {
        final date = widget.tweet.createdAt!.toLocal();
        dateStr = 'Publié le ${DateFormat('dd/MM/yyyy · HH:mm').format(date)}';
      } catch (e) {
        AppLogger.log('XFLOW: Error formatting date: $e');
        dateStr = 'Date indisponible';
      }
    }

    return Row(
      children: [
        GestureDetector(
          onTap: () {
            final handle = widget.tweet.userHandle.replaceFirst('@', '');
            ref.read(navigationProvider.notifier).selectUser(handle);
          },
          child: CircleAvatar(
            radius: 20,
            backgroundColor: Colors.white24,
            backgroundImage: widget.tweet.userAvatarUrlHighRes != null
                ? CachedNetworkImageProvider(widget.tweet.userAvatarUrlHighRes!)
                : null,
            child: widget.tweet.userAvatarUrlHighRes == null
                ? const Icon(Icons.person, color: Colors.white, size: 20)
                : null,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GestureDetector(
                onTap: () {
                  final handle = widget.tweet.userHandle.replaceFirst('@', '');
                  ref.read(navigationProvider.notifier).selectUser(handle);
                },
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        widget.tweet.userHandle,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          shadows: [
                            Shadow(
                                offset: Offset(0, 1),
                                blurRadius: 2,
                                color: Colors.black54),
                          ],
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (isSubscribed) ...[
                      const SizedBox(width: 4),
                      const Icon(Icons.check_circle,
                          color: Colors.blueAccent, size: 16),
                    ],
                  ],
                ),
              ),
              if (dateStr.isNotEmpty)
                Text(
                  dateStr,
                  style: const TextStyle(
                    color: const Color(0xFFE5ECF0),
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                    shadows: [
                      Shadow(
                          offset: Offset(0, 1),
                          blurRadius: 2,
                          color: Colors.black54),
                    ],
                  ),
                ),
              const SizedBox(height: 3),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _buildRetrievalIndicator(),
                  if (widget.tweet.source == 'Découverte')
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 2),
                      child: Text(
                        '✨ Découverte',
                        style: TextStyle(
                          color: Color(0xFF70F0CE),
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        if (!isSubscribed)
          IconButton(
            onPressed: () {
              ref.read(subscriptionListProvider.notifier).toggleSubscription(
                    Subscription(
                      id: widget.tweet.userHandle,
                      screenName: widget.tweet.userHandle.replaceFirst('@', ''),
                      name: widget.tweet.userHandle,
                      profileImageUrl: widget.tweet.userAvatarUrl,
                    ),
                  );
            },
            icon: const Icon(Icons.add, color: Colors.white, size: 20),
            style: IconButton.styleFrom(
              backgroundColor: Colors.blueAccent.withValues(alpha: 0.6),
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
            ),
            tooltip: 'Subscribe',
          ),
      ],
    );
  }

  void _showFullPost() {
    final date = widget.tweet.createdAt == null
        ? 'Date indisponible'
        : 'Publié le ${DateFormat('dd/MM/yyyy à HH:mm').format(widget.tweet.createdAt!.toLocal())}';
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: const Color(0xFF171A1F),
      builder: (sheetContext) => ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.75,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 8, 22, 36),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.tweet.userHandle,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Text(date, style: const TextStyle(color: Color(0xFFE1E6EA), fontSize: 14)),
              const SizedBox(height: 22),
              SelectableText(
                widget.tweet.text,
                style: const TextStyle(fontSize: 17, height: 1.5, color: Colors.white),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTweetText() {
    final text = widget.tweet.text;
    final List<InlineSpan> spans = [];

    // Simple hashtag and mention parsing
    // We need to preserve whitespace, but Dart's split() with RegExp doesn't keep groups.
    final List<String> words = [];
    final matches = RegExp(r'(\s+)').allMatches(text);
    int lastEnd = 0;
    for (final match in matches) {
      if (match.start > lastEnd) {
        words.add(text.substring(lastEnd, match.start));
      }
      words.add(text.substring(match.start, match.end));
      lastEnd = match.end;
    }
    if (lastEnd < text.length) {
      words.add(text.substring(lastEnd));
    }

    for (final word in words) {
      if (word.startsWith('#') && word.length > 1) {
        spans.add(
          WidgetSpan(
            child: GestureDetector(
              onTap: () {
                ref.read(navigationProvider.notifier).selectHashtag(word);
              },
              child: Text(
                word,
                style: const TextStyle(
                  color: Colors.lightBlueAccent,
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                ),
              ),
            ),
          ),
        );
      } else if (word.startsWith('@') && word.length > 1) {
        spans.add(
          WidgetSpan(
            child: GestureDetector(
              onTap: () {
                final handle = word.replaceFirst('@', '');
                ref.read(navigationProvider.notifier).selectUser(handle);
              },
              child: Text(
                word,
                style: const TextStyle(
                  color: Colors.lightBlueAccent,
                  fontWeight: FontWeight.w500,
                  fontSize: 15,
                ),
              ),
            ),
          ),
        );
      } else {
        spans.add(TextSpan(text: word));
      }
    }

    return GestureDetector(
      onTap: _showFullPost,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RichText(
            text: TextSpan(
              children: spans,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15,
                height: 1.4,
                shadows: [
                  Shadow(
                      offset: Offset(0, 1), blurRadius: 2, color: Colors.black),
                ],
              ),
            ),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
          if (widget.tweet.text.length > 100)
            const Padding(
              padding: EdgeInsets.only(top: 4.0),
              child: Text(
                'Lire le tweet complet',
                style: TextStyle(
                  color: Color(0xFF70F0CE),
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
            ),
        ],
      ),
    );
  }
}


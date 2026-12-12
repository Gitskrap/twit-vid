import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/models/tweet.dart';

Uri? downloadableMp4(Tweet tweet) {
  if (!tweet.isVideo) return null;
  for (final raw in tweet.mediaUrls) {
    final url = Uri.tryParse(raw);
    if (url != null && url.scheme == 'https' && url.userInfo.isEmpty &&
        url.host == 'video.twimg.com' && url.port == 443 &&
        url.path.toLowerCase().endsWith('.mp4')) {
      return url;
    }
  }
  return null;
}

class VideoDownloadButton extends StatefulWidget {
  final Tweet tweet;
  const VideoDownloadButton({super.key, required this.tweet});
  @override
  State<VideoDownloadButton> createState() => _VideoDownloadButtonState();
}

class _VideoDownloadButtonState extends State<VideoDownloadButton> {
  static const _channel = MethodChannel('fr.twittervideo.client/media');
  bool _sending = false;

  Future<void> _download(Uri url) async {
    if (_sending) return;
    setState(() => _sending = true);
    var message = 'Impossible de lancer le téléchargement';
    try {
      final destination = await _channel.invokeMethod<String>('downloadMp4', url.toString());
      if (destination == 'public') {
        message = 'Téléchargement lancé dans Téléchargements';
      } else if (destination == 'app') {
        message = 'Téléchargement lancé dans le dossier de l’application';
      }
    } on PlatformException {
      // Never show a signed media URL in an error or log.
    } on MissingPluginException {
      message = 'Téléchargement indisponible sur cet appareil';
    } finally {
      if (mounted) {
        setState(() => _sending = false);
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(message)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final url = downloadableMp4(widget.tweet);
    if (url == null) return const SizedBox.shrink();
    return IconButton.filledTonal(
      tooltip: 'Télécharger la vidéo',
      onPressed: _sending ? null : () => _download(url),
      icon: const Icon(Icons.download_rounded),
    );
  }
}

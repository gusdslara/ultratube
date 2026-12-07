import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/track.dart' show StreamLiveStatus;
import '../player/player_provider.dart';
import '../ultratube/ultratube_store.dart';
import 'offline_media.dart';
import 'ultratube_downloads.dart';

/// "Baixar o que eu assistir": after an item has streamed for a while, a copy
/// is queued for download, so the next play comes from the device.
///
/// Only on Wi-Fi (on mobile data it would pay for every item twice), never
/// for Shorts or lives, and only for what was really watched: the item must
/// still be the one playing [_settle] after it started.
class AutoDownload {
  AutoDownload._();

  static const _settle = Duration(seconds: 20);
  static Timer? _timer;

  static void onStreamed(Ref ref, String videoId, bool video) {
    _timer?.cancel();
    if (!UltratubeDownloads.supported || !ref.read(autoDownloadProvider))
      return;
    _timer = Timer(_settle, () => unawaited(_queue(ref, videoId, video)));
  }

  static Future<void> _queue(Ref ref, String videoId, bool video) async {
    try {
      if (!ref.read(autoDownloadProvider) || NetworkKind.cellular) return;
      final track = ref.read(playerProvider).currentTrack;
      if (track == null || track.youtubeVideoId != videoId) return;
      if (!track.spotifyId.startsWith('youtube:'))
        return; // Shorts, music catalog
      if (track.liveStatus == StreamLiveStatus.live) return;
      await OfflineMedia.ensureLoaded();
      // A video file also serves audio-only plays.
      if (OfflineMedia.known(videoId, video: true) ||
          OfflineMedia.known(videoId, video: video))
        return;
      await const UltratubeDownloads().enqueue(
        track,
        video: video,
        maxHeight: readStreamProfile(ref.read).maxHeight,
      );
      debugPrint(
        'Ultratube: download automático de $videoId (${video ? 'vídeo' : 'áudio'})',
      );
    } catch (error) {
      debugPrint('Ultratube: download automático falhou: $error');
    }
  }
}

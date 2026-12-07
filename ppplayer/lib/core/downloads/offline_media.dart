import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'ultratube_downloads.dart';

/// Finished downloads by YouTube video id, so any play of that video — from
/// the feed, search, the queue or Downloads — uses the file on the device
/// instead of streaming it again.
///
/// Kept in memory and refreshed from the download queue's change events, so
/// a lookup at play time costs nothing.
class OfflineMedia {
  OfflineMedia._();

  static final _video = <String, String>{};
  static final _audio = <String, String>{};

  /// Every (id, video) pair with a job in the queue, whatever its state.
  /// Auto-download uses it so a failed or canceled item is not retried on
  /// each play.
  static final _known = <String>{};

  /// Files that failed to open: skipped until the index changes again.
  static final _broken = <String>{};

  static Future<void>? _loading;
  static StreamSubscription<void>? _changes;
  static Timer? _debounce;
  static final _listeners = <VoidCallback>{};

  static String _key(String id, bool video) => '$id|${video ? 'v' : 'a'}';

  /// Loads the index once and follows the queue afterwards.
  static Future<void> ensureLoaded() {
    if (!UltratubeDownloads.supported) return Future.value();
    _changes ??= const UltratubeDownloads().changes.listen(
      // Progress ticks arrive many times a second: refresh once they settle.
      (_) {
        _debounce?.cancel();
        _debounce = Timer(const Duration(milliseconds: 400), () => unawaited(refresh()));
      },
      onError: (Object _) {},
    );
    return _loading ??= refresh();
  }

  static Future<void> refresh() async {
    try {
      final jobs = await const UltratubeDownloads().list();
      _video.clear();
      _audio.clear();
      _known.clear();
      for (final job in jobs) {
        final id = job.videoId;
        if (id == null) continue;
        if (job.state != DownloadState.canceled)
          _known.add(_key(id, job.video));
        final file = job.file;
        if (job.state != DownloadState.done || file == null) continue;
        (job.video ? _video : _audio)[id] = file;
      }
      _broken.clear();
      for (final listener in _listeners.toList()) {
        listener();
      }
    } catch (error) {
      debugPrint('Ultratube: índice de downloads indisponível: $error');
    }
  }

  static void addListener(VoidCallback listener) => _listeners.add(listener);
  static void removeListener(VoidCallback listener) =>
      _listeners.remove(listener);

  static String? _existing(String? path) {
    if (path == null || _broken.contains(path)) return null;
    return File(path).existsSync() ? path : null;
  }

  /// Downloaded video file for [id], if any.
  static String? videoFile(String id) => _existing(_video[id]);

  /// Downloaded audio-only file for [id], if any.
  static String? audioFile(String id) => _existing(_audio[id]);

  static bool has(String id) => videoFile(id) != null || audioFile(id) != null;

  /// File to play [id] from. With [video] only a video file will do (the
  /// picture is wanted); audio-only playback takes the audio file, or the
  /// video file when that is all there is.
  static Future<({String path, bool video})?> lookup(
    String id, {
    required bool video,
  }) async {
    await ensureLoaded();
    final videoPath = videoFile(id);
    if (video) return videoPath == null ? null : (path: videoPath, video: true);
    final audioPath = audioFile(id);
    if (audioPath != null) return (path: audioPath, video: false);
    return videoPath == null ? null : (path: videoPath, video: true);
  }

  /// Whether a download of [id] (finished or not) is already in the queue.
  static bool known(String id, {required bool video}) =>
      _known.contains(_key(id, video));

  /// The file at [path] could not be played: stream instead until the
  /// downloads change.
  static void markBroken(String path) => _broken.add(path);
}

/// Bumps whenever the set of downloaded files changes, so widgets showing
/// "Baixado" badges rebuild: `ref.watch(offlineMediaProvider)`.
final offlineMediaProvider = NotifierProvider<OfflineMediaNotifier, int>(
  OfflineMediaNotifier.new,
);

class OfflineMediaNotifier extends Notifier<int> {
  @override
  int build() {
    void changed() => state = state + 1;
    OfflineMedia.addListener(changed);
    ref.onDispose(() => OfflineMedia.removeListener(changed));
    unawaited(OfflineMedia.ensureLoaded());
    return 0;
  }
}

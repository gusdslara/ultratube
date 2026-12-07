import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/yt_models.dart';
import '../../core/downloads/offline_media.dart';
import '../../core/downloads/ultratube_downloads.dart';
import '../../core/player/player_provider.dart';
import '../../core/services/settings_provider.dart';
import '../../core/theme/ultratube_theme.dart';
import '../../core/ultratube/ultratube_store.dart';
import '../ultratube/yt_widgets.dart';

enum _Filter { all, video, audio }

/// Catalog item for a download: same identity as the online video, cover
/// and length from the copy on the device.
YtItem downloadItem(DownloadJob job) => YtItem(
  kind: YtKind.video,
  url: job.url,
  title: job.title,
  channel: job.artist,
  artist: job.artist,
  cover: job.coverFile != null ? Uri.file(job.coverFile!).toString() : job.cover,
  duration: job.durationSeconds ?? 0,
);

/// Plays [job] on the regular watch page, with the other finished downloads
/// (in [order]) as the queue. The player takes the files on the device, so
/// it starts at once and works without internet.
Future<void> playDownload(
  BuildContext context,
  WidgetRef ref,
  DownloadJob job,
  List<DownloadJob> order, {
  bool shuffle = false,
}) async {
  HapticFeedback.selectionClick();
  final ready = [
    for (final j in order)
      if (j.state == DownloadState.done && j.videoId != null) j,
  ];
  if (shuffle) ready.shuffle(Random());
  if (!ready.contains(job)) ready.insert(0, job);
  if (shuffle) {
    ready
      ..remove(job)
      ..insert(0, job);
  }
  final items = [for (final j in ready) downloadItem(j)];
  final tracks = [for (final i in items) i.toTrack()];
  final index = ready.indexOf(job);
  final id = job.videoId;
  if (id == null) return;

  await OfflineMedia.ensureLoaded();
  if (!OfflineMedia.has(id)) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Arquivo não encontrado no aparelho. Baixe de novo.')),
      );
    }
    return;
  }
  // An audio download plays as audio; a video one follows "Só áudio".
  final picture = job.video && !ref.read(audioOnlyProvider);
  await ref.read(settingsProvider.notifier).setPlayerView(picture ? PlayerView.video : PlayerView.artwork);
  // Sets the current item synchronously, so the watch page finds it playing
  // and does not start it again.
  unawaited(ref.read(playerProvider.notifier).playTrack(tracks[index], queue: tracks, queueIndex: index));
  if (context.mounted) context.push('/watch?v=$id', extra: items[index]);
}

/// Offline copies, YouTube style: what is on the device first, then what is
/// still downloading.
class DownloadsScreen extends ConsumerStatefulWidget {
  const DownloadsScreen({super.key});

  @override
  ConsumerState<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends ConsumerState<DownloadsScreen> {
  _Filter _filter = _Filter.all;

  bool _matches(DownloadJob j) => switch (_filter) {
    _Filter.all => true,
    _Filter.audio => !j.video,
    _Filter.video => j.video,
  };

  Future<void> _confirmRemove(DownloadJob job) async {
    final remove = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remover download?'),
        content: Text(
          job.state == DownloadState.done
              ? '"${job.title}" será apagado deste aparelho. Ao tocar de novo, ele volta a usar a internet.'
              : 'O download de "${job.title}" será cancelado.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Manter')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Remover')),
        ],
      ),
    );
    if (remove == true) await const UltratubeDownloads().remove(job.id);
  }

  @override
  Widget build(BuildContext context) {
    final downloads = ref.watch(downloadsProvider);
    final auto = ref.watch(autoDownloadProvider);
    final jobs = downloads.value ?? const <DownloadJob>[];
    final done = [for (final j in jobs) if (j.state == DownloadState.done && _matches(j)) j];
    final pending = [for (final j in jobs) if (j.state != DownloadState.done && _matches(j)) j];
    final totalBytes = jobs.fold<int>(0, (sum, j) => sum + (j.size ?? 0));
    final doneCount = jobs.where((j) => j.state == DownloadState.done).length;

    return SafeArea(
      bottom: false,
      child: CustomScrollView(
        slivers: [
          SliverAppBar(
            floating: true,
            title: const Text('Downloads'),
            actions: [
              IconButton(tooltip: 'Buscar', icon: const Icon(Icons.search), onPressed: () => context.push('/search')),
            ],
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(UT.s4, 0, UT.s4, UT.s2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    doneCount == 0
                        ? 'Tocam na hora, sem anúncios e sem internet.'
                        : '$doneCount ${doneCount == 1 ? 'item' : 'itens'} · ${_formatBytes(totalBytes)} neste aparelho',
                    style: const TextStyle(color: UT.text2, fontSize: 13),
                  ),
                  if (done.isNotEmpty) ...[
                    const SizedBox(height: UT.s3),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(backgroundColor: UT.text, foregroundColor: UT.bg, minimumSize: const Size(0, 44)),
                            onPressed: () => playDownload(context, ref, done.first, done),
                            icon: const Icon(Icons.play_arrow_rounded),
                            label: const Text('Tocar tudo'),
                          ),
                        ),
                        const SizedBox(width: UT.s2),
                        Expanded(
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                            onPressed: () => playDownload(
                              context,
                              ref,
                              done[Random().nextInt(done.length)],
                              done,
                              shuffle: true,
                            ),
                            icon: const Icon(Icons.shuffle_rounded),
                            label: const Text('Aleatório'),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: UT.s3),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final (filter, label) in const [
                          (_Filter.all, 'Tudo'),
                          (_Filter.video, 'Vídeos'),
                          (_Filter.audio, 'Músicas e áudio'),
                        ])
                          Padding(
                            padding: const EdgeInsets.only(right: UT.s2),
                            child: ChoiceChip(
                              label: Text(label),
                              selected: _filter == filter,
                              showCheckmark: false,
                              onSelected: (_) => setState(() => _filter = filter),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: UT.s4),
              secondary: const Icon(Icons.download_for_offline_outlined),
              title: const Text('Baixar o que eu assistir'),
              subtitle: const Text('No Wi-Fi, guarda cada vídeo e música que você tocar. Da próxima vez, toca do aparelho.'),
              value: auto,
              onChanged: ref.read(autoDownloadProvider.notifier).set,
            ),
          ),
          if (downloads.isLoading && jobs.isEmpty)
            const SliverToBoxAdapter(
              child: Padding(padding: EdgeInsets.all(UT.s5), child: LinearProgressIndicator()),
            )
          else if (downloads.hasError)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(UT.s5),
                child: Text(
                  'Não foi possível ler os downloads.\n${downloads.error}',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            )
          else if (done.isEmpty && pending.isEmpty)
            SliverFillRemaining(hasScrollBody: false, child: _EmptyState(filter: _filter))
          else ...[
            if (pending.isNotEmpty) ...[
              _Header('Baixando', '${pending.where((j) => j.active).length} na fila'),
              SliverList.builder(
                itemCount: pending.length,
                itemBuilder: (context, i) => _DownloadRow(job: pending[i], onRemove: () => _confirmRemove(pending[i])),
              ),
            ],
            if (done.isNotEmpty) ...[
              if (pending.isNotEmpty) _Header('No aparelho', '${done.length}'),
              SliverList.builder(
                itemCount: done.length,
                itemBuilder: (context, i) => _DownloadRow(
                  job: done[i],
                  onTap: () => playDownload(context, ref, done[i], done),
                  onRemove: () => _confirmRemove(done[i]),
                ),
              ),
            ],
          ],
          const SliverToBoxAdapter(child: SizedBox(height: 140)),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.title, this.detail);
  final String title;
  final String detail;
  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(UT.s4, UT.s4, UT.s4, UT.s2),
      child: Row(
        children: [
          Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          const SizedBox(width: UT.s2),
          Text(detail, style: const TextStyle(color: UT.text2, fontSize: 13)),
        ],
      ),
    ),
  );
}

/// Same shape as the "up next" rows: 16:9 thumbnail, title, channel and
/// what is on the device (size, resolution) or the download progress.
class _DownloadRow extends StatelessWidget {
  const _DownloadRow({required this.job, required this.onRemove, this.onTap});

  final DownloadJob job;
  final VoidCallback? onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    const api = UltratubeDownloads();
    final item = downloadItem(job);
    final failed = job.state == DownloadState.failed;
    final status = switch (job.state) {
      DownloadState.queued => 'Na fila',
      DownloadState.running => 'Baixando ${(job.progress * 100).round()}%',
      DownloadState.done => [
        job.video ? (job.resolution ?? 'Vídeo') : 'Áudio',
        if (job.size != null) _formatBytes(job.size!),
      ].join(' · '),
      DownloadState.failed => 'Falhou: ${job.error ?? 'erro desconhecido'}',
      DownloadState.canceled => 'Cancelado',
    };

    return InkWell(
      onTap: onTap,
      onLongPress: onRemove,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(UT.s3, 6, 0, 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 160,
              child: Stack(
                children: [
                  Opacity(opacity: job.state == DownloadState.done ? 1 : 0.55, child: Thumbnail(item, radius: UT.rSm, cacheWidth: 160)),
                  if (!job.video)
                    const Positioned(
                      left: 6,
                      bottom: 6,
                      child: _Chip(icon: Icons.headphones, label: 'Áudio'),
                    ),
                  if (job.active)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: ClipRRect(
                        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(UT.rSm)),
                        child: LinearProgressIndicator(
                          minHeight: 3,
                          color: UT.red,
                          backgroundColor: Colors.black45,
                          value: job.state == DownloadState.running && job.progress > 0 ? job.progress : null,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: UT.s3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    job.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.28, color: UT.text),
                  ),
                  const SizedBox(height: 4),
                  if (job.artist.isNotEmpty)
                    Text(job.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: UT.text2)),
                  Row(
                    children: [
                      if (job.state == DownloadState.done) ...[
                        const Icon(Icons.download_done, size: 14, color: UT.text2),
                        const SizedBox(width: 4),
                      ],
                      Flexible(
                        child: Text(
                          status,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: failed ? Theme.of(context).colorScheme.error : UT.text2),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            switch (job.state) {
              DownloadState.queued || DownloadState.running => IconButton(
                tooltip: 'Cancelar',
                icon: const Icon(Icons.close, size: 20, color: UT.text2),
                onPressed: () => api.cancel(job.id),
              ),
              DownloadState.failed || DownloadState.canceled => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Tentar de novo',
                    icon: const Icon(Icons.refresh, size: 20, color: UT.text2),
                    onPressed: () => api.retry(job.id),
                  ),
                  IconButton(
                    tooltip: 'Remover',
                    icon: const Icon(Icons.delete_outline, size: 20, color: UT.text2),
                    onPressed: onRemove,
                  ),
                ],
              ),
              DownloadState.done => IconButton(
                tooltip: 'Apagar do aparelho',
                icon: const Icon(Icons.delete_outline, size: 20, color: UT.text2),
                onPressed: onRemove,
              ),
            },
          ],
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.icon, required this.label});
  final IconData icon;
  final String label;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
    decoration: BoxDecoration(color: const Color(0xCC000000), borderRadius: BorderRadius.circular(4)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 12, color: Colors.white),
        const SizedBox(width: 3),
        Text(label, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
      ],
    ),
  );
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.filter});
  final _Filter filter;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(UT.s8),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.download_for_offline_outlined, size: 56, color: UT.text2),
          const SizedBox(height: UT.s4),
          Text(
            switch (filter) {
              _Filter.all => 'Nada baixado ainda',
              _Filter.audio => 'Nenhuma música ou áudio baixado',
              _Filter.video => 'Nenhum vídeo baixado',
            },
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: UT.s2),
          const Text(
            'No vídeo, toque em "Baixar", ou ligue "Baixar o que eu assistir" acima.',
            textAlign: TextAlign.center,
            style: TextStyle(color: UT.text2),
          ),
          const SizedBox(height: UT.s5),
          FilledButton.tonalIcon(
            onPressed: () => context.go('/home'),
            icon: const Icon(Icons.home_outlined),
            label: const Text('Ir para o Início'),
          ),
        ],
      ),
    );
  }
}

String _formatBytes(int bytes) {
  if (bytes <= 0) return '0 MB';
  final mb = bytes / (1024 * 1024);
  return mb >= 1024 ? '${(mb / 1024).toStringAsFixed(1)} GB' : '${mb.toStringAsFixed(mb < 10 ? 1 : 0)} MB';
}

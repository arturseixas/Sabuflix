import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import '../data/models.dart';
import '../data/playback.dart';
import '../data/reco_service.dart';
import '../screens/player.dart';
import 'common.dart';
import 'posters.dart';

/// "Continuar assistindo": cartões largos com a barra de progresso; toca direto.
class ContinueWatchingRow extends StatelessWidget {
  const ContinueWatchingRow({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Playback.instance,
    builder: (context, _) {
      final entries = Playback.instance.continueWatching();
      if (entries.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(bottom: 34),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionHeader(title: 'Continuar assistindo'),
            SizedBox(
              height: 152,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: entries.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (context, i) => _ContinueCard(entry: entries[i]),
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _ContinueCard extends StatelessWidget {
  const _ContinueCard({required this.entry});
  final WatchEntry entry;

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final ep = e.episode;
    final remaining = e.duration - e.position;
    final minutes = remaining.inMinutes;
    final r = BorderRadius.circular(6);
    return SizedBox(
      width: 220,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: r,
            child: SizedBox(
              height: 124,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  NetImage(e.meta.backgroundUrl, fallbackText: e.meta.name),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x00000000), Color(0xB3000000)],
                      ),
                    ),
                  ),
                  const Center(child: Icon(Icons.play_circle_outline_rounded, color: Colors.white, size: 38)),
                  Positioned(
                    left: 10,
                    right: 10,
                    bottom: 10,
                    child: Text(
                      [
                        if (ep != null) 'T${ep.season}:E${ep.number}',
                        if (minutes > 0) 'faltam $minutes min',
                      ].join(' · '),
                      style: Sx.ui(size: 11, weight: FontWeight.w600),
                    ),
                  ),
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: LinearProgressIndicator(
                      value: e.fraction,
                      minHeight: 3,
                      backgroundColor: const Color(0x55FFFFFF),
                      color: Sx.textPrimary,
                    ),
                  ),
                  Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      onTap: () => openPlayer(context, e.meta, episode: ep),
                      onLongPress: () => openDetails(context, e.meta),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 7),
          Text(
            e.meta.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Sx.ui(size: 12.5, color: Sx.textSecondary, weight: FontWeight.w500),
          ),
        ],
      ),
    );
  }
}

/// "Para você", "Porque você viu X" e "Quem viu X também viu".
class PersonalRows extends StatefulWidget {
  const PersonalRows({super.key});

  @override
  State<PersonalRows> createState() => _PersonalRowsState();
}

class _PersonalRowsState extends State<PersonalRows> {
  @override
  void initState() {
    super.initState();
    RecoService.instance.refresh();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: RecoService.instance,
    builder: (context, _) {
      final s = RecoService.instance;
      final recs = s.home;
      final width = rowPosterWidth(context);
      if (recs == null) {
        // Primeira montagem: esqueleto só para quem já tem histórico.
        if (!s.loading || Playback.instance.history.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 34),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHeader(title: 'Para você'),
              PosterRowSkeleton(posterWidth: width),
            ],
          ),
        );
      }
      Widget row(String title, List<MetaPreview> items) => Padding(
        padding: const EdgeInsets.only(bottom: 34),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeader(title: title),
            PosterRow(items: items, posterWidth: width),
          ],
        ),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (recs.weekly.isNotEmpty) row('Sua seleção da semana', recs.weekly),
          if (recs.forYou.isNotEmpty) row('Para você', recs.forYou),
          if (recs.because case final b?) row(b.title, b.items),
          if (recs.alsoWatched case final a?) row(a.title, a.items),
        ],
      );
    },
  );
}

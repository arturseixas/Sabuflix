import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import '../data/models.dart';
import '../data/playback.dart';
import '../data/streams.dart';
import 'external_ui.dart';

/// Nome do idioma em português a partir do código da faixa ("por", "eng", "hin"...).
String languageName(String? code) {
  final c = (code ?? '').toLowerCase().split(RegExp('[-_]')).first;
  return switch (c) {
    'por' || 'pt' || 'pob' || 'pb' => 'Português',
    'eng' || 'en' => 'Inglês',
    'hin' || 'hi' => 'Hindi',
    'spa' || 'es' => 'Espanhol',
    'fre' || 'fra' || 'fr' => 'Francês',
    'ita' || 'it' => 'Italiano',
    'ger' || 'deu' || 'de' => 'Alemão',
    'jpn' || 'ja' => 'Japonês',
    'kor' || 'ko' => 'Coreano',
    'chi' || 'zho' || 'zh' => 'Chinês',
    'rus' || 'ru' => 'Russo',
    'tam' || 'ta' => 'Tâmil',
    'tel' || 'te' => 'Télugo',
    'swe' || 'sv' => 'Sueco',
    'dan' || 'da' => 'Dinamarquês',
    'pol' || 'pl' => 'Polonês',
    'tur' || 'tr' => 'Turco',
    'ara' || 'ar' => 'Árabe',
    _ => code == null || code.isEmpty || c == 'und' ? 'Faixa' : code.toUpperCase(),
  };
}

/// Alternância Legendado | Dublado, ligada à preferência salva no aparelho.
class AudioModeToggle extends StatelessWidget {
  const AudioModeToggle({super.key, this.onChanged, this.compact = false});
  final ValueChanged<AudioMode>? onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Playback.instance,
    builder: (context, _) {
      final current = Playback.instance.mode;
      return Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: const Color(0x0DFFFFFF),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: Sx.strong),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final m in AudioMode.values)
              _Segment(
                label: m.label,
                selected: m == current,
                compact: compact,
                onTap: () {
                  if (m == current) return;
                  HapticFeedback.selectionClick();
                  Playback.instance.setMode(m);
                  onChanged?.call(m);
                },
              ),
          ],
        ),
      );
    },
  );
}

class _Segment extends StatelessWidget {
  const _Segment({required this.label, required this.selected, required this.onTap, required this.compact});
  final String label;
  final bool selected;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 16, vertical: compact ? 6 : 8),
      decoration: BoxDecoration(
        color: selected ? Sx.textPrimary : Colors.transparent,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: Sx.ui(
          size: compact ? 11.5 : 12.5,
          weight: FontWeight.w600,
          color: selected ? Sx.canvas : Sx.textSecondary,
        ),
      ),
    ),
  );
}

/// Resultado da lista de versões: null em [source] significa "automático".
typedef VersionChoice = ({StreamSource? source, AudioMode mode});

/// Lista de versões: automático no topo e cada fonte descrita por qualidade,
/// tamanho e áudio, sem nomes de sites ou addons.
Future<VersionChoice?> showVersionsSheet(
  BuildContext context, {
  required String type,
  required String videoId,
  bool indianTitle = false,
  String? currentUrl,
  MetaPreview? meta,
  Episode? episode,
}) {
  return showModalBottomSheet<VersionChoice>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Sx.glassStrong,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (_) => _VersionsSheet(
      type: type,
      videoId: videoId,
      indianTitle: indianTitle,
      currentUrl: currentUrl,
      meta: meta,
      episode: episode,
    ),
  );
}

class _VersionsSheet extends StatefulWidget {
  const _VersionsSheet({
    required this.type,
    required this.videoId,
    required this.indianTitle,
    this.currentUrl,
    this.meta,
    this.episode,
  });
  final MetaPreview? meta;
  final Episode? episode;
  final String type;
  final String videoId;
  final bool indianTitle;
  final String? currentUrl;

  @override
  State<_VersionsSheet> createState() => _VersionsSheetState();
}

class _VersionsSheetState extends State<_VersionsSheet> {
  late Future<List<StreamSource>> _future = _load();

  Future<List<StreamSource>> _load() =>
      Playback.instance.versions(widget.type, widget.videoId, Playback.instance.mode, indianTitle: widget.indianTitle);

  void _pick(StreamSource? s) => Navigator.of(context).pop<VersionChoice>((source: s, mode: Playback.instance.mode));

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * 0.8;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 10),
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(color: Sx.strong, borderRadius: BorderRadius.circular(2)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
            child: Row(
              children: [
                Expanded(child: Text('VERSÕES', style: Sx.title(16))),
                AudioModeToggle(compact: true, onChanged: (_) => setState(() => _future = _load())),
              ],
            ),
          ),
          Flexible(
            child: FutureBuilder<List<StreamSource>>(
              future: _future,
              builder: (context, snap) {
                if (!snap.hasData) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 48),
                    child: Center(
                      child: SizedBox.square(dimension: 26, child: CircularProgressIndicator(strokeWidth: 2)),
                    ),
                  );
                }
                final list = snap.data!;
                if (list.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(20, 24, 20, 40),
                    child: Text(
                      'Este título ainda não está disponível.',
                      textAlign: TextAlign.center,
                      style: Sx.prose(size: 14, color: Sx.textSecondary),
                    ),
                  );
                }
                return ListView(
                  shrinkWrap: true,
                  padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 16),
                  children: [
                    _VersionTile(
                      title: 'Automático',
                      subtitle: 'Escolhe a melhor versão e troca sozinho se ela falhar',
                      icon: Icons.auto_awesome_rounded,
                      selected: widget.currentUrl == null,
                      onTap: () => _pick(null),
                    ),
                    const Divider(height: 1, indent: 20, endIndent: 20, color: Sx.hairline),
                    for (final s in list)
                      _VersionTile(
                        title: s.qualityLabel,
                        subtitle: [s.audioLabel, if (s.detailLabel.isNotEmpty) s.detailLabel].join(' · '),
                        selected: widget.currentUrl == s.url,
                        onTap: () => _pick(s),
                        // Web Video Caster / copiar link desta versão.
                        onMore: widget.meta == null
                            ? null
                            : () =>
                                  showExternalActions(context, source: s, meta: widget.meta!, episode: widget.episode),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _VersionTile extends StatelessWidget {
  const _VersionTile({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
    this.icon,
    this.onMore,
  });
  final String title;
  final String subtitle;
  final bool selected;
  final IconData? icon;
  final VoidCallback onTap;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
      child: Row(
        children: [
          SizedBox(
            width: 52,
            child: icon != null
                ? Icon(icon, size: 20, color: Sx.textPrimary)
                : Text(title, style: Sx.ui(size: 14, weight: FontWeight.w700)),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (icon != null) Text(title, style: Sx.ui(size: 14, weight: FontWeight.w600)),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Sx.ui(size: 12.5, color: Sx.textSecondary, weight: FontWeight.w400),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Icon(
            selected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
            size: 20,
            color: selected ? Sx.textPrimary : Sx.textMuted,
          ),
          if (onMore != null)
            IconButton(
              tooltip: 'Web Video Caster ou copiar link',
              onPressed: onMore,
              icon: const Icon(Icons.more_vert_rounded, size: 20, color: Sx.textSecondary),
            ),
        ],
      ),
    ),
  );
}

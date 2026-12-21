import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/theme.dart';
import '../data/downloads.dart' show formatBytes;
import '../data/updates.dart';
import 'common.dart';

/// Procura versão nova ao abrir o app e ao voltar para ele, e avisa uma vez.
class UpdateChecker extends StatefulWidget {
  const UpdateChecker({super.key, required this.child});
  final Widget child;

  @override
  State<UpdateChecker> createState() => _UpdateCheckerState();
}

class _UpdateCheckerState extends State<UpdateChecker> {
  late final AppLifecycleListener _lifecycle;
  bool _showing = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _check);
    // Espera o app assentar: o aviso não disputa a atenção com a abertura.
    Timer(const Duration(seconds: 3), _check);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    final updater = Updater.instance;
    if (_showing || !mounted || !updater.enabled) return;
    await updater.check();
    if (!mounted || !await updater.shouldPrompt() || !mounted) return;
    if (_showing) return;
    _showing = true;
    await showUpdateSheet(context);
    _showing = false;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Aviso de versão nova, com o que mudou e o botão que baixa e instala.
Future<void> showUpdateSheet(BuildContext context) async {
  final updated = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Sx.glassStrong,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (_) => const _UpdateSheet(),
  );
  if (updated != true) await Updater.instance.snooze();
}

class _UpdateSheet extends StatefulWidget {
  const _UpdateSheet();

  @override
  State<_UpdateSheet> createState() => _UpdateSheetState();
}

class _UpdateSheetState extends State<_UpdateSheet> {
  bool _opened = false;

  Future<void> _install() async {
    final ok = await Updater.instance.install();
    if (!mounted) return;
    if (ok) setState(() => _opened = true);
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return ListenableBuilder(
      listenable: Updater.instance,
      builder: (context, _) {
        final u = Updater.instance.available;
        if (u == null) return const SizedBox(height: 120);
        final progress = Updater.instance.progress;
        final error = Updater.instance.error;
        final size = formatBytes(u.sizeBytes);
        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
          child: Padding(
            padding: EdgeInsets.fromLTRB(22, 22, 22, bottom + 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const SabuflixMark(size: 26),
                    const SizedBox(width: 12),
                    Expanded(child: Text('NOVA VERSÃO', style: Sx.title(17))),
                    Text(
                      ['Build ${u.build}', ?size].join(' · '),
                      style: Sx.ui(size: 12, color: Sx.textSecondary, weight: FontWeight.w400),
                    ),
                  ],
                ),
                if (u.notes.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Text(u.notes, style: Sx.prose(size: 13, color: Sx.textSecondary, height: 1.5)),
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                if (progress != null) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      value: progress > 0 ? progress : null,
                      minHeight: 3,
                      backgroundColor: Sx.hairline,
                      color: Sx.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    progress >= 1
                        ? (Updater.instance.isWindows ? 'Verificando o instalador…' : 'Abrindo o instalador…')
                        : 'Baixando… ${(progress * 100).floor()}%',
                    textAlign: TextAlign.center,
                    style: Sx.ui(size: 12.5, color: Sx.textSecondary),
                  ),
                ] else if (_opened) ...[
                  Text(
                    'Toque em "Atualizar" no instalador do Android. Se ele pedir, permita instalar apps do Sabuflix.',
                    textAlign: TextAlign.center,
                    style: Sx.prose(size: 13, color: Sx.textSecondary),
                  ),
                  const SizedBox(height: 14),
                  SxButton(label: 'Abrir de novo', kind: SxButtonKind.outline, expand: true, onTap: _install),
                ] else ...[
                  if (error != null) ...[
                    Text(
                      error,
                      textAlign: TextAlign.center,
                      style: Sx.ui(size: 12.5, color: const Color(0xFFE5484D), weight: FontWeight.w400),
                    ),
                    const SizedBox(height: 12),
                  ],
                  SxButton(label: 'Atualizar', icon: Icons.system_update_rounded, expand: true, onTap: _install),
                  if (Updater.instance.isWindows) ...[
                    const SizedBox(height: 8),
                    Text('O Sabuflix fecha ao abrir o instalador.', style: Sx.prose(size: 12, color: Sx.textSecondary)),
                  ],
                  const SizedBox(height: 10),
                  if (error != null)
                    SxButton(
                      label: 'Baixar pelo navegador',
                      kind: SxButtonKind.outline,
                      expand: true,
                      onTap: () => launchUrl(Uri.parse(u.url), mode: LaunchMode.externalApplication),
                    )
                  else
                    SxButton(
                      label: 'Depois',
                      kind: SxButtonKind.outline,
                      expand: true,
                      onTap: () => Navigator.of(context).pop(false),
                    ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Rodapé discreto com a versão do app e a busca manual por atualização.
class AppVersionFooter extends StatefulWidget {
  const AppVersionFooter({super.key});

  @override
  State<AppVersionFooter> createState() => _AppVersionFooterState();
}

class _AppVersionFooterState extends State<AppVersionFooter> {
  bool _checking = false;
  String? _message;

  Future<void> _check() async {
    final updater = Updater.instance;
    if (!updater.enabled || _checking) return;
    setState(() {
      _checking = true;
      _message = null;
    });
    final u = await updater.check(force: true);
    if (!mounted) return;
    setState(() {
      _checking = false;
      _message = updater.checkFailed
          ? 'Não foi possível consultar as atualizações.'
          : u == null ? 'Você está na versão mais recente.' : null;
    });
    if (u != null) await showUpdateSheet(context);
  }

  @override
  Widget build(BuildContext context) {
    final updater = Updater.instance;
    final label = updater.enabled ? 'Sabuflix · build ${updater.currentBuild}' : 'Sabuflix · versão de desenvolvimento';
    return ListenableBuilder(
      listenable: updater,
      builder: (context, _) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _check,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          child: Column(
            children: [
              Text(
                label,
                style: Sx.ui(size: 11.5, color: Sx.textMuted, weight: FontWeight.w400),
              ),
              if (updater.enabled) ...[
                const SizedBox(height: 4),
                Text(
                  _checking
                      ? 'Procurando…'
                      : _message ?? (updater.available != null ? 'Atualização disponível' : 'Procurar atualização'),
                  style: Sx.ui(
                    size: 11.5,
                    color: updater.available != null ? Sx.textPrimary : Sx.textSecondary,
                    weight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

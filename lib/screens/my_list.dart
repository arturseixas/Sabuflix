import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import '../data/library.dart';
import '../widgets/common.dart';
import '../widgets/posters.dart';
import 'shell.dart';

class MyListScreen extends StatelessWidget {
  const MyListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return ListenableBuilder(
      listenable: Library.instance,
      builder: (context, _) {
        final list = Library.instance.myList;
        final recent = Library.instance.recent;
        return CustomScrollView(
          slivers: [
            const SliverToBoxAdapter(child: TopBar()),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (list.isEmpty
                              ? 'Sua prateleira pessoal'
                              : '${list.length} ${list.length == 1 ? 'título guardado' : 'títulos guardados'}')
                          .toUpperCase(),
                      style: Sx.eyebrow(color: Sx.textMuted, size: 9.5),
                    ),
                    const SizedBox(height: 8),
                    Text('MINHA LISTA', style: Sx.title(30)),
                  ],
                ),
              ),
            ),
            if (list.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
                  child: Column(
                    children: [
                      const Icon(Icons.bookmark_border_rounded, color: Sx.textMuted, size: 36),
                      const SizedBox(height: 16),
                      Text(
                        'Guarde aqui os filmes e séries que você quer ver. Toque em “Minha lista” em qualquer título.',
                        textAlign: TextAlign.center,
                        style: Sx.prose(color: Sx.textSecondary, size: 14.5),
                      ),
                      const SizedBox(height: 22),
                      SxButton(
                        label: 'Explorar a coleção',
                        kind: SxButtonKind.outline,
                        icon: Icons.grid_view_rounded,
                        onTap: () => Shell.tab.value = 1,
                      ),
                    ],
                  ),
                ),
              )
            else
              SliverPadding(padding: const EdgeInsets.symmetric(horizontal: 20), sliver: posterGrid(context, list)),
            if (recent.isNotEmpty) ...[
              const SliverToBoxAdapter(child: SizedBox(height: 36)),
              SliverToBoxAdapter(
                child: Row(
                  children: [
                    const Expanded(
                      child: SectionHeader(eyebrow: 'Histórico', title: 'Recentes'),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(right: 12, bottom: 14),
                      child: TextButton(
                        onPressed: Library.instance.clearRecent,
                        style: TextButton.styleFrom(foregroundColor: Sx.textSecondary),
                        child: Text('LIMPAR', style: Sx.eyebrow(size: 9.5)),
                      ),
                    ),
                  ],
                ),
              ),
              SliverToBoxAdapter(child: PosterRow(items: recent, posterWidth: 110)),
            ],
            SliverToBoxAdapter(child: SizedBox(height: bottom + 110)),
          ],
        );
      },
    );
  }
}

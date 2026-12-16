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
        return CustomScrollView(
          slivers: [
            const SliverToBoxAdapter(child: PageTitle('Minha lista')),
            if (list.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(40, 0, 40, bottom + 140),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        'Nada guardado ainda.',
                        textAlign: TextAlign.center,
                        style: Sx.prose(color: Sx.textSecondary),
                      ),
                      const SizedBox(height: 20),
                      SxButton(label: 'Explorar', kind: SxButtonKind.outline, onTap: () => Shell.tab.value = 1),
                    ],
                  ),
                ),
              )
            else ...[
              SliverPadding(padding: const EdgeInsets.symmetric(horizontal: 20), sliver: posterGrid(context, list)),
              SliverToBoxAdapter(child: SizedBox(height: bottom + 110)),
            ],
          ],
        );
      },
    );
  }
}

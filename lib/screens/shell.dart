import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import '../data/library.dart';
import '../widgets/cast_ui.dart';
import '../widgets/common.dart';
import '../widgets/update_ui.dart';
import 'downloads.dart';
import 'explore.dart';
import 'home.dart';
import 'my_list.dart';
import 'search.dart';

class ExploreQuery {
  const ExploreQuery({this.type = 'movie', this.catalogId = 'top', this.genre});
  final String type;
  final String catalogId;
  final String? genre;
}

/// Índices das abas.
abstract final class AppShellTabs {
  static const downloads = 4;
}

/// Estado global de navegação entre abas.
abstract final class Shell {
  static final tab = ValueNotifier<int>(0);
  static final explore = ValueNotifier<ExploreQuery>(const ExploreQuery());

  static void openExplore(ExploreQuery q) {
    explore.value = q;
    tab.value = 1;
  }
}

class AppShell extends StatelessWidget {
  const AppShell({super.key});

  static const _tabs = [
    (Icons.home_outlined, Icons.home_rounded, 'Início'),
    (Icons.grid_view_outlined, Icons.grid_view_rounded, 'Coleção'),
    (Icons.search_rounded, Icons.search_rounded, 'Buscar'),
    (Icons.bookmark_border_rounded, Icons.bookmark_rounded, 'Minha Lista'),
    (Icons.download_outlined, Icons.download_rounded, 'Downloads'),
  ];

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: Sx.overlay,
      child: ValueListenableBuilder<int>(
        valueListenable: Shell.tab,
        builder: (context, tab, _) => PopScope(
          canPop: tab == 0,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) Shell.tab.value = 0;
          },
          child: UpdateChecker(
            child: Scaffold(
              extendBody: true,
              body: IndexedStack(
                index: tab,
                children: const [HomeScreen(), ExploreScreen(), SearchScreen(), MyListScreen(), DownloadsScreen()],
              ),
              bottomNavigationBar: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CastMiniBar(),
                  _NavBar(tab: tab),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavBar extends StatelessWidget {
  const _NavBar({required this.tab});
  final int tab;

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(14, 0, 14, bottom + 12),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Glass(
            strong: true,
            padding: const EdgeInsets.all(5),
            child: Row(
              children: [
                for (var i = 0; i < AppShell._tabs.length; i++)
                  Expanded(
                    child: _NavItem(index: i, selected: i == tab),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({required this.index, required this.selected});
  final int index;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final (icon, activeIcon, label) = AppShell._tabs[index];
    final showBadge = index == 3;
    return Semantics(
      selected: selected,
      button: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (Shell.tab.value != index) HapticFeedback.selectionClick();
          Shell.tab.value = index;
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            color: selected ? const Color(0x24FFFFFF) : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(selected ? activeIcon : icon, size: 21, color: selected ? Sx.textPrimary : Sx.textSecondary),
                  if (showBadge)
                    ListenableBuilder(
                      listenable: Library.instance,
                      builder: (_, _) {
                        final n = Library.instance.myList.length;
                        if (n == 0) return const SizedBox.shrink();
                        return Container(
                          margin: const EdgeInsets.only(left: 4),
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                          decoration: BoxDecoration(color: Sx.strong, borderRadius: BorderRadius.circular(99)),
                          child: Text('$n', style: Sx.ui(size: 9.5, weight: FontWeight.w600)),
                        );
                      },
                    ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.fade,
                softWrap: false,
                style: Sx.ui(
                  size: 10.5,
                  weight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? Sx.textPrimary : Sx.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Barra superior das abas: marca à esquerda, ação opcional à direita.
class TopBar extends StatelessWidget {
  const TopBar({super.key, this.trailing});
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, top + 14, 16, 10),
      child: Row(children: [const Wordmark(), const Spacer(), ?trailing]),
    );
  }
}

/// Título grande das abas Coleção, Buscar e Minha Lista.
class PageTitle extends StatelessWidget {
  const PageTitle(this.title, {super.key});
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(20, MediaQuery.paddingOf(context).top + 28, 20, 22),
    child: Text(title.toUpperCase(), style: Sx.title(26)),
  );
}

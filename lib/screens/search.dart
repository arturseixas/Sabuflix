import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import '../data/cinemeta.dart';
import '../data/models.dart';
import '../widgets/common.dart';
import '../widgets/posters.dart';
import 'shell.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  Timer? _debounce;
  String _query = '';
  Future<(List<MetaPreview>, List<MetaPreview>)>? _results;

  static const _suggestions = [
    'Stalker',
    'Persona',
    'In the Mood for Love',
    'Paris, Texas',
    'La Haine',
    'Cidade de Deus',
  ];

  @override
  void initState() {
    super.initState();
    Shell.tab.addListener(_onTab);
  }

  void _onTab() {
    if (Shell.tab.value == 2 && _query.isEmpty) {
      Future.delayed(const Duration(milliseconds: 250), () {
        if (mounted && Shell.tab.value == 2) _focus.requestFocus();
      });
    } else if (Shell.tab.value != 2) {
      _focus.unfocus();
    }
  }

  @override
  void dispose() {
    Shell.tab.removeListener(_onTab);
    _debounce?.cancel();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onChanged(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 450), () => _search(text));
  }

  void _search(String text) {
    final q = text.trim();
    if (q == _query) return;
    setState(() {
      _query = q;
      _results = q.length < 2 ? null : _run(q);
    });
  }

  Future<(List<MetaPreview>, List<MetaPreview>)> _run(String q) async {
    final res = await Future.wait([Cinemeta.instance.search('movie', q), Cinemeta.instance.search('series', q)]);
    return (res[0], res[1]);
  }

  void _useSuggestion(String s) {
    _controller.text = s;
    _controller.selection = TextSelection.collapsed(offset: s.length);
    _focus.unfocus();
    _search(s);
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return GestureDetector(
      onTap: () => _focus.unfocus(),
      behavior: HitTestBehavior.translucent,
      child: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          const SliverToBoxAdapter(child: TopBar()),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Filmes e séries'.toUpperCase(), style: Sx.eyebrow(color: Sx.textMuted, size: 9.5)),
                  const SizedBox(height: 8),
                  Text('BUSCAR', style: Sx.title(30)),
                  const SizedBox(height: 18),
                  _SearchField(controller: _controller, focus: _focus, onChanged: _onChanged, onSubmitted: _search),
                ],
              ),
            ),
          ),
          ..._body(context),
          SliverToBoxAdapter(child: SizedBox(height: bottom + 110)),
        ],
      ),
    );
  }

  List<Widget> _body(BuildContext context) {
    if (_results == null) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Sugestões da curadoria'.toUpperCase(), style: Sx.eyebrow(size: 9.5)),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final s in _suggestions) SxChip(label: s, selected: false, onTap: () => _useSuggestion(s)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ];
    }
    return [
      FutureBuilder<(List<MetaPreview>, List<MetaPreview>)>(
        future: _results,
        builder: (context, snap) {
          if (snap.hasError) {
            return SliverToBoxAdapter(
              child: ErrorNote(message: snap.error.toString(), onRetry: () => setState(() => _results = _run(_query))),
            );
          }
          if (!snap.hasData) {
            return const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(40),
                child: Center(
                  child: SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 1.6)),
                ),
              ),
            );
          }
          final (movies, series) = snap.data!;
          if (movies.isEmpty && series.isEmpty) {
            return SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 30, 20, 0),
                child: Text(
                  'Nada encontrado para “$_query”.\nTente o título original.',
                  textAlign: TextAlign.center,
                  style: Sx.prose(color: Sx.textSecondary),
                ),
              ),
            );
          }
          return SliverMainAxisGroup(
            slivers: [
              if (movies.isNotEmpty) ..._group(context, 'Filmes', movies),
              if (series.isNotEmpty) ..._group(context, 'Séries', series),
            ],
          );
        },
      ),
    ];
  }

  List<Widget> _group(BuildContext context, String title, List<MetaPreview> items) => [
    SliverToBoxAdapter(
      child: SectionHeader(eyebrow: '${items.length} resultados', title: title),
    ),
    SliverPadding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 30), sliver: posterGrid(context, items)),
  ];
}

class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.focus,
    required this.onChanged,
    required this.onSubmitted,
  });
  final TextEditingController controller;
  final FocusNode focus;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Sx.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Sx.strong),
      ),
      child: Row(
        children: [
          const Padding(
            padding: EdgeInsets.only(left: 16, right: 10),
            child: Icon(Icons.search_rounded, color: Sx.textSecondary, size: 22),
          ),
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focus,
              onChanged: onChanged,
              onSubmitted: onSubmitted,
              textInputAction: TextInputAction.search,
              style: Sx.ui(size: 15.5, weight: FontWeight.w500),
              decoration: InputDecoration(
                hintText: 'Stalker, Persona, Amélie…',
                hintStyle: Sx.ui(size: 15.5, color: Sx.textMuted, weight: FontWeight.w400),
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 16),
              ),
            ),
          ),
          ListenableBuilder(
            listenable: controller,
            builder: (_, _) => controller.text.isEmpty
                ? const SizedBox(width: 12)
                : IconButton(
                    icon: const Icon(Icons.close_rounded, color: Sx.textSecondary, size: 20),
                    onPressed: () {
                      controller.clear();
                      onSubmitted('');
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

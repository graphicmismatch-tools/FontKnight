// In-app help: guides, a glossary with drawings, shortcuts, and search over all of them.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'help_content.dart';
import 'help_figures.dart';

enum HelpTab { guide, terms, shortcuts }

/// Open the help: at a [term], at the guide for app page [page], or on [tab].
Future<void> openHelp(BuildContext context, {String? term, int? page, HelpTab? tab}) => Navigator.of(context, rootNavigator: true).push(
  MaterialPageRoute<void>(
    builder: (_) => HelpPage(term: term, page: page, tab: tab ?? (term != null ? HelpTab.terms : HelpTab.guide)),
  ),
);

/// A small "?" that explains [term].
class HelpButton extends StatelessWidget {
  final String term;
  const HelpButton(this.term, {super.key});

  @override
  Widget build(BuildContext context) => IconButton(
    visualDensity: VisualDensity.compact,
    iconSize: 18,
    tooltip: 'What is this? (${termById(term)?.name ?? term})',
    icon: const Icon(Icons.help_outline),
    onPressed: () => openHelp(context, term: term),
  );
}

HelpTerm? termById(String id) {
  for (final g in helpGroups) {
    for (final t in g.terms) {
      if (t.id == id) return t;
    }
  }
  return null;
}

/// Terms matching [query], best first: name, then other names, then the text.
List<HelpTerm> searchTerms(String query) {
  final q = query.trim().toLowerCase();
  int rank(HelpTerm t) {
    final names = [t.name, ...t.aliases].map((n) => n.toLowerCase());
    if (names.any((n) => n == q)) return 0;
    if (t.name.toLowerCase().contains(q)) return 1;
    if (names.any((n) => n.contains(q))) return 2;
    return '${t.text} ${t.where ?? ''}'.toLowerCase().contains(q) ? 3 : 4;
  }

  return [
    for (var r = 0; r < 4; r++)
      for (final g in helpGroups)
        for (final t in g.terms)
          if (rank(t) == r) t,
  ];
}

class HelpPage extends StatefulWidget {
  final String? term;
  final int? page;
  final HelpTab tab;
  const HelpPage({super.key, this.term, this.page, this.tab = HelpTab.guide});
  @override
  State<HelpPage> createState() => _HelpPageState();
}

class _HelpPageState extends State<HelpPage> with SingleTickerProviderStateMixin {
  late final _tabs = TabController(length: HelpTab.values.length, vsync: this, initialIndex: widget.tab.index);
  final _search = TextEditingController();
  final _keys = {
    for (final g in helpGroups)
      for (final t in g.terms) t.id: GlobalKey(),
  };
  final _topicKey = GlobalKey();
  String? _target;

  @override
  void initState() {
    super.initState();
    if (widget.term != null) {
      _target = widget.term;
      _scrollTo(_keys[widget.term]);
    } else if (widget.page != null) {
      _scrollTo(_topicKey);
    }
  }

  @override
  void dispose() {
    _tabs.dispose();
    _search.dispose();
    super.dispose();
  }

  void _scrollTo(GlobalKey? key) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = key?.currentContext;
      if (c != null && c.mounted) Scrollable.ensureVisible(c, alignment: 0.05);
    });
  }

  Future<void> _showTerm(String id) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _search.clear();
      _target = id;
      _tabs.index = HelpTab.terms.index;
    });
    // the tab switch builds the list first
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) _scrollTo(_keys[id]);
    setState(() {});
  }

  void _openPage(int page) {
    final s = AppScope.read(context);
    Navigator.of(context).popUntil((r) => r.isFirst);
    s.showPage?.call(page);
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim();
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.of(context).maybePop()},
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Help'),
            bottom: TabBar(
              controller: _tabs,
              onTap: (_) => setState(_search.clear),
              tabs: const [
                Tab(text: 'Guide'),
                Tab(text: 'Terms'),
                Tab(text: 'Shortcuts'),
              ],
            ),
          ),
          body: Column(
            children: [
              _centered(
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: TextField(
                    controller: _search,
                    decoration: InputDecoration(
                      isDense: true,
                      border: const OutlineInputBorder(),
                      prefixIcon: const Icon(Icons.search),
                      hintText: 'Search help, e.g. capline or blurry',
                      suffixIcon: query.isEmpty
                          ? null
                          : IconButton(tooltip: 'Clear search', icon: const Icon(Icons.close), onPressed: () => setState(_search.clear)),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ),
              Expanded(
                child: query.isNotEmpty
                    ? _results(query)
                    : TabBarView(controller: _tabs, children: [_page(_guide()), _page(_terms()), _page(_shortcuts())]),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _centered(Widget child) => Center(
    heightFactor: 1,
    child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 760), child: child),
  );

  // Not a lazy list: jumping to a term needs every term laid out.
  Widget _page(List<Widget> children) => SingleChildScrollView(
    child: _centered(
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      ),
    ),
  );

  List<Widget> _guide() => [for (final (i, t) in helpTopics.indexed) _topic(t, open: widget.page == null ? i == 0 : t.page == widget.page)];

  Widget _topic(HelpTopic topic, {required bool open}) {
    final text = Theme.of(context).textTheme;
    return Card(
      key: widget.page != null && topic.page == widget.page ? _topicKey : null,
      clipBehavior: Clip.antiAlias,
      margin: const EdgeInsets.only(bottom: 12),
      child: ExpansionTile(
        initiallyExpanded: open,
        shape: const Border(),
        leading: Icon(topic.icon),
        title: Text(topic.title),
        subtitle: Text(topic.intro),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (head, body) in topic.points)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(head, style: text.titleSmall),
                  const SizedBox(height: 2),
                  Text(body, style: text.bodyMedium),
                ],
              ),
            ),
          if (topic.see.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('Words used here', style: text.labelMedium),
            const SizedBox(height: 6),
            _links(topic.see),
          ],
          if (topic.page != null)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton.icon(
                icon: const Icon(Icons.arrow_forward),
                label: const Text('Go to this page'),
                onPressed: () => _openPage(topic.page!),
              ),
            ),
        ],
      ),
    );
  }

  Widget _links(List<String> ids) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [for (final id in ids) ActionChip(label: Text(termById(id)!.name), onPressed: () => _showTerm(id))],
  );

  List<Widget> _terms() {
    final text = Theme.of(context).textTheme;
    return [
      Text('Tap a name in the picture to read about it.', style: text.bodySmall),
      const SizedBox(height: 4),
      LinesDiagram(onTap: _showTerm),
      for (final g in helpGroups) ...[
        Padding(
          padding: const EdgeInsets.only(top: 20, bottom: 8),
          child: Row(
            children: [
              Icon(g.icon, size: 20),
              const SizedBox(width: 10),
              Expanded(child: Text(g.title, style: text.titleLarge)),
            ],
          ),
        ),
        for (final t in g.terms) _term(t, key: _keys[t.id]),
      ],
    ];
  }

  Widget _term(HelpTerm t, {Key? key}) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final hit = key != null && t.id == _target;
    return Card(
      key: key,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: hit ? BorderSide(color: scheme.primary, width: 2) : BorderSide.none,
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(t.name, style: text.titleMedium),
            const SizedBox(height: 4),
            Text(t.text, style: text.bodyMedium),
            TermFigure(t),
            if (t.where != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.place_outlined, size: 16, color: scheme.onSurfaceVariant),
                    const SizedBox(width: 6),
                    Expanded(child: Text(t.where!, style: text.bodySmall)),
                  ],
                ),
              ),
            if (t.see.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: _links(t.see)),
          ],
        ),
      ),
    );
  }

  List<Widget> _shortcuts() {
    final text = Theme.of(context).textTheme;
    return [
      Text('Keyboard shortcuts', style: text.titleMedium),
      Text(
        'Letter keys work on the Glyphs page and pause while you type in a text box. On a Mac, use Cmd instead of Ctrl.',
        style: text.bodySmall,
      ),
      const SizedBox(height: 8),
      for (final (k, what) in shortcutKeys) _shortcut(k, what),
      const SizedBox(height: 16),
      Text('Mouse, touch and pen', style: text.titleMedium),
      for (final (icon, how, what) in pointerGestures) _gesture(icon, how, what),
    ];
  }

  Widget _shortcut(String k, String what) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(
            width: 180,
            child: Text(
              k,
              style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700, color: theme.colorScheme.primary),
            ),
          ),
          Expanded(child: Text(what)),
        ],
      ),
    );
  }

  Widget _gesture(IconData icon, String how, String what) =>
      ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(icon), title: Text(how), subtitle: Text(what));

  Widget _results(String query) {
    final q = query.toLowerCase();
    bool has(Iterable<String> texts) => texts.any((t) => t.toLowerCase().contains(q));
    final terms = searchTerms(query);
    final topics = helpTopics.where((t) => has([t.title, t.intro, for (final (a, b) in t.points) '$a $b'])).toList();
    final keys = shortcutKeys.where((k) => has([k.$1, k.$2])).toList();
    final gestures = pointerGestures.where((g) => has([g.$2, g.$3])).toList();
    final text = Theme.of(context).textTheme;
    Widget head(String s) => Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 8),
      child: Text(s, style: text.titleMedium),
    );
    return _page([
      if (terms.isEmpty && topics.isEmpty && keys.isEmpty && gestures.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 24),
          child: Text('Nothing found for "$query". Try one word, such as spacing or export.', textAlign: TextAlign.center),
        ),
      if (terms.isNotEmpty) ...[head('Terms'), for (final t in terms) _term(t)],
      if (topics.isNotEmpty) ...[
        head('Guide'),
        for (final t in topics) KeyedSubtree(key: ValueKey('found ${t.title}'), child: _topic(t, open: false)),
      ],
      if (keys.isNotEmpty || gestures.isNotEmpty) ...[
        head('Shortcuts'),
        for (final (k, what) in keys) _shortcut(k, what),
        for (final (icon, how, what) in gestures) _gesture(icon, how, what),
      ],
    ]);
  }
}

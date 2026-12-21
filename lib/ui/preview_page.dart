import 'package:material_ui/material_ui.dart';

import '../core/presets.dart';
import '../core/shaper.dart';
import 'app_state.dart';
import 'pixel_paint.dart';

class PreviewPage extends StatefulWidget {
  const PreviewPage({super.key});
  @override
  State<PreviewPage> createState() => _PreviewPageState();
}

class _PreviewPageState extends State<PreviewPage> {
  late final TextEditingController _text;
  double _scale = 3;
  bool _kerning = true;
  bool _dark = true;
  final Set<String> _features = {'liga', 'rlig', 'calt', 'clig', 'rclt', 'curs', 'init', 'medi', 'fina', 'isol'};
  AppState? _state;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = AppScope.read(context);
    if (_state == null) {
      _state = s;
      _text = TextEditingController(text: s.previewText);
      s.previewWanted = true;
      s.rebuildPreviewFont();
    }
  }

  @override
  void dispose() {
    _state?.previewWanted = false;
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = s.project;
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final optional = <String>{
      ...p.ligatures.map((l) => l.feature),
      ...p.substitutions.map((x) => x.feature).where((f) => !const {'init', 'medi', 'fina', 'isol'}.contains(f)),
      ...p.contextRules.map((r) => r.feature),
      if (p.glyphs.any((g) => g.entry != null || g.exit != null)) 'curs',
    }.toList()..sort();
    final bg = _dark ? const Color(0xff1a1c2c) : const Color(0xfff4f4f4);
    final ink = _dark ? const Color(0xfff4f4f4) : const Color(0xff1a1c2c);
    final samples = <String>{
      for (final id in p.presets)
        if (blockById(id) != null) blockById(id)!.sample,
    }.toList();
    final pxSize = p.metrics.height * _scale;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextField(
          controller: _text,
          maxLines: 4,
          minLines: 2,
          decoration: const InputDecoration(labelText: 'Preview text', border: OutlineInputBorder()),
          onChanged: (v) {
            s.previewText = v;
            setState(() {});
          },
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final smp in samples)
              ActionChip(
                label: Text(smp.length > 28 ? '${smp.substring(0, 28)}…' : smp),
                onPressed: () => setState(() {
                  _text.text = smp;
                  s.previewText = smp;
                }),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 280,
              child: Row(
                children: [
                  const Text('Scale'),
                  Expanded(
                    child: Slider(
                      value: _scale,
                      min: 1,
                      max: 10,
                      divisions: 9,
                      label: '${_scale.round()}×',
                      onChanged: (v) => setState(() => _scale = v),
                    ),
                  ),
                  Text('${_scale.round()}×'),
                ],
              ),
            ),
            FilterChip(
              avatar: const Icon(Icons.compare_arrows, size: 18),
              showCheckmark: false,
              label: const Text('Kerning'),
              selected: _kerning,
              onSelected: (v) => setState(() => _kerning = v),
            ),
            for (final f in optional)
              FilterChip(
                avatar: const Icon(Icons.auto_awesome, size: 18),
                showCheckmark: false,
                label: Text(f),
                selected: _features.contains(f),
                onSelected: (v) => setState(() => v ? _features.add(f) : _features.remove(f)),
              ),
            FilterChip(
              avatar: const Icon(Icons.dark_mode_outlined, size: 18),
              showCheckmark: false,
              label: const Text('Dark background'),
              selected: _dark,
              onSelected: (v) => setState(() => _dark = v),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text('Engine preview (pixel-exact, FontKnight shaping)', style: t.titleSmall),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: PixelText(
              project: p,
              text: _text.text,
              scale: _scale.roundToDouble(),
              ink: ink,
              revision: s.revision,
              options: ShapeOptions(features: _features, kerning: _kerning),
            ),
          ),
        ),
        const SizedBox(height: 20),
        Text('System text engine (the generated TTF, shaped by HarfBuzz/the OS — what apps and engines will show)', style: t.titleSmall),
        const SizedBox(height: 6),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
          child: s.previewFamily == null
              ? Text(s.previewError ?? 'Building font…', style: TextStyle(color: ink))
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _text.text,
                      style: TextStyle(
                        fontFamily: s.previewFamily,
                        fontSize: pxSize,
                        height: (p.metrics.height + p.metrics.lineGap) / p.metrics.height,
                        color: ink,
                        fontFeatures: [
                          FontFeature('kern', _kerning ? 1 : 0),
                          for (final f in optional) FontFeature(f, _features.contains(f) ? 1 : 0),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text('Waterfall (pixel-perfect sizes)', style: t.labelSmall?.copyWith(color: ink.withValues(alpha: 0.6))),
                    for (var k = 1; k <= 4; k++)
                      Text(
                        '${p.metrics.height * k}px  ${_text.text.split('\n').first}',
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                        softWrap: false,
                        style: TextStyle(fontFamily: s.previewFamily, fontSize: p.metrics.height * k.toDouble(), color: ink, height: 1.2),
                      ),
                  ],
                ),
        ),
        const SizedBox(height: 8),
        Text(
          'Note: Flutter\'s own text engine shapes punctuation-separated chunks on their own, so ligatures such as ":heart:" may not '
          'show in this box even though they work in the exported font (browsers, HarfBuzz, Godot, DirectWrite, CoreText).',
          style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 8),
        Text(
          'Tip: for crisp pixels in engines, render the TTF at multiples of ${p.metrics.height}px with anti-aliasing/filtering off '
          '(Unity: Point filter / "Hinted Raster"; Godot: antialiasing off, "Fixed size"; CSS: font-size ${p.metrics.height}px).',
          style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

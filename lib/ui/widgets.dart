import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'help_page.dart';

/// Integer field with - / + buttons.
class IntStepper extends StatelessWidget {
  final String label;
  final int value;
  final int min, max;
  final ValueChanged<int> onChanged;
  final String? tooltip;
  final IconData? icon;
  const IntStepper({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.min = -999,
    this.max = 999,
    this.tooltip,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[Icon(icon, size: 20, color: Theme.of(context).colorScheme.onSurfaceVariant), const SizedBox(width: 12)],
        Expanded(child: Text(label, overflow: TextOverflow.ellipsis)),
        IconButton(
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.remove),
          onPressed: value > min ? () => onChanged(value - 1) : null,
        ),
        SizedBox(
          width: 44,
          child: Text(
            '$value',
            textAlign: TextAlign.center,
            style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
          ),
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.add),
          onPressed: value < max ? () => onChanged(value + 1) : null,
        ),
      ],
    );
    return tooltip == null ? row : Tooltip(message: tooltip!, child: row);
  }
}

/// Text field that commits on submit / focus loss.
class CommitField extends StatefulWidget {
  final String label;
  final String value;
  final ValueChanged<String> onCommit;
  final String? hint;
  final int maxLines;
  final bool dense;
  const CommitField({
    super.key,
    required this.label,
    required this.value,
    required this.onCommit,
    this.hint,
    this.maxLines = 1,
    this.dense = false,
  });
  @override
  State<CommitField> createState() => _CommitFieldState();
}

class _CommitFieldState extends State<CommitField> {
  late final TextEditingController _c = TextEditingController(text: widget.value);
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus && _c.text != widget.value) widget.onCommit(_c.text);
    });
  }

  @override
  void didUpdateWidget(CommitField old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus && _c.text != widget.value) _c.text = widget.value;
  }

  @override
  void dispose() {
    _c.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _c,
    focusNode: _focus,
    maxLines: widget.maxLines,
    decoration: InputDecoration(labelText: widget.label, hintText: widget.hint, isDense: widget.dense, border: const OutlineInputBorder()),
    onSubmitted: widget.onCommit,
  );
}

class SectionCard extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<Widget> children;
  final Widget? trailing;

  /// Help term explained by a "?" next to the title.
  final String? help;
  const SectionCard({super.key, required this.title, required this.children, this.subtitle, this.trailing, this.help});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Flexible(child: Text(title, style: t.titleMedium)),
                      if (help != null) HelpButton(help!),
                    ],
                  ),
                ),
                ?trailing,
              ],
            ),
            if (subtitle != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(subtitle!, style: t.bodySmall),
              ),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    );
  }
}

void toast(BuildContext context, String msg, {bool error = false}) {
  final scheme = Theme.of(context).colorScheme;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: error ? scheme.error : null,
        behavior: SnackBarBehavior.floating,
        duration: Duration(seconds: error ? 6 : 3),
      ),
    );
}

Future<String?> promptText(BuildContext context, String title, {String initial = '', String? hint, String ok = 'OK'}) {
  final c = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: c,
        autofocus: true,
        decoration: InputDecoration(hintText: hint),
        onSubmitted: (v) => Navigator.pop(ctx, v),
      ),
      actions: [
        TextButton.icon(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close), label: const Text('Cancel')),
        FilledButton.icon(onPressed: () => Navigator.pop(ctx, c.text), icon: const Icon(Icons.check), label: Text(ok)),
      ],
    ),
  );
}

Future<bool> confirm(BuildContext context, String title, String message, {String ok = 'OK'}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton.icon(onPressed: () => Navigator.pop(ctx, false), icon: const Icon(Icons.close), label: const Text('Cancel')),
        FilledButton.icon(onPressed: () => Navigator.pop(ctx, true), icon: const Icon(Icons.check), label: Text(ok)),
      ],
    ),
  );
  return r ?? false;
}

/// The message of an exception, without its class name.
String errorText(Object e) => switch (e) {
  FormatException(:final message) => message,
  StateError(:final message) => message,
  _ => '$e',
};

/// Parse "-3", "+2" etc.
int? parseIntLoose(String s) => int.tryParse(s.trim().replaceFirst('+', ''));

/// Digits-only formatter allowing a leading minus.
final signedIntFormatter = FilteringTextInputFormatter.allow(RegExp(r'^-?\d*'));

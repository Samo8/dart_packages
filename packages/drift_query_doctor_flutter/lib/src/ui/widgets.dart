// material_ui replaces this from Flutter 3.47, but needs Dart 3.13; this
// package supports Flutter 3.35 and later.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../inspector.dart';

/// Copies [text] to the clipboard and says so in a snack bar.
Future<void> copyText(BuildContext context, String text, String what) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  await Clipboard.setData(ClipboardData(text: text));
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text('Copied $what')));
}

/// The global rectangle of the widget at [context], e.g. the share button
/// a share sheet anchors to on an iPad. Null when it is not laid out.
Rect? rectOf(BuildContext? context) {
  final box = context?.findRenderObject();
  if (box is! RenderBox || !box.hasSize || !box.attached) return null;
  return box.localToGlobal(Offset.zero) & box.size;
}

/// Hands [text] to [QueryDoctorInspector.onShare] as [fileName] when set,
/// with [origin] when it takes one, else copies it.
Future<void> shareOrCopy(
  BuildContext context,
  QueryDoctorInspector inspector,
  String fileName,
  String text,
  String what, {
  Rect? origin,
}) async {
  final share = inspector.onShare;
  if (share is ShareWithOrigin) {
    share(fileName, text, origin: origin);
  } else if (share != null) {
    share(fileName, text);
  } else {
    await copyText(context, text, what);
  }
}

/// The monospace style for SQL and plans.
const monospace = TextStyle(fontFamily: 'monospace', fontSize: 13);

/// A small coloured label, e.g. an issue kind.
class Tag extends StatelessWidget {
  /// A label with [text]; red when [error].
  const Tag(this.text, {super.key, this.error = false});

  /// The label.
  final String text;

  /// Whether it marks a problem.
  final bool error;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: error ? scheme.errorContainer : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 11,
            color: error ? scheme.onErrorContainer : scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// A titled part of a detail screen, with an optional copy button.
class Section extends StatelessWidget {
  /// A section called [title] holding [child]. With [copy], a button copies
  /// that text.
  const Section({
    super.key,
    required this.title,
    required this.child,
    this.copy,
  });

  /// The heading.
  final String title;

  /// The content.
  final Widget child;

  /// Text the copy button copies, or null for no button.
  final String? copy;

  @override
  Widget build(BuildContext context) {
    final copy = this.copy;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              if (copy != null)
                IconButton(
                  tooltip: 'Copy ${title.toLowerCase()}',
                  icon: const Icon(Icons.copy, size: 18),
                  onPressed: () => copyText(context, copy, title.toLowerCase()),
                ),
            ],
          ),
          Padding(padding: const EdgeInsets.only(right: 8), child: child),
        ],
      ),
    );
  }
}

/// Selectable monospace text on a tinted background.
class CodeBlock extends StatelessWidget {
  /// A block showing [text].
  const CodeBlock(this.text, {super.key});

  /// The code.
  final String text;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(6),
    ),
    child: SizedBox(
      width: double.infinity,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: SelectableText(text, style: monospace),
      ),
    ),
  );
}

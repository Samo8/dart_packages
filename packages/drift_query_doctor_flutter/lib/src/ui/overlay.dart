import 'dart:async';

// material_ui replaces this from Flutter 3.47, but needs Dart 3.13; this
// package supports Flutter 3.35 and later.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../inspector.dart';
import 'statements_screen.dart';

/// A small draggable button over the app that shows how many statements
/// have issues, and opens the inspector's screens on tap. A long press
/// hides it until the app restarts.
///
/// Usually added with `MaterialApp(builder: QueryDoctorInspector.builder)`.
class QueryDoctorOverlay extends StatefulWidget {
  /// An overlay over [child] for [inspector], or for
  /// [QueryDoctorInspector.instance].
  const QueryDoctorOverlay({
    super.key,
    required this.child,
    this.inspector,
    this.enabled = true,
  });

  /// The app.
  final Widget child;

  /// Whose statements to show; [QueryDoctorInspector.instance] when null.
  final QueryDoctorInspector? inspector;

  /// When false, only [child] is built.
  final bool enabled;

  @override
  State<QueryDoctorOverlay> createState() => _QueryDoctorOverlayState();
}

class _QueryDoctorOverlayState extends State<QueryDoctorOverlay> {
  final _childKey = GlobalKey();
  StreamSubscription<void>? _changes;
  Offset? _position;
  bool _hidden = false;
  bool _open = false;

  QueryDoctorInspector get _inspector =>
      widget.inspector ?? QueryDoctorInspector.instance;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(QueryDoctorOverlay old) {
    super.didUpdateWidget(old);
    if (old.inspector != widget.inspector) {
      _changes?.cancel();
      _listen();
    }
  }

  void _listen() {
    _changes = _inspector.store.changes.listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _changes?.cancel();
    super.dispose();
  }

  /// The app's root navigator: the first one below the overlay.
  NavigatorState? _navigator() {
    NavigatorState? found;
    void visit(Element e) {
      if (found != null) return;
      if (e is StatefulElement && e.state is NavigatorState) {
        found = e.state as NavigatorState;
        return;
      }
      e.visitChildren(visit);
    }

    _childKey.currentContext?.visitChildElements(visit);
    return found;
  }

  Future<void> _openInspector() async {
    final navigator = _navigator();
    if (navigator == null) return;
    setState(() => _open = true);
    await navigator.push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'query_doctor'),
        builder: (_) => StatementsScreen(inspector: _inspector),
      ),
    );
    if (mounted) setState(() => _open = false);
  }

  @override
  Widget build(BuildContext context) {
    final child = KeyedSubtree(key: _childKey, child: widget.child);
    if (!widget.enabled) return widget.child;
    return Directionality(
      textDirection: Directionality.maybeOf(context) ?? TextDirection.ltr,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          final padding = MediaQuery.maybePaddingOf(context) ?? EdgeInsets.zero;
          final position =
              _position ??
              Offset(
                size.width - _InspectorButton.size - 16 - padding.right,
                size.height - _InspectorButton.size - 96 - padding.bottom,
              );
          return Stack(
            children: [
              Positioned.fill(child: child),
              if (!_hidden && !_open)
                Positioned(
                  left: position.dx.clamp(
                    0,
                    size.width - _InspectorButton.size,
                  ),
                  top: position.dy.clamp(
                    0,
                    size.height - _InspectorButton.size,
                  ),
                  child: GestureDetector(
                    onPanUpdate: (d) =>
                        setState(() => _position = position + d.delta),
                    onLongPress: () => setState(() => _hidden = true),
                    child: _InspectorButton(
                      issues: _inspector.store.issueCount,
                      onTap: _openInspector,
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _InspectorButton extends StatelessWidget {
  const _InspectorButton({required this.issues, required this.onTap});

  static const size = 48.0;

  final int issues;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: 'Query doctor, $issues statements with issues',
      child: Material(
        type: MaterialType.circle,
        elevation: 4,
        color: issues == 0 ? scheme.secondaryContainer : scheme.errorContainer,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox.square(
            dimension: size,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Icon(
                  Icons.storage,
                  color: issues == 0
                      ? scheme.onSecondaryContainer
                      : scheme.onErrorContainer,
                ),
                if (issues > 0)
                  Positioned(
                    right: 4,
                    top: 4,
                    child: Badge(
                      key: const Key('query_doctor_badge'),
                      label: Text('$issues'),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

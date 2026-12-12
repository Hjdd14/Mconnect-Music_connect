import 'package:flutter/material.dart';

typedef ScrollableControllerBuilder = Widget Function(
  ScrollController controller,
);

class AppScrollbar extends StatefulWidget {
  final ScrollableControllerBuilder builder;
  final bool thumbVisibility;

  /// An externally owned controller, or null to keep one internally.
  ///
  /// Added for the R5 tab behaviour: a page that has to *drive* its own scroll
  /// position ("tap the current tab again = back to the top") needs the same
  /// controller the [Scrollbar] and the list use. Before this, the controller was
  /// private to the state, so such a page could only reach the scroll position by
  /// giving up the shared scrollbar. A provided controller is **not** disposed
  /// here — its owner is responsible for that.
  final ScrollController? controller;

  const AppScrollbar({
    super.key,
    required this.builder,
    this.thumbVisibility = true,
    this.controller,
  });

  @override
  State<AppScrollbar> createState() => _AppScrollbarState();
}

class _AppScrollbarState extends State<AppScrollbar> {
  /// Only created when the caller did not provide one.
  ScrollController? _ownController;

  ScrollController get _controller =>
      widget.controller ?? (_ownController ??= ScrollController());

  @override
  void didUpdateWidget(AppScrollbar oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Swapping to an external controller must not leak the internal one.
    if (oldWidget.controller == null && widget.controller != null) {
      _ownController?.dispose();
      _ownController = null;
    }
  }

  @override
  void dispose() {
    _ownController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Scrollbar(
      controller: controller,
      thumbVisibility: widget.thumbVisibility,
      interactive: true,
      child: widget.builder(controller),
    );
  }
}

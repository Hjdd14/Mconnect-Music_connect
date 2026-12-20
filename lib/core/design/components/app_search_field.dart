import 'package:flutter/material.dart';

import '../../../l10n/l10n.dart';
import '../../theme/app_text.dart';
import '../design_tokens.dart';

/// The redesign's search / filter input.
///
/// ## Why this widget exists
///
/// Search fields were a bare `TextField` on two screens, a `TextField` inside a
/// hand-built rounded `Container` on two more, and a `TextFormField` in a dialog.
/// The clear button existed on only one of them, and that one was 30 dp wide.
/// This field owns the plate, the 48 dp height, the clear affordance and the
/// search-key behaviour, so a page only supplies the text state.
///
/// ## What differs between the two styles
///
/// * flat — a raised [DesignTokens.raised] plate with a [DesignTokens.hairline]
///   border, pill radius.
/// * glass — a translucent [DesignTokens.glassTint] plate with a
///   [DesignTokens.glassRim] border; the field is a control, not a layer, so it
///   deliberately does **not** spend a backdrop.
///
/// ## Invariants
///
/// * 48 dp tall, always — including while empty (a field that grows when text
///   arrives reflows the list below it).
/// * The clear button is only present when there is text, and it is a real 48 dp
///   `IconButton` with a tooltip; an icon-only button with no label is not a
///   clear action, it is a mystery.
/// * Clearing goes through the controller **and** notifies [onChanged], because
///   `TextEditingController.clear()` does not fire `TextField.onChanged` — the
///   page would otherwise keep filtering by the old query.
class AppSearchField extends StatefulWidget {
  const AppSearchField({
    super.key,
    this.controller,
    this.focusNode,
    this.hintText = '',
    this.onChanged,
    this.onSubmitted,
    this.onClear,
    this.autofocus = false,
    this.clearTooltip,
    this.leadingIcon = Icons.search,
  });

  static const double height = 48;

  static const double _horizontalPadding = 12;
  static const double _iconSize = 20;
  static const double _iconGap = 8;

  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String hintText;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onClear;
  final bool autofocus;

  /// Tooltip for the clear button. Defaults to the shared "close" copy until a
  /// dedicated `commonClear` key exists.
  final String? clearTooltip;

  final IconData leadingIcon;

  @override
  State<AppSearchField> createState() => _AppSearchFieldState();
}

class _AppSearchFieldState extends State<AppSearchField> {
  late final TextEditingController _ownController;
  late final FocusNode _ownFocusNode;

  TextEditingController get _controller => widget.controller ?? _ownController;

  FocusNode get _focusNode => widget.focusNode ?? _ownFocusNode;

  @override
  void initState() {
    super.initState();
    _ownController = TextEditingController();
    _ownFocusNode = FocusNode();
    _controller.addListener(_handleTextChanged);
  }

  @override
  void didUpdateWidget(AppSearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      (oldWidget.controller ?? _ownController).removeListener(
        _handleTextChanged,
      );
      _controller.addListener(_handleTextChanged);
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_handleTextChanged);
    _ownController.dispose();
    _ownFocusNode.dispose();
    super.dispose();
  }

  void _handleTextChanged() {
    // The clear button's visibility is the only thing that depends on the text;
    // rebuilding the whole field on every keystroke would also rebuild the
    // caller's onChanged-driven list, so only the container flips.
    setState(() {});
  }

  void _clear() {
    _controller.clear();
    widget.onClear?.call();
    widget.onChanged?.call('');
    _focusNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = DesignTokens.of(context);
    final radius = BorderRadius.circular(tokens.pillRadius);
    final hasText = _controller.text.isNotEmpty;

    return Container(
      height: AppSearchField.height,
      decoration: BoxDecoration(
        color: tokens.glass ? tokens.glassTint : tokens.raised,
        borderRadius: radius,
        border: Border.all(
          color: tokens.glass ? tokens.glassRim : tokens.hairline,
          width: tokens.glass ? tokens.rimWidth : 1,
        ),
      ),
      child: Row(
        children: [
          const SizedBox(width: AppSearchField._horizontalPadding),
          Icon(
            widget.leadingIcon,
            size: AppSearchField._iconSize,
            color: scheme.onSurfaceVariant,
          ),
          const SizedBox(width: AppSearchField._iconGap),
          Expanded(
            child: TextField(
              controller: _controller,
              focusNode: _focusNode,
              autofocus: widget.autofocus,
              textInputAction: TextInputAction.search,
              onChanged: widget.onChanged,
              onSubmitted: widget.onSubmitted,
              style: AppText.body.copyWith(color: scheme.onSurface),
              textAlignVertical: TextAlignVertical.center,
              decoration: InputDecoration(
                hintText: widget.hintText,
                hintStyle: AppText.body.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
          if (hasText)
            IconButton(
              onPressed: _clear,
              tooltip: widget.clearTooltip ?? context.l10n.commonCloseHint,
              icon: Icon(Icons.close, size: 18, color: scheme.onSurfaceVariant),
            )
          else
            const SizedBox(width: AppSearchField._horizontalPadding),
        ],
      ),
    );
  }
}

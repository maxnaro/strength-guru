import 'package:flutter/services.dart';
import 'package:flutter/material.dart';

import 'editor_mobile.dart' if (dart.library.js_interop) 'editor_web.dart';

/// Keep Flutter's form decoration, but let the host own editing and selection.
class SystemTextField extends StatefulWidget {
  const SystemTextField({
    super.key,
    required this.controller,
    required this.style,
    required this.decoration,
    this.autofocus = false,
    this.maxLines = 1,
    this.enabled = true,
    this.minLines,
    this.maxLength,
    this.inputFormatters,
    this.focusNode,
    this.textAlign = TextAlign.start,
    this.textAlignVertical,
    this.keyboardType,
    this.onChanged,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final TextStyle style;
  final InputDecoration decoration;
  final bool autofocus;
  final int maxLines;
  final bool enabled;
  final int? minLines;
  final int? maxLength;
  final List<TextInputFormatter>? inputFormatters;
  final FocusNode? focusNode;
  final TextAlign textAlign;
  final TextAlignVertical? textAlignVertical;
  final TextInputType? keyboardType;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  State<SystemTextField> createState() => _SystemTextFieldState();
}

class _SystemTextFieldState extends State<SystemTextField> {
  bool focused = false;
  late final editor = PlatformEditor(
    onFocus: (value) {
      if (!mounted) return;
      if (value) _releaseOtherFocus();
      setState(() => focused = value);
    },
    onChange: (text) {
      if (!mounted || widget.controller.text == text) return;
      var value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
      for (final formatter in [
        ...?widget.inputFormatters,
        if (widget.maxLength != null)
          LengthLimitingTextInputFormatter(widget.maxLength),
      ]) {
        value = formatter.formatEditUpdate(widget.controller.value, value);
      }
      widget.controller.value = value;
      if (value.text != text) setState(() {});
      text = value.text;
      widget.onChanged?.call(text);
    },
    onSubmit: (text) => widget.onSubmitted?.call(text),
  );

  void _releaseOtherFocus() {
    final primary = FocusManager.instance.primaryFocus;
    if (primary != widget.focusNode && primary is! FocusScopeNode) {
      primary?.unfocus();
    }
  }

  @override
  void dispose() {
    editor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!usePlatformEditor || !widget.enabled) {
      return TextField(
        controller: widget.controller,
        focusNode: widget.focusNode,
        enabled: widget.enabled,
        minLines: widget.minLines,
        maxLength: widget.maxLength,
        inputFormatters: widget.inputFormatters,
        style: widget.style,
        decoration: widget.decoration,
        autofocus: widget.autofocus,
        maxLines: widget.maxLines,
        textAlign: widget.textAlign,
        textAlignVertical: widget.textAlignVertical,
        keyboardType: widget.keyboardType,
        onChanged: widget.onChanged,
        onSubmitted: widget.onSubmitted,
      );
    }
    final size = MediaQuery.textScalerOf(context).scale(widget.style.fontSize!);
    final decoration = widget.decoration;
    return ValueListenableBuilder(
      valueListenable: widget.controller,
      builder: (context, value, _) {
        final child = editor.build({
          'text': value.text,
          'lines': widget.maxLines,
          'selectAll':
              value.selection.isValid &&
              value.selection.start == 0 &&
              value.selection.end == value.text.length &&
              value.text.isNotEmpty,
          'numeric': widget.keyboardType == TextInputType.number,
          'decimal': widget.keyboardType?.decimal ?? false,
          'center': widget.textAlign == TextAlign.center,
          'autofocus': widget.autofocus,
          'size': size,
          'color': widget.style.color!.toARGB32(),
          'bold':
              (widget.style.fontWeight ?? FontWeight.normal).value >=
              FontWeight.bold.value,
          'label': decoration.labelText ?? decoration.hintText ?? 'Value',
        });
        final lines = widget.minLines == null
            ? widget.maxLines
            : ('\n'.allMatches(value.text).length + 1).clamp(
                widget.minLines!,
                widget.maxLines,
              );
        Widget field = InputDecorator(
          decoration: widget.maxLength == null
              ? decoration
              : decoration.copyWith(
                  counterText:
                      '${value.text.characters.length}/${widget.maxLength}',
                ),
          baseStyle: widget.style,
          textAlign: widget.textAlign,
          textAlignVertical: widget.textAlignVertical,
          isFocused: focused,
          isEmpty: value.text.isEmpty,
          child: SizedBox(
            height: (size * 1.4).ceilToDouble() * lines,
            child: child,
          ),
        );
        if (widget.focusNode != null) {
          field = Focus(
            focusNode: widget.focusNode,
            onFocusChange: (active) {
              if (active && !focused) editor.focus();
            },
            child: field,
          );
        }
        return field;
      },
    );
  }
}

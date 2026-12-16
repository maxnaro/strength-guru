import 'package:flutter/material.dart';
import 'package:strength_guru/widgets/system_text_field.dart';
import 'package:flutter/services.dart';

import 'tokens.dart';

class SGTextInput extends StatelessWidget {
  const SGTextInput({
    super.key,
    required this.controller,
    required this.label,
    required this.hint,
    this.maxLines = 1,
    this.minLines,
    this.enabled = true,
    this.keyboardType,
    this.inputFormatters,
    this.focusNode,
    this.onChanged,
    this.errorText,
  });

  final TextEditingController controller;
  final String label;
  final String hint;
  final int maxLines;
  final int? minLines;
  final bool enabled;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final FocusNode? focusNode;
  final ValueChanged<String>? onChanged;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    return SystemTextField(
      controller: controller,
      maxLines: maxLines,
      minLines: minLines,
      enabled: enabled,
      keyboardType: keyboardType,
      inputFormatters: inputFormatters,
      focusNode: focusNode,
      onChanged: onChanged,
      style: SGText.body(14, color: p.text),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        hintMaxLines: maxLines,
        errorText: errorText,
        errorMaxLines: 2,
        floatingLabelBehavior: maxLines > 1
            ? FloatingLabelBehavior.always
            : null,
        alignLabelWithHint: maxLines > 1,
        labelStyle: SGText.body(14, color: p.textDim),
      ),
    );
  }
}

class SGChoiceRow<T> extends StatelessWidget {
  const SGChoiceRow({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final List<(T, String, String)> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    return Row(
      spacing: 6,
      children: options.map((option) {
        final (id, label, description) = option;
        final selected = value == id;
        final radius = BorderRadius.circular(SGRadius.btn);
        return Expanded(
          child: Semantics(
            button: true,
            selected: selected,
            child: Material(
              color: selected ? p.accent.withValues(alpha: 0.12) : p.chipBg,
              shape: RoundedRectangleBorder(
                borderRadius: radius,
                side: BorderSide(
                  color: selected ? p.accent.withValues(alpha: 0.4) : p.border,
                  width: selected ? 1.5 : 0.5,
                ),
              ),
              child: InkWell(
                borderRadius: radius,
                onTap: () => onChanged(id),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        textAlign: TextAlign.center,
                        style: SGText.body(
                          13,
                          color: p.text,
                          weight: selected ? FontWeight.w600 : FontWeight.w400,
                        ),
                      ),
                      Text(
                        description,
                        textAlign: TextAlign.center,
                        style: SGText.mono(10, color: p.textDim),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}

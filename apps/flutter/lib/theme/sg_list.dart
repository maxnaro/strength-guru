import 'package:flutter/material.dart';

import 'tokens.dart';

class SGPanel extends StatelessWidget {
  const SGPanel({super.key, required this.child, this.onTap});

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    return Material(
      color: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(SGRadius.card),
        side: BorderSide(color: p.border, width: 0.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: const EdgeInsets.all(16), child: child),
      ),
    );
  }
}

class SGListItem extends StatelessWidget {
  const SGListItem({
    super.key,
    required this.title,
    this.leading,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.enabled = true,
    this.destructive = false,
  });

  final String title;
  final Widget? leading;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool enabled;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    return SGPanel(
      onTap: onTap,
      child: Row(
        spacing: 8,
        children: [
          ?leading,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                Text(
                  title,
                  style: SGText.display(
                    16,
                    color: !enabled
                        ? p.textDim
                        : destructive
                        ? p.warn
                        : p.text,
                  ),
                ),
                if (subtitle case final detail?)
                  Text(detail, style: SGText.body(14, color: p.textDim)),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

class SGListMessage extends StatelessWidget {
  const SGListMessage(this.message, {super.key, this.error = false});

  final String message;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final p = pal(context);
    return Center(
      child: Semantics(
        liveRegion: error,
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: SGText.body(14, color: error ? p.warn : p.textDim),
        ),
      ),
    );
  }
}

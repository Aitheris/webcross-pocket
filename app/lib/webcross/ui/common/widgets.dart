import 'package:flutter/material.dart';

import '../../../l10n/l10n.dart';
import '../../../ui/common/app_sheet.dart';
import '../../../ui/common/brief_notice.dart';
import '../../../ui/theme/theme.dart';

String shortTime(BuildContext context, int timestamp) {
  final value = DateTime.fromMillisecondsSinceEpoch(timestamp);
  final copy = MaterialLocalizations.of(context);
  return '${copy.formatShortDate(value)} · ${copy.formatTimeOfDay(TimeOfDay.fromDateTime(value))}';
}

Future<bool> confirmWebCross(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
  bool destructive = false,
}) async =>
    await showAppSheet<bool>(
      context,
      builder: (sheet) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetHeader(title),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(message),
                  const SizedBox(height: 16),
                  FilledButton(
                    style: destructive
                        ? FilledButton.styleFrom(
                            backgroundColor: DshColors.of(sheet).danger,
                            foregroundColor: DshColors.of(sheet).onDanger,
                          )
                        : null,
                    onPressed: () => Navigator.of(sheet).pop(true),
                    child: Text(action),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ) ??
    false;

class LoadMore extends StatefulWidget {
  const LoadMore(this.load, {super.key});

  final Future<void> Function() load;

  @override
  State<LoadMore> createState() => _LoadMoreState();
}

class _LoadMoreState extends State<LoadMore> {
  bool _busy = false;

  Future<void> _load() async {
    setState(() => _busy = true);
    try {
      await widget.load();
    } catch (_) {
      if (mounted) showBriefNotice(context, context.l10n.webCrossRequestFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Center(
    child: TextButton(
      style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
      onPressed: _busy ? null : _load,
      child: Text(context.l10n.webCrossMore),
    ),
  );
}

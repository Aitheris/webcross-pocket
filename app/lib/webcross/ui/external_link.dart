import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../../state/star_prompt.dart' show starLinkOpenerProvider;

Future<void> openWebCrossExternalLink(BuildContext context, WidgetRef ref, Uri url) async {
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    if (await ref.read(starLinkOpenerProvider)(url)) return;
  } catch (_) {
    // The clipboard remains available when the browser cannot open.
  }
  var copied = true;
  try {
    await Clipboard.setData(ClipboardData(text: url.toString()));
  } catch (_) {
    copied = false;
  }
  if (messenger != null && messenger.mounted) {
    messenger.showSnackBar(SnackBar(content: Text(copied ? l10n.shellBrowserUrlCopied : l10n.stateBrowserOpenFailed)));
  }
}

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/sessions_state.dart';

/// Selects the chat before popping routes so the home page opens on that session.
void openSessionInChat(BuildContext context, WidgetRef ref, String? sessionId) {
  ref.read(currentSessionProvider.notifier).select(sessionId);
  Navigator.of(context).popUntil((route) => route.isFirst);
}

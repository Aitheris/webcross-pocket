import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/l10n.dart';
import '../../../ui/theme/theme.dart';
import '../../state/account_state.dart';
import 'account_error.dart';

class AccountConfirmationDialog extends ConsumerStatefulWidget {
  const AccountConfirmationDialog({
    required this.title,
    required this.message,
    required this.action,
    required this.submit,
    super.key,
  });

  final String title;
  final String message;
  final String action;
  final Future<bool> Function(String password, {required void Function(String) onError}) submit;

  @override
  ConsumerState<AccountConfirmationDialog> createState() => _AccountConfirmationDialogState();
}

class _AccountConfirmationDialogState extends ConsumerState<AccountConfirmationDialog> {
  final _password = TextEditingController();
  String? _error;
  bool _submitting = false;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _submitting = true;
      _error = null;
    });
    FocusScope.of(context).unfocus();
    String? error;
    final confirmed = await widget.submit(_password.text, onError: (code) => error = code);
    if (!mounted) return;
    if (confirmed) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _submitting = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final copy = context.l10n;
    final state = ref.watch(webCrossAccountProvider);
    final colors = DshColors.of(context);
    final canSubmit = state.signedIn && !_submitting && !state.busy && _password.text.isNotEmpty;
    return PopScope(
      canPop: !_submitting,
      child: AlertDialog(
        scrollable: true,
        title: Text(widget.title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.message),
            const SizedBox(height: 16),
            TextField(
              controller: _password,
              obscureText: true,
              enabled: state.signedIn && !_submitting,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: copy.webCrossDeleteCurrentPassword),
            ),
            if (state.busy || _submitting) ...[const SizedBox(height: 12), const LinearProgressIndicator()],
            if (_error case final error?) ...[
              const SizedBox(height: 12),
              Text(switch (error) {
                'reauthentication-required' => copy.webCrossDeletePasswordInvalid,
                _ => accountError(copy, error),
              }, style: TextStyle(color: colors.danger)),
            ],
          ],
        ),
        actions: [
          TextButton(onPressed: _submitting ? null : () => Navigator.of(context).pop(), child: Text(copy.commonCancel)),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: colors.danger, foregroundColor: colors.onDanger),
            onPressed: canSubmit ? _submit : null,
            child: Text(widget.action),
          ),
        ],
      ),
    );
  }
}

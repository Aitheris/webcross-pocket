import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../l10n/l10n.dart';
import '../../../ui/theme/theme.dart';
import '../../account/account_models.dart';
import '../../state/account_state.dart';
import 'account_error.dart';

class AccountDeletionDialog extends ConsumerStatefulWidget {
  const AccountDeletionDialog({required this.options, super.key});

  final AccountDeletionOptions options;

  @override
  ConsumerState<AccountDeletionDialog> createState() => _AccountDeletionDialogState();
}

class _AccountDeletionDialogState extends ConsumerState<AccountDeletionDialog> {
  final _password = TextEditingController();
  AccountDeletionOAuthProof? _proof;
  String? _error;
  bool _submitting = false;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _verify(String provider) async {
    setState(() => _error = null);
    String? error;
    final proof = await ref
        .read(webCrossAccountProvider.notifier)
        .verifyDeletionOAuth(
          provider,
          (url) => launchUrl(url, mode: LaunchMode.externalApplication),
          () => mounted && ModalRoute.isCurrentOf(context) == true,
          onError: (code) => error = code,
        );
    if (!mounted) return;
    setState(() {
      _proof = proof;
      _error = error;
    });
  }

  Future<void> _submit() async {
    setState(() {
      _submitting = true;
      _error = null;
    });
    FocusScope.of(context).unfocus();
    String? error;
    final deleted = await ref
        .read(webCrossAccountProvider.notifier)
        .deleteAccount(
          password: widget.options.requiresPassword ? _password.text : null,
          oauth: _proof,
          onError: (code) => error = code,
        );
    if (!mounted) return;
    if (deleted) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      if (error == 'oauth-invalid' || error == 'reauthentication-required') _proof = null;
      _submitting = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final copy = context.l10n;
    final state = ref.watch(webCrossAccountProvider);
    final options = widget.options;
    final colors = DshColors.of(context);
    final canSubmit =
        state.signedIn &&
        !_submitting &&
        !state.busy &&
        (options.requiresPassword ? _password.text.isNotEmpty : _proof != null);
    return PopScope(
      canPop: !_submitting,
      child: AlertDialog(
        scrollable: true,
        title: Text(copy.webCrossDeleteConfirmTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(copy.webCrossDeleteFinalWarning),
            const SizedBox(height: 16),
            if (options.requiresPassword)
              TextField(
                controller: _password,
                obscureText: true,
                enabled: state.signedIn && !_submitting,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(labelText: copy.webCrossDeleteCurrentPassword),
              )
            else if (_proof != null)
              Text(copy.webCrossDeleteIdentityVerified)
            else if (options.providers.isEmpty)
              Text(switch (options.supportEmail) {
                final email? => '${copy.webCrossDeleteVerificationUnavailable}\n$email',
                null => copy.webCrossDeleteVerificationUnavailable,
              })
            else if (state.busy && !_submitting)
              Text(copy.webCrossDeleteBrowserHint)
            else
              for (final provider in options.providers)
                OutlinedButton(
                  onPressed: state.signedIn ? () => _verify(provider) : null,
                  child: Text(
                    copy.webCrossDeleteVerifyProvider(switch (provider) {
                      'github' => 'GitHub',
                      'google' => 'Google',
                      'wechat' => 'WeChat',
                      _ => provider,
                    }),
                  ),
                ),
            if (state.busy || _submitting) ...[const SizedBox(height: 12), const LinearProgressIndicator()],
            if (_error case final error?) ...[
              const SizedBox(height: 12),
              Text(switch (error) {
                'reauthentication-required' when options.requiresPassword => copy.webCrossDeletePasswordInvalid,
                'reauthentication-required' ||
                'oauth-invalid' ||
                'oauth-expired' ||
                'oauth-failed' ||
                'provider-disabled' => copy.webCrossDeleteVerificationFailed,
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
            child: Text(copy.webCrossDeleteConfirm),
          ),
        ],
      ),
    );
  }
}

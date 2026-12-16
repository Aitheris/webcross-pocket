import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/l10n.dart';
import '../../account/account_models.dart';
import '../../account/account_repository.dart';
import '../../config/app_config.dart';
import '../../state/account_state.dart';
import '../../../ui/common/app_dialog.dart';
import '../../../ui/common/brief_notice.dart';
import '../../../ui/common/list_page_row.dart';
import '../../../ui/shell/page_frame.dart';
import '../../../ui/theme/app_icons.dart';
import '../../../ui/theme/theme.dart';
import 'account_confirmation_dialog.dart';
import 'account_error.dart';
import 'device_name_dialog.dart';
import '../common/widgets.dart';
import '../external_link.dart';

Future<void> openWebCrossAccount(BuildContext context) =>
    Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const _WebCrossAccountPage()));

class _WebCrossAccountPage extends ConsumerStatefulWidget {
  const _WebCrossAccountPage();

  @override
  ConsumerState<_WebCrossAccountPage> createState() => _WebCrossAccountPageState();
}

class _WebCrossAccountPageState extends ConsumerState<_WebCrossAccountPage> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _deviceName = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final account = ref.read(webCrossAccountProvider.notifier);
      await account.initialize();
    });
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _deviceName.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_email.text.trim().isEmpty || _password.text.isEmpty) return;
    if (_deviceName.text.trim().length > WebCrossAccountRepository.phoneNameLimit) {
      showBriefNotice(context, context.l10n.webCrossDeviceNameTooLong);
      return;
    }
    FocusScope.of(context).unfocus();
    final copy = context.l10n;
    await ref
        .read(webCrossAccountProvider.notifier)
        .login(
          _email.text,
          _password.text,
          deviceName: _deviceName.text,
          confirmReplacement: (name) async {
            if (!mounted || ModalRoute.isCurrentOf(context) != true) return false;
            return confirmWebCross(
              context,
              title: copy.webCrossReplacePhone,
              message: copy.webCrossReplacePhoneHint(name),
              action: copy.webCrossReplacePhone,
              destructive: true,
            );
          },
        );
    if (!mounted || !ref.read(webCrossAccountProvider).signedIn) return;
    if (ModalRoute.isCurrentOf(context) == true) Navigator.of(context).pop();
  }

  Future<void> _logout() async {
    final copy = context.l10n;
    final confirmed = await confirmWebCross(
      context,
      title: copy.commonSignOut,
      message: copy.webCrossSignOutHint,
      action: copy.commonSignOut,
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    await ref.read(webCrossAccountProvider.notifier).logout();
    if (mounted && !ref.read(webCrossAccountProvider).signedIn) Navigator.of(context).pop();
  }

  Future<void> _manageDesktops() async {
    final copy = context.l10n;
    final account = ref.read(webCrossAccountProvider.notifier);
    final devices = await account.signedInDesktops();
    if (devices == null || !mounted) return;
    if (devices.isEmpty) {
      showBriefNotice(context, copy.webCrossNoDesktops);
      return;
    }
    final device = await showAppDialog<SignedInDesktop>(
      context: context,
      builder: (dialog) => _SignedInDesktopsDialog(devices: devices),
    );
    if (device == null || !mounted) return;
    final revoked = await showAppDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AccountConfirmationDialog(
        title: copy.webCrossRevokeDesktop(device.name),
        message: copy.webCrossRevokeImpact,
        action: copy.commonSignOut,
        submit: (password, {required onError}) => account.revokeDesktop(device.id, password, onError: onError),
      ),
    );
    if (revoked == true && mounted) showBriefNotice(context, copy.webCrossDesktopRevoked);
  }

  Future<void> _deleteAccount() async {
    final copy = context.l10n;
    final proceed = await showAppDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: Text(copy.webCrossDeleteAccount),
        content: Text(copy.webCrossDeleteImpact),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialog).pop(), child: Text(copy.commonCancel)),
          TextButton(onPressed: () => Navigator.of(dialog).pop(true), child: Text(copy.webCrossDeleteContinue)),
        ],
      ),
    );
    if (proceed != true || !mounted) return;
    final options = await ref.read(webCrossAccountProvider.notifier).deletionOptions();
    if (options == null || !mounted || ModalRoute.isCurrentOf(context) != true) return;
    final deleted = await showAppDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => AccountConfirmationDialog(
        title: copy.webCrossDeleteConfirmTitle,
        message: copy.webCrossDeleteScope(options.email, options.desktops, options.bindings),
        action: copy.webCrossDeleteConfirm,
        submit: ref.read(webCrossAccountProvider.notifier).deleteAccount,
      ),
    );
    if (deleted != true || !mounted) return;
    showBriefNotice(context, copy.webCrossDeleteSuccess);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final copy = context.l10n;
    final state = ref.watch(webCrossAccountProvider);
    return AppPage.list(
      title: state.signedIn ? copy.webCrossAccount : copy.webCrossSignIn,
      subtitle: Text(state.signedIn ? copy.commonSignedIn : copy.webCrossSignInHint),
      children: [
        if (state.signedIn) ...[
          ListPageCard(
            children: [
              ListPageRow(
                icon: AppIcons.rename,
                title: copy.webCrossLocalDeviceName,
                subtitle: state.phoneName,
                onTap: state.busy || state.phoneName == null
                    ? null
                    : () => showAppDialog<void>(
                        context: context,
                        barrierDismissible: false,
                        builder: (_) => DeviceNameDialog(name: state.phoneName!),
                      ),
              ),
              ListPageRow(
                icon: AppIcons.computer,
                title: copy.webCrossSignedInDesktops,
                onTap: state.busy ? null : _manageDesktops,
              ),
              ListPageRow(
                icon: AppIcons.logout,
                title: copy.commonSignOut,
                danger: true,
                onTap: state.busy ? null : _logout,
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: DshColors.of(context).textTertiary,
                  minimumSize: const Size(0, 44),
                ),
                onPressed: state.busy ? null : _deleteAccount,
                child: Text(copy.webCrossDeleteAccount),
              ),
            ),
          ),
        ] else
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: AutofillGroup(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _email,
                    autofillHints: const [AutofillHints.email],
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(labelText: copy.webCrossEmail),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _password,
                    autofillHints: const [AutofillHints.password],
                    obscureText: true,
                    onSubmitted: (_) => _submit(),
                    decoration: InputDecoration(labelText: copy.webCrossPassword),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _deviceName,
                    enabled: !state.busy,
                    maxLength: WebCrossAccountRepository.phoneNameLimit,
                    decoration: InputDecoration(
                      labelText: copy.webCrossDeviceName,
                      hintText: state.phoneName,
                      counterText: '',
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(onPressed: state.busy ? null : _submit, child: Text(copy.webCrossLogIn)),
                  const SizedBox(height: 8),
                  Center(
                    child: Semantics(
                      link: true,
                      child: TextButton(
                        onPressed: () => unawaited(
                          openWebCrossExternalLink(
                            context,
                            ref,
                            WebCrossAppConfig.privacyPolicyUri(Localizations.localeOf(context)),
                          ),
                        ),
                        child: Text(copy.webCrossPrivacyPolicy),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (state.error case final error?)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Text(accountError(copy, error), style: TextStyle(color: DshColors.of(context).danger)),
          ),
      ],
    );
  }
}

class _SignedInDesktopsDialog extends StatelessWidget {
  const _SignedInDesktopsDialog({required this.devices});

  final List<SignedInDesktop> devices;

  static String _platformLabel(String raw) => switch (raw.toLowerCase()) {
    'darwin' || 'macos' || 'mac' => 'macOS',
    'linux' => 'Linux',
    'win32' || 'windows' => 'Windows',
    _ => raw,
  };

  @override
  Widget build(BuildContext context) {
    final copy = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = DshColors.of(context);
    return AlertDialog(
      scrollable: true,
      title: Text(copy.webCrossSignedInDesktops),
      contentPadding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
      content: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 280),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            for (final item in devices)
              DecoratedBox(
                decoration: ShapeDecoration(
                  color: scheme.onSurface.withValues(alpha: 0.04),
                  shape: AppShape.outlined(scheme.outlineVariant.withValues(alpha: 0.5), radius: AppShape.md, width: 0.5),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
                  child: Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: ShapeDecoration(
                          color: scheme.onSurface.withValues(alpha: 0.06),
                          shape: const SquircleBorder(borderRadius: AppShape.radiusSm),
                        ),
                        child: Icon(AppIcons.computer, size: 18, color: scheme.onSurfaceVariant),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              item.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _platformLabel(item.platform),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(color: colors.textTertiary),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: colors.danger,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          minimumSize: const Size(0, 36),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () => Navigator.of(context).pop(item),
                        child: Text(copy.commonSignOut),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(copy.commonClose)),
      ],
    );
  }
}

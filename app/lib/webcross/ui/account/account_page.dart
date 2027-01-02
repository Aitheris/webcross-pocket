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
import '../../../ui/common/overview_card.dart';
import '../../../ui/shell/page_frame.dart';
import '../../../ui/theme/app_icons.dart';
import '../../../ui/theme/theme.dart';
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
      if (mounted) unawaited(account.syncAccountProfile());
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
          requestFactor: () async {
            if (!mounted || ModalRoute.isCurrentOf(context) != true) return null;
            return showAppDialog<String>(context: context, builder: (_) => const _FactorDialog());
          },
          confirmReplacement: (devices) async {
            if (!mounted || ModalRoute.isCurrentOf(context) != true) return null;
            final selected = await showAppDialog<SignedInDevice>(
              context: context,
              builder: (dialog) => _SignedInDevicesDialog(
                devices: devices,
                title: copy.webCrossReplacePhone,
                mobile: true,
                onSelect: (device) => Navigator.of(dialog).pop(device),
              ),
            );
            if (selected == null || !mounted) return null;
            final approved = await confirmWebCross(
              context,
              title: copy.webCrossReplacePhone,
              message: copy.webCrossReplacePhoneHint(selected.name),
              action: copy.commonSignOut,
              destructive: true,
            );
            return approved ? selected.id : null;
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

  Future<void> _showDevices({bool mobile = false}) async {
    final copy = context.l10n;
    final account = ref.read(webCrossAccountProvider.notifier);
    final devices = await account.signedInDevices(mobile: mobile);
    if (devices == null || !mounted) return;
    if (devices.isEmpty) {
      showBriefNotice(context, mobile ? copy.webCrossNoPhones : copy.webCrossNoDesktops);
      return;
    }
    await showAppDialog<void>(
      context: context,
      builder: (_) => _SignedInDevicesDialog(
        devices: devices,
        title: mobile ? copy.webCrossPhones : copy.webCrossSignedInDesktops,
        mobile: mobile,
      ),
    );
  }

  /* Account deletion is temporarily hidden in Pocket.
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
        message: copy.webCrossDeleteScope(options.email, options.desktops, options.phones),
        action: copy.webCrossDeleteConfirm,
        submit: ref.read(webCrossAccountProvider.notifier).deleteAccount,
      ),
    );
    if (deleted != true || !mounted) return;
    showBriefNotice(context, copy.webCrossDeleteSuccess);
    Navigator.of(context).pop();
  }
  */

  @override
  Widget build(BuildContext context) {
    final copy = context.l10n;
    final state = ref.watch(webCrossAccountProvider);
    final primary = state.accountPrimary;
    return AppPage.list(
      title: state.signedIn ? copy.webCrossAccount : copy.webCrossSignIn,
      subtitle: state.signedIn ? (primary == null ? Text(copy.commonSignedIn) : null) : Text(copy.webCrossSignInHint),
      children: [
        if (state.signedIn) ...[
          if (primary != null)
            OverviewCard(
              leading: const OverviewGlyph(AppIcons.account),
              title: Text(primary),
              subtitle: Text(state.accountSecondary ?? copy.commonSignedIn),
            ),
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
                onTap: state.busy ? null : _showDevices,
              ),
              ListPageRow(
                icon: AppIcons.thisPhone,
                title: copy.webCrossPhones,
                onTap: state.busy ? null : () => _showDevices(mobile: true),
              ),
              ListPageRow(
                icon: Icons.security_outlined,
                title: copy.webCrossFactorTitle,
                subtitle: state.mfaEnabled ? copy.webCrossFactorOn : copy.webCrossFactorOff,
              ),
              ListPageRow(
                icon: AppIcons.logout,
                title: copy.commonSignOut,
                danger: true,
                onTap: state.busy ? null : _logout,
              ),
            ],
          ),
          /* Temporarily hide the account deletion entry.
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
          */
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

class _SignedInDevicesDialog extends StatelessWidget {
  const _SignedInDevicesDialog({required this.devices, required this.title, this.mobile = false, this.onSelect});

  final String title;
  final List<SignedInDevice> devices;
  final bool mobile;
  final ValueChanged<SignedInDevice>? onSelect;

  static String _platformLabel(String raw) => switch (raw.toLowerCase()) {
    'darwin' || 'macos' || 'mac' => 'macOS',
    'linux' => 'Linux',
    'win32' || 'windows' => 'Windows',
    'ios' => 'iOS',
    'android' => 'Android',
    'ohos' => 'HarmonyOS',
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
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      title: Text(title),
      contentPadding: const EdgeInsets.fromLTRB(24, 12, 24, 4),
      content: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 260),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, item) in devices.indexed) ...[
              if (index > 0) const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 10, 0, 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(item.name, style: theme.textTheme.titleSmall?.copyWith(color: scheme.onSurface)),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Icon(mobile ? AppIcons.thisPhone : AppIcons.computer, size: 16, color: colors.textTertiary),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            _platformLabel(item.platform),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(color: colors.textTertiary),
                          ),
                        ),
                        if (onSelect case final select?) ...[
                          const SizedBox(width: 8),
                          TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: colors.danger,
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              minimumSize: const Size(0, 36),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: () => select(item),
                            child: Text(copy.commonSignOut),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(copy.commonClose))],
    );
  }
}

class _FactorDialog extends StatefulWidget {
  const _FactorDialog();

  @override
  State<_FactorDialog> createState() => _FactorDialogState();
}

class _FactorDialogState extends State<_FactorDialog> {
  final _code = TextEditingController();
  bool _invalid = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _submit() {
    final code = _code.text.replaceAll(RegExp(r'[-\s]'), '').toUpperCase();
    if (!RegExp(r'^(?:\d{6}|[A-F0-9]{32})$').hasMatch(code)) {
      setState(() => _invalid = true);
      return;
    }
    Navigator.of(context).pop(code);
  }

  @override
  Widget build(BuildContext context) {
    final copy = context.l10n;
    return AlertDialog(
      scrollable: true,
      title: Text(copy.webCrossFactorTitle),
      content: TextField(
        controller: _code,
        autofocus: true,
        autocorrect: false,
        enableSuggestions: false,
        autofillHints: const [AutofillHints.oneTimeCode],
        onSubmitted: (_) => _submit(),
        decoration: InputDecoration(
          labelText: copy.webCrossFactorCode,
          errorText: _invalid ? copy.webCrossFactorInvalid : null,
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(copy.commonCancel)),
        FilledButton(onPressed: _submit, child: Text(copy.commonConfirm)),
      ],
    );
  }
}

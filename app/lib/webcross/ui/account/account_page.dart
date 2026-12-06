import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../l10n/l10n.dart';
import '../../account/account_repository.dart';
import '../../state/account_state.dart';
import '../../../ui/common/app_dialog.dart';
import '../../../ui/common/brief_notice.dart';
import '../../../ui/common/list_page_row.dart';
import '../../../ui/shell/page_frame.dart';
import '../../../ui/theme/app_icons.dart';
import '../../../ui/theme/theme.dart';
import 'account_deletion_dialog.dart';
import 'account_error.dart';
import 'device_name_dialog.dart';
import '../common/widgets.dart';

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
      if (mounted && !ref.read(webCrossAccountProvider).signedIn) await account.loadProviders();
    });
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _deviceName.dispose();
    super.dispose();
  }

  Future<void> _runSignIn(Future<void> Function() signIn) async {
    if (_deviceName.text.trim().length > WebCrossAccountRepository.phoneNameLimit) {
      showBriefNotice(context, context.l10n.webCrossDeviceNameTooLong);
      return;
    }
    FocusScope.of(context).unfocus();
    await signIn();
    if (!mounted || !ref.read(webCrossAccountProvider).signedIn) return;
    if (ModalRoute.isCurrentOf(context) == true) Navigator.of(context).pop();
  }

  void _submit() {
    if (_email.text.trim().isEmpty || _password.text.isEmpty) return;
    final account = ref.read(webCrossAccountProvider.notifier);
    unawaited(_runSignIn(() => account.login(_email.text, _password.text, deviceName: _deviceName.text)));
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
      builder: (_) => AccountDeletionDialog(options: options),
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
                  for (final provider in state.providers)
                    OutlinedButton(
                      onPressed: state.busy
                          ? null
                          : () => _runSignIn(
                              () => ref
                                  .read(webCrossAccountProvider.notifier)
                                  .oauth(
                                    provider,
                                    (url) => launchUrl(url, mode: LaunchMode.externalApplication),
                                    () => mounted,
                                    deviceName: _deviceName.text,
                                  ),
                            ),
                      child: Text(copy.webCrossContinueProvider(provider == 'wechat' ? 'WeChat' : provider)),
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

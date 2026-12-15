import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/l10n.dart';
import '../../state/account_state.dart';
import '../../usage/usage_controller.dart';
import '../../account/account_models.dart';
import '../../../ui/common/brief_notice.dart';
import '../../../ui/common/empty_view.dart';
import '../../../ui/common/smooth_size.dart';
import '../../../ui/remote/pairing_page.dart' show pairingScannerProvider;
import '../../../ui/shell/page_frame.dart';
import '../../../ui/theme/app_icons.dart';
import '../../../ui/theme/theme.dart';
import '../common/widgets.dart';
import 'account_page.dart';
import 'account_error.dart';

Future<void> openPairingLink(BuildContext context, Uri uri) async {
  final PairInvite invite;
  try {
    invite = PairInvite.parse(uri.toString());
  } on FormatException {
    showBriefNotice(context, context.l10n.webCrossPairInvalid);
    return;
  }
  final scope = ProviderScope.containerOf(context, listen: false);
  await scope.read(webCrossAccountProvider.notifier).initialize();
  if (!context.mounted) return;
  if (!scope.read(webCrossAccountProvider).signedIn) {
    await openWebCrossAccount(context);
    if (!context.mounted || !scope.read(webCrossAccountProvider).signedIn) return;
  }
  final copy = context.l10n;
  final confirmed = await confirmWebCross(
    context,
    title: copy.webCrossPairSubmit,
    message: copy.webCrossPairConfirmLink,
    action: copy.webCrossPairSubmit,
  );
  if (confirmed && context.mounted) await openWebCrossPairing(context, invite: invite);
}

Future<bool?> openWebCrossPairing(BuildContext context, {PairInvite? invite}) =>
    Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => _WebCrossPairPage(invite)));

class _WebCrossPairPage extends ConsumerStatefulWidget {
  const _WebCrossPairPage(this.invite);
  final PairInvite? invite;

  @override
  ConsumerState<_WebCrossPairPage> createState() => _WebCrossPairPageState();
}

class _WebCrossPairPageState extends ConsumerState<_WebCrossPairPage> {
  final _link = TextEditingController();
  PairClaim? _claim;
  Timer? _poll;
  String? _error;
  bool _claiming = false;
  bool _showLinkInput = false;

  @override
  void initState() {
    super.initState();
    final invite = widget.invite;
    if (invite == null) return;
    _claiming = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_claimInvite(invite));
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    _link.dispose();
    super.dispose();
  }

  Future<void> _scan(String text) {
    if (_showLinkInput) setState(() => _showLinkInput = false);
    return _submit(text);
  }

  Future<void> _submit(String text, {bool fromClipboard = false}) async {
    if (_claiming || _claim != null) return;
    final PairInvite invite;
    try {
      invite = PairInvite.parse(text);
    } on FormatException {
      if (fromClipboard) {
        showBriefNotice(context, context.l10n.webCrossPairInvalid);
      } else {
        _retry('invalid-code');
      }
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _claiming = true;
      _error = null;
    });
    await _claimInvite(invite);
  }

  Future<void> _claimInvite(PairInvite invite) async {
    final claim = await ref.read(webCrossAccountProvider.notifier).claim(invite);
    if (!mounted) return;
    _claiming = false;
    if (claim == null) {
      _retry(ref.read(webCrossAccountProvider).error ?? 'request-failed');
      return;
    }
    setState(() => _claim = claim);
    unawaited(_check(claim));
  }

  Future<void> _check(PairClaim claim) async {
    final account = ref.read(webCrossAccountProvider.notifier);
    final deadline = claim.expiresAt;
    if (deadline == null) {
      await account.publishCachedComputers();
    } else {
      await account.refreshComputers();
    }
    if (!mounted) return;
    final state = ref.read(webCrossAccountProvider);
    final computer = state.computers.where((computer) => computer.id == claim.id).firstOrNull;
    if (computer != null) {
      await account.chooseComputer(computer);
      if (!mounted) return;
      if (ref.read(webCrossAccountProvider).selected == computer) {
        ref.read(pocketUsageProvider)?.record(PocketMetric.pairingSuccess);
        Navigator.of(context).pop(true);
      } else {
        _retry('request-failed');
      }
      return;
    }
    if (!state.signedIn || deadline == null || !deadline.isAfter(DateTime.now())) {
      if (state.signedIn && deadline != null) {
        await ref.read(webCrossAccountRepositoryProvider).expireClaim(claim.id);
        if (!mounted) return;
      }
      _retry(state.signedIn ? 'not-found' : 'login-required');
      return;
    }
    _poll = Timer(const Duration(seconds: 2), () => unawaited(_check(claim)));
  }

  void _retry(String error) {
    if (error != 'invalid-code') ref.read(pocketUsageProvider)?.record(PocketMetric.pairingFailure);
    setState(() {
      _claim = null;
      _error = error;
    });
  }

  Future<void> _paste() async {
    final String? text;
    try {
      text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    } on PlatformException {
      if (mounted) showBriefNotice(context, context.l10n.webCrossPairClipboardFailed);
      return;
    }
    if (!mounted) return;
    if (text == null || text.trim().isEmpty) {
      showBriefNotice(context, context.l10n.remotePairPasteEmpty);
      return;
    }
    await _submit(text, fromClipboard: true);
  }

  String _errorMessage(L10n copy, String code) =>
      code == 'invalid-code' ? copy.webCrossPairInvalid : accountError(copy, code);

  @override
  Widget build(BuildContext context) {
    final copy = context.l10n;
    final waiting = _claim != null || _claiming;
    final error = _error;
    return AppPage(
      title: copy.webCrossPair,
      subtitle: waiting ? null : Text(copy.webCrossPairHint),
      padBottom: !waiting,
      slivers: [
        if (waiting)
          SliverFillRemaining(
            hasScrollBody: false,
            child: SafeArea(
              top: false,
              child: Center(
                child: EmptyView(
                  icon: AppIcons.computer,
                  title: copy.webCrossPairWaiting,
                  message: copy.webCrossPairWaitingHint,
                ),
              ),
            ),
          )
        else
          SliverList.list(
            children: [
              if (error != null && !_showLinkInput)
                EmptyView(
                  icon: AppIcons.warning,
                  title: _errorMessage(copy, error),
                  actionLabel: copy.remotePairScanAgain,
                  onAction: () => setState(() => _error = null),
                )
              else
                Align(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 320),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: ClipRSuperellipse(
                        borderRadius: AppShape.radiusLg,
                        child: AspectRatio(aspectRatio: 1, child: ref.watch(pairingScannerProvider)(context, _scan)),
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  children: [
                    TextButton.icon(
                      onPressed: () => setState(() {
                        _showLinkInput = !_showLinkInput;
                        _error = null;
                      }),
                      icon: Icon(_showLinkInput ? AppIcons.collapse : AppIcons.keyboard),
                      label: Text(_showLinkInput ? copy.commonCollapse : copy.webCrossPairEnterLink),
                    ),
                    TextButton.icon(
                      onPressed: _paste,
                      icon: const Icon(AppIcons.paste),
                      label: Text(copy.webCrossPairReadClipboard),
                    ),
                  ],
                ),
              ),
              SmoothSize(
                duration: AppMotion.of(context, AppMotion.standard),
                curve: AppMotion.collapseCurve,
                alignment: Alignment.topCenter,
                child: _showLinkInput
                    ? Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextField(
                              controller: _link,
                              autofocus: true,
                              keyboardType: TextInputType.url,
                              textInputAction: TextInputAction.go,
                              autocorrect: false,
                              enableSuggestions: false,
                              onChanged: (_) {
                                if (_error != null) setState(() => _error = null);
                              },
                              onSubmitted: _submit,
                              decoration: InputDecoration(
                                labelText: copy.webCrossPairLink,
                                error: error == null ? null : Text(_errorMessage(copy, error)),
                              ),
                            ),
                            const SizedBox(height: 16),
                            FilledButton(onPressed: () => _submit(_link.text), child: Text(copy.webCrossPairSubmit)),
                          ],
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
      ],
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/l10n.dart';
import '../../account/account_repository.dart';
import '../../state/account_state.dart';
import 'account_error.dart';

class DeviceNameDialog extends ConsumerStatefulWidget {
  const DeviceNameDialog({super.key, required this.name});

  final String name;

  @override
  ConsumerState<DeviceNameDialog> createState() => _DeviceNameDialogState();
}

class _DeviceNameDialogState extends ConsumerState<DeviceNameDialog> {
  late final _name = TextEditingController(text: widget.name);
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (ref.read(webCrossAccountProvider).busy) return;
    final value = _name.text.trim();
    if (value.isEmpty || value.length > WebCrossAccountRepository.phoneNameLimit) {
      final copy = context.l10n;
      setState(() => _error = value.isEmpty ? copy.webCrossDeviceNameRequired : copy.webCrossDeviceNameTooLong);
      return;
    }
    if (value == widget.name) {
      Navigator.of(context).pop();
      return;
    }
    setState(() => _error = null);
    final renamed = await ref
        .read(webCrossAccountProvider.notifier)
        .renameDevice(
          value,
          onError: (code) {
            if (mounted) setState(() => _error = accountError(context.l10n, code));
          },
        );
    if (renamed && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final copy = context.l10n;
    final busy = ref.watch(webCrossAccountProvider.select((state) => state.busy));
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        scrollable: true,
        title: Text(copy.webCrossRenameDevice),
        content: TextField(
          controller: _name,
          enabled: !busy,
          autofocus: true,
          maxLength: WebCrossAccountRepository.phoneNameLimit,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _save(),
          decoration: InputDecoration(labelText: copy.webCrossLocalDeviceName, errorText: _error),
        ),
        actions: [
          TextButton(onPressed: busy ? null : () => Navigator.of(context).pop(), child: Text(copy.commonCancel)),
          FilledButton(onPressed: busy ? null : _save, child: Text(copy.commonSave)),
        ],
      ),
    );
  }
}

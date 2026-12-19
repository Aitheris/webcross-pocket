import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/l10n.dart';
import '../../../state/models_state.dart';
import '../../../state/providers_state.dart';
import '../../../state/read_list_epoch.dart';
import '../../../ui/common/app_dialog.dart';
import '../../../ui/theme/app_icons.dart';
import '../../../ui/theme/theme.dart';
import '../../session/dsh_carrier.dart';

class WebCrossDeleteKey extends ConsumerWidget {
  const WebCrossDeleteKey({super.key, required this.snapshot, required this.provider, required this.onDeleted});

  final ProvidersSnapshot snapshot;
  final CustomProvider provider;
  final VoidCallback onDeleted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final backend = ref.watch(providerBackendProvider);
    if (backend is! ClientProviderBackend || backend.client.carrier is! WebCrossDshCarrier) {
      return const SizedBox.shrink();
    }
    if (!backend.client.supportsEndpoint('credentials/unset')) return const SizedBox.shrink();
    final key = provider.apiKeyEnv;
    if (key == null || !snapshot.writable) return const SizedBox.shrink();
    final status = snapshot.credentials[key];
    if (status == null || !status.configured || !status.writable || status.source == 'env') {
      return const SizedBox.shrink();
    }
    if (snapshot.providers.any((p) => p.id != provider.id && p.apiKeyEnv == key)) {
      return const SizedBox.shrink();
    }
    return Center(
      child: TextButton.icon(
        style: TextButton.styleFrom(foregroundColor: DshColors.of(context).danger),
        onPressed: () => _delete(context, ref, backend, key),
        icon: const Icon(AppIcons.apiKey, size: 19),
        label: Text(context.l10n.webCrossDeleteKey),
      ),
    );
  }

  Future<void> _delete(BuildContext context, WidgetRef ref, ProviderBackend backend, String key) async {
    final l10n = context.l10n;
    final confirmed = await showAppDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(l10n.webCrossDeleteKey),
        content: Text(l10n.webCrossDeleteKeyBody),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: Text(l10n.commonCancel)),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: DshColors.of(dialog).danger),
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(l10n.commonDelete),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    if (ref.read(providerBackendProvider) != backend) return;
    ref.read(readListCredentialEpochProvider.notifier).advance();
    try {
      await backend.clearKey(key);
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(describeProviderError(error))));
      }
      return;
    }
    if (!context.mounted) return;
    ref.invalidate(customProvidersProvider);
    ref.invalidate(modelCatalogProvider);
    onDeleted();
  }
}

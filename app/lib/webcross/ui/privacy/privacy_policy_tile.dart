import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../ui/settings/settings_widgets.dart';
import '../../../ui/theme/app_icons.dart';
import '../../config/app_config.dart';
import '../external_link.dart';

class WebCrossPrivacyPolicyTile extends ConsumerWidget {
  const WebCrossPrivacyPolicyTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = WebCrossAppConfig.privacyPolicyUri(Localizations.localeOf(context));
    return SettingsSection(
      children: [
        Semantics(
          link: true,
          child: SettingsTile(
            spot: Spots.privacyPolicy,
            subtitle: url.host,
            trailing: Icon(AppIcons.openExternal, size: 18, color: Theme.of(context).colorScheme.onSurfaceVariant),
            onTap: () => unawaited(openWebCrossExternalLink(context, ref, url)),
          ),
        ),
      ],
    );
  }
}

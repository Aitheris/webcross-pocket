import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/l10n.dart';
import '../../../state/app_info.dart';
import '../../../state/update_state.dart' show managedUpdatesProvider;
import '../../../state/star_prompt.dart' show starProjectPage;
import '../../../ui/settings/about_page.dart' show installedVersionLabel;
import '../../../ui/settings/settings_widgets.dart';
import '../../../ui/shell/brand_mark.dart';
import '../../../ui/shell/page_frame.dart';
import '../../../ui/theme/app_icons.dart';
import '../../../ui/theme/theme.dart';
import '../../../ui/update/update_tiles.dart';
import '../../config/app_config.dart';
import '../external_link.dart';

const _productName = 'WebCross';
final _upstream = Uri.https('github.com', '/ccch1mneyyy/dsh-go');
final _author = Uri.parse(AppInfo.authorGithubUrl);

/// ICP filing number. MIIT's App filing notice (第八条) requires showing it in
/// a prominent place and tap-linking it to the filing system for public lookup.
const _icpFiling = '粤ICP备2026196791号-2A';
final _icpFilingUrl = Uri.https('beian.miit.gov.cn');

class WebCrossAboutPage extends ConsumerWidget {
  const WebCrossAboutPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final copy = context.l10n;
    final theme = Theme.of(context);
    final colors = DshColors.of(context);
    final version = installedVersionLabel(ref);
    final website = ref.watch(webCrossAppConfigProvider)?.websiteUrl;
    final privacyUrl = WebCrossAppConfig.privacyPolicyUri(Localizations.localeOf(context));
    final secondaryStyle = theme.textTheme.bodyMedium!.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return AppPage.list(
      title: copy.webCrossAboutTitle,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
          child: Column(
            children: [
              const ExcludeSemantics(child: BrandMark(size: 52)),
              const SizedBox(height: 14),
              Text(_productName, style: theme.textTheme.titleLarge, textAlign: TextAlign.center),
              const SizedBox(height: 4),
              SpotAnchor(
                spot: Spots.version,
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 6,
                  children: [
                    Text(copy.commonVersion, style: secondaryStyle),
                    Text(version, style: AppType.tabular(secondaryStyle)),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Text(copy.webCrossAboutDescription, style: secondaryStyle, textAlign: TextAlign.center),
            ],
          ),
        ),
        SettingsSection(
          children: [
            if (ref.watch(managedUpdatesProvider) != null) const AppUpdateTiles(),
            if (website != null)
              _externalLink(context, ref, copy.webCrossAboutWebsite, website, subtitle: website.host),
            _externalLink(context, ref, copy.webCrossPrivacyPolicy, privacyUrl, subtitle: privacyUrl.host),
            _externalLink(
              context,
              ref,
              Spots.pocketRepository.title(copy),
              starProjectPage,
              subtitle: '${starProjectPage.host}${starProjectPage.path}',
              spot: Spots.pocketRepository,
            ),
          ],
        ),
        SettingsSection(
          title: copy.webCrossAboutProjects,
          children: [
            _externalLink(
              context,
              ref,
              Spots.aboutUpstream.title(copy),
              _upstream,
              subtitle: copy.webCrossAboutUpstreamHint,
              spot: Spots.aboutUpstream,
            ),
            _externalLink(context, ref, copy.webCrossAboutAuthor, _author, subtitle: AppInfo.author),
            SettingsTile(
              spot: Spots.licenses,
              onTap: () => showLicensePage(
                context: context,
                applicationName: _productName,
                applicationVersion: version,
                applicationIcon: const Padding(padding: EdgeInsets.all(12), child: BrandMark(size: 48)),
                applicationLegalese: copy.webCrossAboutDisclaimer,
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
          child: Text(
            copy.webCrossAboutFooter,
            textAlign: TextAlign.center,
            style: theme.textTheme.labelSmall?.copyWith(color: colors.textTertiary),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
          child: Semantics(
            link: true,
            child: GestureDetector(
              // MIIT's App filing notice (第八条): the ICP number must be shown
              // prominently and tap-linked to the filing system for public lookup.
              onTap: () => unawaited(openWebCrossExternalLink(context, ref, _icpFilingUrl)),
              child: Text(
                _icpFiling,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelSmall?.copyWith(color: colors.textTertiary),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _externalLink(
    BuildContext context,
    WidgetRef ref,
    String title,
    Uri url, {
    String? subtitle,
    SettingSpot? spot,
  }) => Semantics(
    link: true,
    child: SettingsTile(
      spot: spot,
      title: title,
      subtitle: subtitle,
      trailing: Icon(AppIcons.openExternal, size: 18, color: Theme.of(context).colorScheme.onSurfaceVariant),
      onTap: () => unawaited(openWebCrossExternalLink(context, ref, url)),
    ),
  );
}

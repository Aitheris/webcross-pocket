import 'package:flutter/material.dart';

import '../../../l10n/l10n.dart';
import '../../../ui/common/list_page_row.dart';
import '../../../ui/shell/page_frame.dart';
import '../../../ui/theme/app_icons.dart';
import '../workspace/workspace.dart';

class WebCrossBrowserSearchPage extends StatelessWidget {
  const WebCrossBrowserSearchPage({super.key});

  @override
  Widget build(BuildContext context) {
    final copy = context.l10n;
    return AppPage.list(
      title: copy.engineSearchTitle,
      subtitle: Text(copy.webCrossBrowserSearchGuide),
      children: [
        ListPageCard(
          children: [
            ListPageRow(
              icon: AppIcons.browser,
              title: copy.webCrossBrowser,
              subtitle: copy.webCrossBrowserSearchOpenHint,
              onTap: () => openWebCrossWorkspace(context, WebCrossDestination.browser),
            ),
          ],
        ),
      ],
    );
  }
}

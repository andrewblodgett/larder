/// What Larder shows before you follow any blog: what it is for, and the ways
/// to begin.
library;

import 'package:cosmic_kit/cosmic_kit.dart';
import 'package:flutter/widgets.dart';

import 'app_state.dart';
import 'opml_import.dart';
import 'subscribe_field.dart';

class EmptyPage extends StatelessWidget {
  const EmptyPage({super.key, required this.app});

  final AppState app;

  /// The outcome goes under the bar, since this page is gone once there is a
  /// blog to show.
  Future<void> _import() async {
    final outcome = await importOpml(app.library);
    if (outcome != null) app.subscribeNote.value = SubscribeNote(outcome);
  }

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final small = look.type.small;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: small.fontSize! * 30),
          child: ValueListenableBuilder(
            valueListenable: app.library.importing,
            builder: (context, importing, _) => Column(
              children: [
                Text('Larder', style: look.type.pageTitle),
                const SizedBox(height: 12),
                Text(
                  'Follow some blogs, and their posts show up here. As you read, Larder learns '
                  'which ones to put first.',
                  textAlign: TextAlign.center,
                  style: small,
                ),
                const SizedBox(height: 28),
                if (importing != null)
                  Text(importProgress(importing), style: small)
                else ...[
                  TextLink('Subscribe to a blog   Ctrl+L', onTap: app.openSubscribe),
                  const SizedBox(height: 4),
                  Text(
                    'Paste the address of any page of it. Larder finds the feed.',
                    textAlign: TextAlign.center,
                    style: small.copyWith(color: look.colors.faint),
                  ),
                  const SizedBox(height: 18),
                  TextLink('Bring your blogs from another reader', onTap: _import),
                  const SizedBox(height: 4),
                  Text(
                    'Export them there as an OPML file, and choose it here.',
                    textAlign: TextAlign.center,
                    style: small.copyWith(color: look.colors.faint),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

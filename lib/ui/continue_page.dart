/// Continue: posts you started and stopped partway through, with about how
/// long is left (opening one picks up where you stopped), and posts you saved
/// for later (Ctrl+S or "Save" in the reader).
///
/// A started post leaves when you read it to the end, save it (it moves to
/// Saved), or two months pass. A saved post stays until you unsave it.
library;

import 'package:flutter/widgets.dart';

import 'app_state.dart';
import 'column.dart';
import 'look.dart';
import 'post_row.dart';
import 'typography.dart';

class ContinuePage extends StatelessWidget {
  const ContinuePage({super.key, required this.app});

  final AppState app;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app.library,
    builder: (context, _) {
      final library = app.library;
      final look = Look.of(context);
      if (library.started.isEmpty && library.saved.isEmpty) {
        return Center(
          child: Text(
            'Posts you stop partway through, and posts you save (Ctrl+S while reading), '
            'wait here.',
            style: look.type.caption,
          ),
        );
      }
      Widget header(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: CapsText(text, style: look.type.caps.copyWith(color: look.colors.detail)),
      );
      return ColumnPage(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (library.started.isNotEmpty) ...[
              header('Started'),
              for (final (:post, :depth) in library.started)
                PostRow(
                  post: post,
                  from: post.blogTitle,
                  minutes: library.minutesLeft(post, depth),
                  minutesLabel: 'min left',
                  onOpen: () => app.openPost(post),
                  onOpenBehind: () => app.openPost(post, inBackground: true),
                ),
              const SizedBox(height: 30),
            ],
            if (library.saved.isNotEmpty) ...[
              header('Saved'),
              for (final post in library.saved)
                PostRow(
                  post: post,
                  from: post.blogTitle,
                  minutes: library.readTime.minutes(post),
                  onOpen: () => app.openPost(post),
                  onOpenBehind: () => app.openPost(post, inBackground: true),
                ),
            ],
          ],
        ),
      );
    },
  );
}

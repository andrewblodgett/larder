/// Picks: the best unread posts of the last month from every blog, Quiet ones
/// included, at most two from one blog (PLAN.md §5). The ranker draws its
/// weights afresh for each visit, so posts it is unsure of get their turn
/// rather than the same dozen showing every time. Hidden until the ranker has
/// enough to go on.
library;

import 'package:flutter/widgets.dart';

import 'app_state.dart';
import 'column.dart';
import 'look.dart';
import 'post_row.dart';

class PicksPage extends StatelessWidget {
  const PicksPage({super.key, required this.app});

  final AppState app;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app.library,
    builder: (context, _) {
      final picks = app.library.picks;
      if (picks.isEmpty) {
        final look = Look.of(context);
        return Center(child: Text('Nothing unread from the last month.', style: look.type.caption));
      }
      return ColumnPage.list(
        itemCount: picks.length,
        itemBuilder: (context, index) {
          final post = picks[index];
          return PostRow(
            post: post,
            from: post.blogTitle,
            minutes: app.library.readTime.minutes(post),
            onOpen: () => app.openPost(post),
          );
        },
      );
    },
  );
}

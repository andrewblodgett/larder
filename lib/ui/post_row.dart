/// A post in a list (Home, a blog's page): its title, about how long it will
/// take you to read, and how long ago it was posted. A post you have opened is
/// dimmed slightly and stays where it is.
library;

import 'package:flutter/widgets.dart';

import '../core/dates.dart';
import '../core/store.dart';
import 'look.dart';
import 'widgets.dart';

class PostRow extends StatelessWidget {
  const PostRow({super.key, required this.post, required this.minutes, required this.onOpen});

  final Post post;

  /// The read time estimate, in whole minutes.
  final int minutes;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Clickable(
      onTap: onOpen,
      builder: (context, hovered, focused) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(
              child: Text(
                post.title,
                style: look.type.title.copyWith(
                  color: post.read ? look.colors.detail : look.colors.ink,
                  decoration: hovered || focused ? TextDecoration.underline : null,
                  decorationColor: look.colors.detail,
                ),
              ),
            ),
            const SizedBox(width: 20),
            Text(
              '$minutes min   ${ago(post.published)}',
              style: look.type.caption.copyWith(color: look.colors.faint),
            ),
          ],
        ),
      ),
    );
  }
}

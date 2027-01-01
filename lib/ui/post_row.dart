/// A post in a list (Home, Blogs, a blog's page): its title, and under it how
/// long ago it was posted and whether it is paywalled (on Home also the blog
/// it is from and why it is there, on a blog's page what the ranker expects of
/// it); at the right edge, about how long it will
/// take you to read. The two times are kept apart so neither reads as the
/// other. A post you have opened is dimmed slightly and stays where it is.
///
/// A click opens the post in a tab and shows it; a middle click or Ctrl+click
/// opens it in a tab behind, to read later.
library;

import 'package:cosmic_kit/cosmic_kit.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../core/dates.dart';
import '../core/store.dart';

class PostRow extends StatelessWidget {
  const PostRow({
    super.key,
    required this.post,
    required this.minutes,
    required this.onOpen,
    required this.onOpenBehind,
    this.from,
    this.reason,
    this.note,
    this.minutesLabel = 'min read',
    this.trailing,
  });

  final Post post;

  /// The blog's name, where the list mixes blogs.
  final String? from;

  /// Why the post is in the list, in a few words, where the list chose it.
  final String? reason;

  /// A faint line under the title (the predicted stars and why).
  final String? note;

  /// What follows [minutes]: "min read", or on Continue "min left".
  final String minutesLabel;

  /// Goes after the minutes, at the right edge.
  final Widget? trailing;

  /// The read time estimate, in whole minutes.
  final int minutes;
  final VoidCallback onOpen;
  final VoidCallback onOpenBehind;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    return Clickable(
      onTap: () => HardwareKeyboard.instance.isControlPressed ? onOpenBehind() : onOpen(),
      onMiddleClick: onOpenBehind,
      builder: (context, hovered, focused) => Padding(
        padding: EdgeInsets.symmetric(
          vertical: switch (look.density) {
            Density.compact => 2,
            Density.standard => 5,
            Density.spacious => 10,
          },
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    post.title,
                    style: look.type.itemTitle.copyWith(
                      color: post.read ? look.colors.detail : look.colors.ink,
                      decoration: hovered || focused ? TextDecoration.underline : null,
                      decorationColor: look.colors.detail,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      [
                        ?from,
                        ago(post.published),
                        if (post.paywalled) 'paywalled',
                        ?reason,
                      ].join('  ·  '),
                      style: look.type.small,
                    ),
                  ),
                  if (note case final note?)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(note, style: look.type.small),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 20),
            Text('$minutes $minutesLabel', style: look.type.small),
            if (trailing case final trailing?) ...[const SizedBox(width: 8), trailing],
          ],
        ),
      ),
    );
  }
}

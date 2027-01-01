/// How often a blog posts, worked out the same way for the blogs you follow
/// (Store.postsPerWeek) and for those Larder finds (suggestions.dart), as the
/// two are compared.
library;

import 'dart:math' as math;

/// How many of a blog's newest posts its rate is taken from, so that it is the
/// rate now and not that of ten years ago.
const postsForRate = 30;

/// Posts a week, for a blog whose newest [posts] go back to [oldest].
double postingRate(int posts, {required DateTime oldest, required DateTime now}) {
  // A blog's first posts may all be from today.
  final days = math.max(1, now.difference(oldest).inMinutes / Duration.minutesPerDay);
  return 7 * posts / days;
}

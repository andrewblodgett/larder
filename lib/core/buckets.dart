/// The Blogs page's groups: blogs by how much of them you read (PLAN.md §4).
///
/// How much is the share of a blog's posts from the last 90 days that you
/// opened. A long window makes the groups change slowly, as the plan asks. The
/// share is smoothed toward 1 in 4 (the mean of a Beta(1, 3) prior), so a blog
/// with one post that you opened is not yet one you "read most".
library;

enum ReadingBucket {
  fresh('New'),
  most('Read most'),
  sometimes('Read sometimes'),
  rarely('Rarely read'),
  silent('Not posting lately');

  const ReadingBucket(this.title);
  final String title;
}

/// How far back the share is counted.
const bucketWindow = Duration(days: 90);

/// How long a blog is "new" after you follow it: too soon to say.
const _newFor = Duration(days: 30);

ReadingBucket bucketOf({
  required int published,
  required int opened,
  required DateTime followed,
  required DateTime now,
}) {
  if (now.difference(followed) < _newFor) return ReadingBucket.fresh;
  if (published == 0) return ReadingBucket.silent;
  final share = (opened + 1) / (published + 4);
  if (share >= 0.5) return ReadingBucket.most;
  if (share >= 0.15) return ReadingBucket.sometimes;
  return ReadingBucket.rarely;
}

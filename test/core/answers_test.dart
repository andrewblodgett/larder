import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/answers.dart';

/// Two topics that have nothing to do with each other.
final _cats = Float32List.fromList([1, 0]), _bonds = Float32List.fromList([0, 1]);

BlogSigns _blog({
  double expected = 0.6,
  double postsPerWeek = 1,
  double support = 0.8,
  Float32List? topic,
}) => BlogSigns(expected: expected, postsPerWeek: postsPerWeek, support: support, topic: topic);

AnswerModel _after(List<Answer> answers) =>
    AnswerModel.fit(answers, topicScores: (topic) => topic.toList());

Answer _no(BlogSigns blog) => (blog: blog, subscribed: false);
Answer _yes(BlogSigns blog) => (blog: blog, subscribed: true);

/// How many times likelier [answers] make it that you subscribe to [blog].
double _change(List<Answer> answers, BlogSigns blog) =>
    _after(answers).oddsOf(blog) / claimOf(blog);

void main() {
  test('before any answers, the odds are the claim', () {
    final blog = _blog(topic: _cats);
    expect(AnswerModel.none.oddsOf(blog), claimOf(blog));
    expect(_after([]).oddsOf(blog), claimOf(blog));
  });

  test('a claim grows with what is expected and who vouches, and falls with posting often', () {
    expect(claimOf(_blog(expected: 0.9)), greaterThan(claimOf(_blog())));
    expect(claimOf(_blog(support: 2)), greaterThan(claimOf(_blog())));
    expect(claimOf(_blog(postsPerWeek: 50)), lessThan(claimOf(_blog())));
    expect(claimOf(_blog(expected: 0)), greaterThan(0), reason: 'the rest still decides');
  });

  test('turning a blog down takes about a third off one just like it, and less off others', () {
    final cats = _blog(topic: _cats);
    final answers = [_no(cats)];
    final (like, unlike) = (_change(answers, cats), _change(answers, _blog(topic: _bonds)));
    expect(like, closeTo(0.65, 0.01));
    expect(unlike, inExclusiveRange(like, 1));
    expect(_change(List.filled(4, _no(cats)), cats), lessThan(like), reason: 'it adds up');
  });

  test('subscribing to one raises those like it the most', () {
    final answers = [_yes(_blog(topic: _cats))];
    final (like, unlike) = (
      _change(answers, _blog(topic: _cats)),
      _change(answers, _blog(topic: _bonds)),
    );
    expect(unlike, greaterThan(1));
    expect(like, greaterThan(unlike));
  });

  test('a blog whose topic is unknown still learns from the rest', () {
    expect(_change([_yes(_blog(topic: _cats))], _blog()), greaterThan(1));
    expect(_change([_yes(_blog())], _blog(topic: _cats)), greaterThan(1));
  });

  test('it learns how far to trust links: if they mislead you, they count for less', () {
    final vouchedFor = _blog(support: 3), barelyLinked = _blog(support: 0.5);
    double ratio(List<Answer> answers) {
      final model = _after(answers);
      return model.oddsOf(vouchedFor) / model.oddsOf(barelyLinked);
    }

    final before = ratio([]);
    final after = ratio([
      for (var i = 0; i < 6; i++) ...[_no(vouchedFor), _yes(barelyLinked)],
    ]);
    expect(before, greaterThan(2));
    expect(after, lessThan(before * 0.7));
  });

  test('the fit is the most likely one: no nearby odds explain the answers better', () {
    // With one answer and one blog, the log-odds f maximize
    // log chance(answer | f) − (f − prior)² / 2k, which a fine search can find.
    final blog = _blog(topic: _cats);
    final prior = math.log(claimOf(blog));
    final logs = [0.6, math.pow(2, -0.25), 1 - math.pow(0.5, 0.8)].map(math.log);
    final k = 1 + 0.25 * logs.fold(0.0, (sum, x) => sum + x * x) + 2.25;
    double score(double f) => f - math.log(1 + math.exp(f)) - (f - prior) * (f - prior) / (2 * k);
    final searched = [for (var f = prior - 6; f < prior + 6; f += 0.001) f]
        .reduce((a, b) => score(b) > score(a) ? b : a);
    expect(math.log(_after([_yes(blog)]).oddsOf(blog)), closeTo(searched, 0.002));
  });

  test('a hundred answers of every kind fit without trouble', () {
    final random = math.Random(1);
    final answers = <Answer>[
      for (var i = 0; i < answersUsed; i++)
        (
          blog: _blog(
            expected: random.nextDouble(),
            postsPerWeek: 300 * random.nextDouble(),
            support: 0.5 + 3 * random.nextDouble(),
            topic: Float32List.fromList([random.nextDouble() - 0.5, random.nextDouble() - 0.5]),
          ),
          subscribed: i.isEven,
        ),
    ];
    final watch = Stopwatch()..start();
    final odds = _after(answers).oddsOf(_blog(topic: _cats));
    expect(odds.isFinite && odds > 0, isTrue);
    expect(watch.elapsedMilliseconds, lessThan(1000), reason: 'it runs between frames');
    printOnFailure('${watch.elapsedMilliseconds} ms');
  });
}

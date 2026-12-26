// The reader's promise (PLAN.md §7): pictures, links and footnotes work out of
// the box. Each fixture in test/fixtures is a post marked up the way one
// publishing tool does it; every fixture must pass the general checks, and
// each has checks of its own for what makes it tricky.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/document.dart';
import 'package:larder/core/from_html.dart';

/// A fixture's HTML and the post address on its first line.
(String, Uri) fixture(String name) {
  final text = File('test/fixtures/$name.html').readAsStringSync();
  final url = RegExp(r'<!-- url: (\S+) -->').firstMatch(text)![1]!;
  return (text, Uri.parse(url));
}

Document load(String name) {
  final (text, url) = fixture(name);
  return documentFromHtml(text, url);
}

/// All the text a block shows, footnote labels included, for checks.
String textOf(Iterable<Block> blocks) => blocks.map(_blockText).join('\n');

String _blockText(Block block) => switch (block) {
  Paragraph(:final inlines) || Heading(:final inlines) => _inlineText(inlines),
  Quote(:final blocks) => textOf(blocks),
  ListBlock(:final items) => items.map(textOf).join('\n'),
  CodeBlock(:final text) => text,
  Figure(:final caption) => '[picture] ${_inlineText(caption)}',
  MathBlock(:final tex) => '[math $tex]',
  TableBlock(:final rows) =>
    rows.map((r) => r.cells.map((c) => textOf(c.blocks)).join(' | ')).join('\n'),
  Details(:final summary, :final blocks) => '${_inlineText(summary)}\n${textOf(blocks)}',
  Embed(:final kind, :final url) => '[$kind $url]',
  Rule() => '---',
};

String _inlineText(List<Inline> inlines) => inlines
    .map(
      (i) => switch (i) {
        TextRun(:final text) => text,
        FootnoteRef(:final label) => '[^$label]',
        MathInline(:final tex) => '[math $tex]',
        PictureInline() => '[picture]',
        LineBreak() => '\n',
      },
    )
    .join();

const fixtures = ['substack', 'kramdown', 'wordpress', 'mathjax', 'tables', 'plain'];

void main() {
  group('every fixture', () {
    for (final name in fixtures) {
      group(name, () {
        final document = load(name);

        test('every picture resolves to a web address', () {
          for (final picture in document.pictures) {
            expect(picture.url.scheme, anyOf('http', 'https'), reason: '${picture.url}');
            expect(picture.url.host, isNotEmpty);
          }
        });

        test('every link resolves', () {
          for (final link in document.links) {
            expect(link.scheme, anyOf('http', 'https', 'mailto'), reason: '$link');
          }
        });

        test('every footnote reference finds a footnote with something in it', () {
          for (final ref in document.footnoteRefs) {
            final note = document.footnotes[ref.id];
            expect(note, isNotNull, reason: 'reference ${ref.label} → #${ref.id}');
            expect(textOf(note!.blocks).trim(), isNotEmpty);
            expect(textOf(note.blocks), isNot(contains('↩')));
          }
        });

        test('every link inside the post has somewhere to go', () {
          for (final link in _anchorLinks(document)) {
            expect(
              document.anchors.containsKey(link) || document.footnotes.containsKey(link),
              isTrue,
              reason: '#$link',
            );
          }
        });

        test('no arrow links back from footnotes remain in the text', () {
          expect(textOf(document.blocks), isNot(contains('↩')));
        });

        test('nothing from the page around the post leaks in', () {
          final text = textOf(document.blocks);
          expect(text, isNot(contains('Subscribe')));
          expect(text, isNot(contains('Share on')));
        });
      });
    }
  });

  group('Substack', () {
    final document = load('substack');

    test('a picture in its wrappers is one figure, at the right size, with its caption', () {
      final figure = document.blocks.whereType<Figure>().single;
      expect(figure.picture.url.toString(), contains('w_1456'));
      expect(figure.picture.url.toString(), contains('f_webp'));
      expect(figure.picture.alt, 'A diagram of the liver');
      expect(figure.picture.aspectRatio, closeTo(1456 / 816, 1e-9));
      expect(figure.picture.link, isNull, reason: 'its link is only a bigger copy');
      expect(_inlineText(figure.caption), 'The liver, doing fine.');
    });

    test('footnotes, including one of two paragraphs', () {
      expect(document.footnoteRefs.map((r) => r.label), ['1', '2']);
      final second = document.footnotes[document.footnoteRefs.last.id]!;
      expect(second.blocks, hasLength(2));
      expect(textOf(second.blocks), contains('ligaments'));
      expect(
        textOf(document.footnotes['footnote-1']!.blocks),
        'It regrows. Try that with a kidney.',
      );
    });

    test('equations stored as data are math', () {
      expect(
        document.blocks.whereType<MathBlock>().single.tex,
        r'\sqrt{25 \times 80000} \approx 1414',
      );
    });
  });

  group('kramdown (Jekyll)', () {
    final document = load('kramdown');

    test('footnotes, without their back links', () {
      expect(document.footnoteRefs.map((r) => r.label), ['1', '2']);
      expect(textOf(document.footnotes['fn:1']!.blocks), 'It’s not clear why this doesn’t exist.');
    });

    test('math inside a footnote', () {
      final note = document.footnotes['fn:2']!.blocks.single as Paragraph;
      expect(
        note.inlines.whereType<MathInline>().single.tex,
        r'\sqrt{25 \times 80000} \approx 1414',
      );
    });

    test('a relative picture resolves against the post', () {
      expect(
        document.pictures.single.url,
        Uri.parse('https://dynomight.example/img/feed-readers/traditional.png'),
      );
    });

    test('a link to a heading scrolls; a link to another post does not', () {
      final links = document.blocks
          .whereType<Paragraph>()
          .expand((p) => p.inlines)
          .whereType<TextRun>()
          .map((r) => r.link)
          .whereType<Link>()
          .toList();
      expect(links.first.anchor, 'the-central-tension');
      expect(links.last.anchor, isNull);
      expect(links.last.url, Uri.parse('https://dynomight.example/ranking/'));
      final heading = document.blocks.indexWhere((b) => b is Heading);
      expect(document.anchors['the-central-tension'], heading);
    });

    test('a quote in a list, and a list in that', () {
      final list = document.blocks.whereType<ListBlock>().first;
      expect(list.ordered, isTrue);
      final quote = list.items[1].whereType<Quote>().single;
      expect(quote.blocks.whereType<ListBlock>(), hasLength(1));
    });

    test('expandy boxes', () {
      final details = document.blocks.whereType<Details>().single;
      expect(_inlineText(details.summary), 'Click to expand');
      expect(textOf(details.blocks), 'Hidden details.');
    });
  });

  group('WordPress', () {
    final document = load('wordpress');

    test('a lazy-loaded picture is found once, not twice', () {
      final pictures = document.pictures.toList();
      expect(pictures, hasLength(1));
      expect(
        pictures.single.url,
        Uri.parse('https://gardenblog.example/wp-content/uploads/2026/12/apple-1024x683.jpg'),
      );
    });

    test('easy-footnotes', () {
      final ref = document.footnoteRefs.single;
      expect(ref.label, '1');
      expect(textOf(document.footnotes[ref.id]!.blocks), 'Not all trees, but most fruit trees.');
    });

    test('superscript that is not a footnote stays superscript', () {
      final runs = document.blocks
          .whereType<Paragraph>()
          .expand((p) => p.inlines)
          .whereType<TextRun>();
      expect(runs.where((r) => r.has(Marks.superscript)).single.text, 'superscript');
      expect(runs.where((r) => r.has(Marks.subscript)).single.text, '2');
    });

    test('a video becomes a link to it', () {
      final embed = document.blocks.whereType<Embed>().single;
      expect(embed.kind, 'Video');
      expect(embed.url.host, 'www.youtube.com');
    });
  });

  group('math', () {
    final document = load('mathjax');

    test('MathJax scripts and KaTeX, inline and display', () {
      final first = document.blocks.first as Paragraph;
      expect(first.inlines.whereType<MathInline>().map((m) => m.tex), ['T_k', 'A']);
      expect(document.blocks.whereType<MathBlock>().map((m) => m.tex), [
        r'\beta_{j+1} v_{j+1} = A v_j - \alpha_j v_j - \beta_j v_{j-1}',
        r'\|x\|_2 = 1',
        r'\lambda_{\max}(T_k) \le \lambda_{\max}(A)',
      ]);
    });

    test('a dollar sign is money, and code is left alone', () {
      expect(textOf(document.blocks), contains(r'It costs $5 a month'));
      final code = document.blocks.whereType<CodeBlock>().single;
      expect(code.text, contains(r'# \( not math \)'));
      expect(code.text, startsWith('for j in range(k):\n    w = A @ v[j]'));
      final inline = (document.blocks.last as Paragraph).inlines.whereType<TextRun>().firstWhere(
        (r) => r.has(Marks.code),
      );
      expect(inline.text, 'a  b', reason: 'spaces in code are kept');
    });
  });

  group('MathML', () {
    String tex(String mathMl) {
      final document = documentFromHtml(
        '<p>x <math>$mathMl</math></p>',
        Uri.parse('https://b.example'),
      );
      return ((document.blocks.single as Paragraph).inlines.last as MathInline).tex;
    }

    test('a matrix keeps its rows and columns', () {
      const row = '<mtr><mtd><mn>1</mn></mtd><mtd><mn>2</mn></mtd></mtr>';
      expect(tex('<mtable>$row$row</mtable>'), r'\begin{matrix}1 & 2 \\ 1 & 2\end{matrix}');
    });

    test('hats, function names, brackets and text come out as TeX has them', () {
      expect(tex('<mover><mi>x</mi><mo>^</mo></mover>'), r'\hat{x}');
      expect(tex('<mi>sin</mi>'), r'\operatorname{sin}');
      expect(tex('<mfenced><mi>a</mi><mi>b</mi></mfenced>'), '(a,b)');
      expect(tex('<mtext>50% off</mtext>'), r'\text{50\% off}');
    });
  });

  group('tables', () {
    final document = load('tables');

    test('header, cells holding lists and pictures, merged cells, caption', () {
      final table = document.blocks.whereType<TableBlock>().first;
      expect(table.rows, hasLength(4));
      expect(table.rows.first.cells.every((c) => c.header), isTrue);
      expect(table.columnCount, 3);
      expect(table.rows[2].cells[2].blocks.single, isA<ListBlock>());
      expect(table.rows[3].cells.first.span, 2);
      expect(_inlineText(table.caption), 'Survey results');
      expect(document.pictures.first.url, Uri.parse('https://data.example/blog/chart.svg'));
    });

    test('a table in a figure keeps the figure caption', () {
      final table = document.blocks.whereType<TableBlock>().last;
      expect(_inlineText(table.caption), 'A table in a figure');
    });

    test('protocol-relative and 2x pictures, among words', () {
      final paragraph = document.blocks.whereType<Paragraph>().last;
      final picture = paragraph.inlines.whereType<PictureInline>().single.picture;
      expect(picture.url, Uri.parse('https://cdn.data.example/a@2x.png'));
    });

    test('an empty paragraph is dropped', () {
      expect(
        document.blocks.whereType<Paragraph>().where((p) => _inlineText(p.inlines).trim().isEmpty),
        isEmpty,
      );
    });
  });

  group('hand-written', () {
    final document = load('plain');

    test('whitespace collapses as a browser would', () {
      expect(textOf([document.blocks.first]), startsWith('Plain essay with odd whitespace'));
    });

    test('a footnote that is a plain paragraph, its label without brackets', () {
      final ref = document.footnoteRefs.single;
      expect(ref.label, '1');
      final note = textOf(document.footnotes[ref.id]!.blocks);
      expect(note, contains('plain paragraph'));
      expect(note, isNot(contains('Target paragraph')), reason: 'only the note, not the post');
    });

    test('a link in a footnote to a section named "references" is kept', () {
      final document = documentFromHtml(
        '<p>Claim.<sup><a href="#fn1" id="fnref1">1</a></sup></p>'
        '<ol><li id="fn1">See <a href="#references">the references</a>. '
        '<a href="#fnref1">↩</a></li></ol>'
        '<h2 id="references">References</h2>',
        Uri.parse('https://example.com/post'),
      );
      final note = textOf(document.footnotes['fn1']!.blocks);
      expect(note, contains('See the references.'));
      expect(note, isNot(contains('↩')));
    });

    test('a comment before the one wrapper does not stop unwrapping', () {
      final document = documentFromHtml(
        '<!-- generated --><div><h2 id="a">A</h2><p>One.</p><h2 id="b">B</h2><p>Two.</p></div>',
        Uri.parse('https://example.com/post'),
      );
      expect(document.blocks, hasLength(4));
      expect(document.anchors['b'], 2);
    });
  });

  group('a picture on a line of its own', () {
    final url = Uri.parse('https://comic.example/comic/hook');

    test('is a figure, even with words after it in the same link (SMBC)', () {
      final document = documentFromHtml(
        '<a href="https://comic.example/comic/hook"><img src="/comics/hook.png" />'
        '<br /><br />Hovertext:<br/>The monster is appalled.</a><br /><br />Today\'s News:<br />',
        url,
      );
      final blocks = document.blocks;
      expect(blocks.first, isA<Figure>());
      expect((blocks.first as Figure).picture.url.path, '/comics/hook.png');
      expect(blocks.skip(1).whereType<Figure>(), isEmpty);
      expect(blocks.whereType<Paragraph>(), isNotEmpty, reason: 'the hovertext stays as text');
    });

    test("shows its title, xkcd's hovertext, as its caption", () {
      final document = documentFromHtml(
        '<img src="https://imgs.xkcd.com/comics/sky.png" title="It turns out the sky is '
        'just very far away." alt="Sky" />',
        url,
      );
      final figure = document.blocks.single as Figure;
      expect(textOf([Paragraph(figure.caption)]), 'It turns out the sky is just very far away.');
    });

    test('as a whole post, shows its title even where the description repeats it', () {
      // As xkcd's feed has it.
      const joke = 'Finally, we can add a third slit to all our tiny experiments.';
      final document = documentFromHtml(
        '<img src="https://imgs.xkcd.com/comics/slit.png" title="$joke" alt="$joke" />',
        url,
      );
      final figure = document.blocks.single as Figure;
      expect(textOf([Paragraph(figure.caption)]), joke);
    });

    test('in a longer post, a title that repeats the description is not a caption', () {
      final document = documentFromHtml(
        '<p>Look up.</p><p><img src="/sky.png" title="Sky" alt="Sky"></p>',
        url,
      );
      expect((document.blocks.last as Figure).caption, isEmpty);
    });

    test('a title that is a file name is not a caption', () {
      final document = documentFromHtml(
        '<img src="/sky.png" title="sky_final.png" alt="Sky">',
        url,
      );
      expect((document.blocks.single as Figure).caption, isEmpty);
    });

    test('stays among the words when its page says it is icon-sized', () {
      final document = documentFromHtml(
        '<p>Words<br><img src="/star.png" width="20" height="20"><br>more words</p>',
        url,
      );
      expect(document.blocks.single, isA<Paragraph>());
    });

    test('mid-sentence, stays among the words', () {
      final document = documentFromHtml('<p>A <img src="/x.gif"> in a sentence.</p>', url);
      expect(document.blocks.single, isA<Paragraph>());
    });
  });

  group('markup browsers forgive', () {
    final url = Uri.parse('https://b.example/p');
    List<Block> blocksOf(String html) => documentFromHtml(html, url).blocks;

    test('an address with escapes that are not UTF-8 does not lose the post', () {
      expect(textOf(blocksOf('<p>See <a href="#caf%E9">below</a>.</p>')), 'See below.');
    });

    test('a list straight inside a list belongs to the item before it', () {
      final list = blocksOf('<ul><li>a</li><ul><li>b</li></ul><li>c</li></ul>').single as ListBlock;
      expect(list.items.map(textOf), ['a\nb', 'c']);
    });

    test('line breaks in code stay', () {
      expect((blocksOf('<pre>one<br>two</pre>').single as CodeBlock).text, 'one\ntwo');
    });

    test('a link or bold around whole paragraphs reaches the text in them', () {
      final [heading as Heading, bold as Paragraph] = blocksOf(
        '<a href="https://c.example/"><h3>Title</h3></a><strong><p>Loud</p></strong>',
      );
      expect((heading.inlines.single as TextRun).link!.url, Uri.parse('https://c.example/'));
      expect((bold.inlines.single as TextRun).has(Marks.bold), isTrue);
    });

    test('each picture of a gallery keeps its own caption', () {
      const items =
          '<li><figure><img src="1.jpg"><figcaption>one</figcaption></figure></li>'
          '<li><figure><img src="2.jpg"></figure></li>';
      final blocks = blocksOf(
        '<figure><ul>$items</ul><figcaption>The whole.</figcaption></figure>',
      );
      expect(textOf(blocks), '[picture] one\n[picture] \nThe whole.');
    });

    test('a cell covering rows below keeps the columns in line', () {
      final table =
          blocksOf('<table><tr><td rowspan="2">a</td><td>b</td></tr><tr><td>c</td></tr></table>')
                  .single
              as TableBlock;
      expect(textOf([table]), 'a | b\n | c');
    });
  });

  group('srcset', () {
    test('URLs with commas in them', () {
      final candidates = parseSrcset(
        'https://cdn/x/w_424,c_limit/a.png 424w, https://cdn/x/w_848,c_limit/a.png 848w',
      );
      expect(candidates.map((c) => c.url), [
        'https://cdn/x/w_424,c_limit/a.png',
        'https://cdn/x/w_848,c_limit/a.png',
      ]);
      expect(candidates.map((c) => c.width), [424, 848]);
    });

    test('the smallest that is big enough, else the biggest', () {
      final candidates = parseSrcset('s.png 300w, m.png 1500w, l.png 3000w');
      expect(chooseFromSrcset(candidates, 1400), 'm.png');
      expect(chooseFromSrcset(candidates, 4000), 'l.png');
    });
  });

  group('math written into the text', () {
    String shown(String html) =>
        textOf(documentFromHtml(html, Uri.parse('https://blog.example/post')).blocks);

    test("WordPress's \$latex shortcode, with its image options dropped", () {
      expect(
        shown(r'<p>something like $latex 2^{\sqrt{n}}$, which is called subexponential.</p>'),
        r'something like [math 2^{\sqrt{n}}], which is called subexponential.',
      );
      expect(shown(r'<p>Take $latex x^2&amp;s=2&amp;bg=ffffff$ now.</p>'), 'Take [math x^2] now.');
    });

    test("WordPress.com's picture of a formula becomes the formula", () {
      expect(
        shown(
          '<p>about <img class="latex" alt="1.307^n" '
          'src="https://s0.wp.com/latex.php?latex=1.307%5En&amp;bg=ffffff"> steps</p>',
        ),
        'about [math 1.307^n] steps',
      );
    });

    test('other servers\' pictures of formulas become formulas too', () {
      // QuickLaTeX, a WordPress plugin.
      expect(
        shown(
          '<p>about <img class="ql-img-inline-formula quicklatex-auto-format" '
          'alt="&#49;&#48;^&#123;&#49;&#51;&#125;" src="https://x.example/ql-cache/q.png"> FLOP</p>',
        ),
        'about [math 10^{13}] FLOP',
      );
      // Wikipedia.
      expect(
        shown(
          r'<p>so <img class="mwe-math-fallback-image-inline" alt="{\displaystyle x^{2}}" '
          'src="https://wikimedia.org/api/rest_v1/media/math/render/svg/abc"> holds</p>',
        ),
        r'so [math {\displaystyle x^{2}}] holds',
      );
      // CodeCogs, with the TeX in the address and its picture settings dropped.
      expect(
        shown(
          r'<p>so <img src="https://latex.codecogs.com/svg.image?\dpi{110}\bg_white%2010^{15}"> '
          'holds</p>',
        ),
        'so [math 10^{15}] holds',
      );
    });

    test('a picture that is not a formula stays a picture', () {
      final paragraph =
          documentFromHtml(
                '<p>a <img alt="x^2" src="https://blog.example/chart.png"> chart</p>',
                Uri.parse('https://blog.example/post'),
              ).blocks.single
              as Paragraph;
      expect(paragraph.inlines.whereType<PictureInline>(), hasLength(1));
    });

    test("MathJax's output saved into the page (LessWrong) is typeset from its TeX", () {
      const formula =
          '<span class="math-tex"><span class="mjpage"><span class="mjx-chtml">'
          '<span class="mjx-math" aria-label="10^{13}"><span class="mjx-mrow" aria-hidden="true">'
          '<span class="mjx-msubsup"><span class="mjx-base"><span class="mjx-mn">'
          '<span class="mjx-char MJXc-TeX-main-R">10</span></span></span>'
          '<span class="mjx-sup" style="font-size: 70.7%; vertical-align: 0.591em;">'
          '<span class="mjx-mn"><span class="mjx-char MJXc-TeX-main-R">13</span></span></span>'
          '</span></span></span></span></span></span>';
      expect(shown('<p>an estimate of $formula FLOP</p>'), 'an estimate of [math 10^{13}] FLOP');
    });

    test('MathJax 3 is typeset from the MathML it keeps for screen readers', () {
      const formula =
          '<mjx-container class="MathJax" jax="CHTML"><mjx-math aria-hidden="true">'
          '<mjx-mi class="mjx-i"><mjx-c class="mjx-c1D465"></mjx-c></mjx-mi></mjx-math>'
          '<mjx-assistive-mml><math><msup><mi>x</mi><mn>2</mn></msup><mo>+</mo>'
          '<mfrac><mn>1</mn><mi>n</mi></mfrac></math></mjx-assistive-mml></mjx-container>';
      expect(shown('<p>then $formula grows</p>'), r'then [math {x}^{2} + \frac{1}{n}] grows');
    });

    test('a picture of an emoji becomes the emoji', () {
      expect(
        shown('<p>nice <img class="wp-smiley" alt="🙂" src="https://s.w.org/emoji/1f642.png"></p>'),
        'nice 🙂',
      );
    });

    test('a formula inside a link keeps the link', () {
      final paragraph =
          documentFromHtml(
                '<p><a href="https://elsewhere.example/">about <img class="latex" alt="1.307^n" '
                r'src="x.png"></a> and <a href="https://two.example/">\\(n^2\\)</a></p>',
                Uri.parse('https://blog.example/post'),
              ).blocks.single
              as Paragraph;
      expect(
        [for (final math in paragraph.inlines.whereType<MathInline>()) '${math.link?.url}'],
        ['https://elsewhere.example/', 'https://two.example/'],
      );
    });

    test('MathJax inline and display delimiters', () {
      expect(shown(r'<p>where \(a + b\) holds</p>'), 'where [math a + b] holds');
      final display = documentFromHtml(
        r'<p>$$\sum_{i=1}^n i$$</p><p>\[ e^{i\pi} = -1 \]</p>',
        Uri.parse('https://blog.example/post'),
      );
      expect(
        [for (final block in display.blocks) (block as MathBlock).tex],
        [r'\sum_{i=1}^n i', r'e^{i\pi} = -1'],
      );
    });

    test('money and code are left alone', () {
      expect(shown(r'<p>It cost $5 then, and $10 now.</p>'), r'It cost $5 then, and $10 now.');
      expect(
        shown(r'<p>Run <code>echo $latex x$</code> to see.</p>'),
        r'Run echo $latex x$ to see.',
      );
    });
  });
}

/// The anchors of every link that points inside the post.
Iterable<String> _anchorLinks(Document document) sync* {
  Iterable<Inline> inlinesOf(Block block) => switch (block) {
    Paragraph(:final inlines) || Heading(:final inlines) => inlines,
    Quote(:final blocks) || Details(:final blocks) => blocks.expand(inlinesOf),
    ListBlock(:final items) => items.expand((i) => i).expand(inlinesOf),
    _ => const [],
  };
  final all = [...document.blocks, for (final n in document.footnotes.values) ...n.blocks];
  for (final inline in all.expand(inlinesOf)) {
    if (inline case TextRun(link: Link(:final anchor?))) yield anchor;
  }
}

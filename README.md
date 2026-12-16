# Larder

A calm feed reader for the blogs you follow, for Linux. No unread counts, no
endless river of posts: a menu, not an inbox. The design comes from Dynomight's
"Feed readers have colossal screaming design issues"; [PLAN.md](PLAN.md) has the
whole plan, and where things stand.

You subscribe to blogs, see each one's newest posts on Home, and read them in
Larder itself, with pictures, footnotes, tables and math. As you read, Larder
learns what you like and puts it first.

## Installing

```bash
curl -fsSL https://raw.githubusercontent.com/andrewblodgett/larder/main/install.sh | sh
```

That downloads the latest build into `~/.local/share/larder/app` and adds Larder to
your applications. Run the same line to update. Your blogs and posts live in
`~/.local/share/larder/larder.db`, and an update never touches it.

## Using it

Paste the address of any page of a blog into the field at the top right (Ctrl+L
puts you there) and press Enter or click Subscribe: a post, its home page, or its
feed all work. Larder finds the feed itself. To subscribe from your browser, copy
the bookmarklet from Settings into a bookmark; clicking it on any blog hands the
page to Larder. Blogs are checked when the app opens and every half hour after
(Settings can change that); a blog that keeps failing is left alone for longer
each time, and says why on the Blogs page.

When a feed sends only the start of each post, Larder fetches the rest from the
post's page and keeps the whole article, so you never have to leave to finish
one. What a paywall hides cannot be fetched (the site cuts it off for anyone not
signed in): such posts are marked "paywalled" in lists, and end with a note and
a link to the site.

Home shows every blog with its three newest posts. At first the blogs that
posted most recently come first; once you have read a while, the blogs with an
unread post Larder expects you to like do, fading with the post's age. The order
holds still while you look at it: it is set when the app has caught up after
opening, and again when you come back to Home after an hour. A post you have opened is dimmed slightly and stays where it is. Click a
blog's name for its page, with every post it has published.

Every post shows about how long it will take you to read. The estimate starts
from an average reading speed and learns yours from the posts you read to the
end, along with which blogs are slower going and what pictures, tables, math and
code add. At the end of a post you can rate it out of five stars, with halves
(point at the left half of a star for the half); click the rating again to take
it away. Ratings are optional, and teach the ranking.

Larder notes how far you get through each post and how long you spend reading
it (only while the window has focus and you have done something in the last
half minute), and which posts you saw on Home. All of it stays in the database
on your computer.

From that, and from what each post is about, Larder learns what you like. There
is nothing to tune: how much your reading counts next to your ratings, and how
much what a post is about matters, are worked out from your own data, and a new
fit is checked on the last two weeks' posts before it is used. Once it has about
fifty posts to go on, a Picks tab appears: a dozen of the best unread posts of
the last month, at most two from a blog, drawn a little differently each time so
posts it is unsure of get a turn. A blog's page shows the stars it expects for
each unread post, and why ("≈ 2½★ · like “Links for October”, which you
didn't open").

Each blog has a level, set on the Blogs page (point at a blog) or on its page:
Pinned blogs stay at the top of Home, Quiet ones stay off it (unless a post is
one Larder expects you to rate four stars or more), and Normal ones go where the
order puts them. A blog that posts too much can go Quiet instead of
being unsubscribed. The Blogs page groups blogs by how much of each you have read
over the last three months.

The Continue tab keeps the posts you stopped partway through, with the minutes
left, and the posts you saved for later (Ctrl+S, or Save under a post's title),
which stay until you unsave them.

Ctrl+P searches: blogs by name, posts by the words in them, and, with the
search model, posts about what you typed even when they use other words.
Ctrl+Shift+P lists every command with its keys. Settings (top right, or Ctrl+,)
has the theme, frosted glass, text size, spacing and fonts, how often blogs are
checked, where your library is, and a backup button.

| Keys | Does |
|---|---|
| Ctrl+L | go to the subscribe field |
| Ctrl+R | check every blog now |
| Ctrl+1, Ctrl+2, Ctrl+3, Ctrl+4 | Home, Picks, Blogs, Continue |
| Ctrl+P | search |
| Ctrl+Shift+P | every command |
| Ctrl+, | settings |
| Esc | close search or the palette, back from a blog's page |
| F11 | full screen |
| Ctrl+Q | quit |

Click a post to read it. The bar at the top fades while you scroll and comes back
when you move the mouse. Larder remembers where you stopped and opens the post
there next time. Hover a footnote mark to see the note, or click it to keep the note
open; click a picture to see it full-window. Links to posts from blogs you follow
open in Larder, and everything else opens in your browser.

| Keys while reading | Does |
|---|---|
| Space, Page Down / Page Up | a screen down / up |
| j, k, ↓, ↑ | a little down / up |
| Home, End | top, bottom |
| Ctrl+Enter | open the post in your browser |
| Ctrl+S | save the post for later, or unsave it |
| Esc | close a note or picture, then the post |

On a desktop that can blur what is behind a window, such as COSMIC, the
background is frosted glass.

## Developing

You need [Flutter](https://docs.flutter.dev/get-started/install/linux) 3.50 and,
for the Linux build, `clang cmake ninja-build pkg-config libgtk-3-dev libwayland-dev`.

```bash
flutter test
```

```bash
flutter analyze && dart format -l 100 lib test tool
```

```bash
flutter run -d linux
```

To look at the interface with made-up blogs, without touching your own library:

```bash
XDG_DATA_HOME=/tmp/larder-demo dart run tool/seed_demo.dart
```

```bash
XDG_DATA_HOME=/tmp/larder-demo flutter run -d linux
```

The code follows the journal's layout. `lib/core` is plain Dart with no Flutter in
it (feed parsing, discovery, fetching, the SQLite store, refreshing, the
read time model and the ranker), and the
tests exercise it directly, including discovery and refreshing against fake blogs
served on localhost. `lib/platform` talks to the system (the window, where files
go), and `lib/ui` is the interface, built on Flutter's widgets layer without
Material. The Linux runner in `linux/runner`, the window frame, the themes and the
fonts come from the journal.

Larder reads what posts are about with the journal's embedding model,
gte-small. It is not in the repository; this fetches it (pinned, and checked
against its SHA-256) into `build/search-model`, which the Linux build then
installs next to the app:

```bash
dart run tool/build_search_model.dart
```

Without it Larder still ranks, by blog, length and series titles, just not by
topic. The tests use a tiny random model instead, so they need no download.
`tool/benchmark_encoder.dart` and `tool/benchmark_ranker.dart` time the encoder
and a ranker fit (see PLAN.md, §5).

Dependencies are kept few: `sqlite3` (storage), `xml` (feeds), `html` (pages and
post bodies), `flutter_svg` and `flutter_math_fork` (SVG pictures and math in
posts), `crypto` (checking the model download).

## Fonts

Literata, Newsreader and Monaspace Xenon, under the SIL Open Font License; the
licenses are in `assets/fonts/licenses`.

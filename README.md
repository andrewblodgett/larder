# Larder

A calm feed reader for the blogs you follow, for Linux. No unread counts, no
endless river of posts: a menu, not an inbox. The design comes from Dynomight's
"Feed readers have colossal screaming design issues"; [PLAN.md](PLAN.md) has the
whole plan, and where things stand.

It is early. So far you can subscribe to blogs, see each one's newest posts on
Home, and read them in Larder itself, with pictures, footnotes, tables and math.
The ranking that learns what you like comes later.

## Installing

```bash
curl -fsSL https://raw.githubusercontent.com/andrewblodgett/larder/main/install.sh | sh
```

That downloads the latest build into `~/.local/share/larder/app` and adds Larder to
your applications. Run the same line to update. Your blogs and posts live in
`~/.local/share/larder/larder.db`, and an update never touches it.

## Using it

Press Ctrl+L (or click Subscribe) and paste the address of any page of a blog: a
post, its home page, or its feed. Larder finds the feed itself. Blogs are checked
when the app opens and every half hour after; a blog that keeps failing is left
alone for longer each time, and says why on the Blogs page.

Home shows every blog with its three newest posts, the blogs that posted most
recently first. The order holds still while you look at it: it is set when the
app has caught up after opening, and again when you come back to Home after an
hour. A post you have opened is dimmed slightly and stays where it is. Click a
blog's name for its page, with every post it has published.

Every post shows about how long it will take you to read. The estimate starts
from an average reading speed and learns yours from the posts you read to the
end, along with which blogs are slower going and what pictures, tables, math and
code add. At the end of a post you can rate it out of five stars, with halves
(point at the left half of a star for the half); click the rating again to take
it away. Ratings are optional, and teach the ranking that is coming.

Larder notes how far you get through each post and how long you spend reading
it (only while the window has focus and you have done something in the last
half minute), and which posts you saw on Home. All of it stays in the database
on your computer.

Each blog has a level, set on the Blogs page (point at a blog) or on its page:
Pinned blogs stay at the top of Home, Quiet ones stay off it, and Normal ones go
where the order puts them. A blog that posts too much can go Quiet instead of
being unsubscribed. The Blogs page groups blogs by how much of each you have read
over the last three months.

| Keys | Does |
|---|---|
| Ctrl+L | subscribe to a blog |
| Ctrl+R | check every blog now |
| Ctrl+1, Ctrl+2 | Home, Blogs |
| Esc | back from a blog's page |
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
it (feed parsing, discovery, fetching, the SQLite store, refreshing), and the
tests exercise it directly, including discovery and refreshing against fake blogs
served on localhost. `lib/platform` talks to the system (the window, where files
go), and `lib/ui` is the interface, built on Flutter's widgets layer without
Material. The Linux runner in `linux/runner`, the window frame, the themes and the
fonts come from the journal.

`tool/benchmark_encoder.dart` times the embedding model the ranker will use (see
PLAN.md, §5).

Dependencies are kept few: `sqlite3` (storage), `xml` (feeds), `html` (pages and
post bodies).

## Fonts

Literata, Newsreader and Monaspace Xenon, under the SIL Open Font License; the
licenses are in `assets/fonts/licenses`.

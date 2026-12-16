# Larder

A calm feed reader for the blogs you follow, for Linux. No unread counts, no
endless river of posts: a menu, not an inbox. The design comes from Dynomight's
"Feed readers have colossal screaming design issues"; [PLAN.md](PLAN.md) has the
whole plan, and where things stand.

It is early. Milestone 1 (this): subscribe to blogs and see their newest posts in
one plain list. Posts open in your browser until the reader arrives in
milestone 2.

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

| Keys | Does |
|---|---|
| Ctrl+L | subscribe to a blog |
| Ctrl+R | check every blog now |
| Ctrl+1, Ctrl+2 | Posts, Blogs |
| F11 | full screen |
| Ctrl+Q | quit |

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

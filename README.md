# Larder

A calm feed reader for the blogs you follow, for Linux. No unread counts, no
endless river of posts: a menu, not an inbox. The design comes from Dynomight's
"Feed readers have colossal screaming design issues"; [PLAN.md](PLAN.md) has the
whole plan, and where things stand.

You subscribe to blogs, see the posts Larder expects you to like most first on
Home, and read them in Larder itself, in tabs, with pictures, footnotes, tables
and math. As you read, Larder learns what you like.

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
page to Larder. Coming from another reader, export your blogs there as an OPML
file and bring them in from the first page or Settings.

Larder opens as you left it: the same window size, and the same Home for the rest
of the day. The first time you open it on a new day, Home shows what you had not
read until Larder has checked the blogs, then the new day's list, unless you have
started using it; then it holds still, and "Show new posts" appears in the top bar
for when you want them.

Blogs are checked when the app opens and every half hour after
(Settings can change that); a blog that keeps failing is left alone for longer
each time, and says why on the Blogs page. Ctrl+R checks every blog at once, those
included, and gives Home a new list. Being
offline is not held against any of them.

When a feed sends only the start of each post, Larder fetches the rest from the
post's page and keeps the whole article, so you never have to leave to finish
one. What a paywall hides cannot be fetched (the site cuts it off for anyone not
signed in): such posts are marked "paywalled" in lists, and end with a note and
a link to the site.

Some feeds are only links to other people's articles, such as Hacker News's
(`https://hnrss.org/newest?points=300`). In Settings, under Subscriptions, set
that blog's "Posts show" to "the article each links to": each post then shows the article from the
page it links to, with what the feed said (on Hacker News, the points and a
link to the comments) after it. Links to PDFs, videos and other pages without
an article stay links.

Home is one short list a day: twelve posts (Settings can change that) you have not
read from the last two months, the ones Larder expects you to like most first,
fading with a post's age. You can finish it: a post you read stays where it is,
dimmed, and nothing takes its place until the next day, which starts at four in
the morning. Every other post is on Blogs. A post you
keep passing over sinks: each day you see it there and leave it takes 30% off
its claim to a place. Until Larder has enough of your reading to go on, the
newest come first.

Blogs that post rarely get a boost, and news sites are toned down: the more often a
blog posts, the lower its posts go, a daily blog's to about 60% of their claim and a
busy news site's to about a quarter. Each place a blog has on the list also takes 30%
off its other posts, and no more than two in a row come from one blog.

Under each post on Home is why it is there, whichever did most to raise it: "pinned",
"on topics you read", "like a post you read", "you read this blog more than most", "a
length you read", "a series you read", "posts less than most", or, when nothing else did,
"because it's new". "Giving this blog a turn" marks the places at the end for blogs not
on the list.

The thumbs down at the end of a row says a post does not interest you. Larder learns
from it at once, then gives its place to the next best post. It counts several
times as much as passing the post over, and mostly against posts like it, not against
its whole blog.
The post is still on Blogs, and if you read or rate it after all, that counts instead.

Blogs shows every blog you follow with its three newest posts, pinned blogs
first, then the one that posted last. A post you have read is dimmed slightly
and stays where it is. Click a blog's name for its page, with every post it has
published.

Every post shows about how long it will take you to read. The estimate starts
from an average reading speed and learns yours from the posts you read to the
end, leaving out those you skimmed (more than twice as fast as usual), along with
which blogs are slower going and what pictures, tables, math and code add. At the end of a post you can rate it out of five stars, with halves
(point at the left half of a star for the half); click the rating again to take
it away. Ratings are optional, and teach the ranking the most: without one, a
post you finish counts as three stars, fine but no favorite.

Larder notes how far you get through each post and how long you spend reading
it (only while the window has focus and you have done something in the last
half minute), and which posts you saw on Home. All of it stays in the database
on your computer.

It tries to count only what says something about your taste. A post on Home
counts as seen after a second in view, not as it flies past, and as passed over
only a day later, and not if you saved it or put it in a tab for later. Opening
a post for under five seconds counts for nothing, jumping to the end is not
reading to the end, and a half-read post waits a day in case you come back.

From that, and from what each post is about, Larder learns what you like. There
is nothing to tune: how much your reading counts next to your ratings, and how
much what a post is about matters, are worked out from your own data. Once it has
about fifty posts to go on, it orders Home by what it expects you to think of each
post. One place in six, at the end, goes to a blog not on the list that it is
unsure of, so that it can learn. A blog's page shows the stars it expects for
each unread post, and why ("≈ 2½★ · like “Links for October”, which you
didn't open").

Each blog has a level, set on the Blogs page (point at a blog) or on its page:
Pinned blogs' posts come first on Home (in up to half its places), Quiet blogs' posts stay off it (unless
one is a post Larder expects you to rate four stars or more), and Normal ones go
where the order puts them. A blog that posts too much can go Quiet instead of
being unsubscribed.

When Larder has found blogs you do not follow and might want to, a line at the top of
Blogs says so: "3 blogs you might like". Click it to see them. They come from the links
in posts you liked (rated three stars or more, or read to the end):
each says which post linked to it and which of its own posts to try. Click its name to
look at it in your browser, Subscribe to follow it, or "Not for me" to never see it
again. Larder learns from both, and suggests more like the ones you follow and fewer
like the ones you turn down. A blog you unsubscribe from is not suggested either, and
counts as turned down. To find them, Larder
visits up to ten of the sites linked to each day, without your having clicked those
links (never to a machine on your own network), and judges each blog by the best of its
newest posts, as it does the ones you follow, fetching the whole of those the feed
sends only the start of. It
sends nothing about you to anyone, and starts once it has enough of your reading to go
on. Settings, under Lists, turns it off.

The Continue tab keeps the posts you stopped partway through, with the minutes
left, and the posts you saved for later (Ctrl+S, or Save under a post's title),
which stay until you unsave them.

Ctrl+P searches: blogs by name, posts by the words in them, and, with the
search model, posts about what you typed even when they use other words.
Ctrl+Shift+P lists every command with its keys.

Settings (top right, or Ctrl+,) changes most things, each as you click it.
The defaults are meant to be good as they are.

- **Look:** COSMIC's own colors, glass, font and density; or thirteen themes,
  one of them or a light and a dark one that follow your desktop, with an accent
  color, frosted glass, and a font for the interface of your choosing.
- **Reading:** any of eleven bundled fonts or your desktop's own, text size, line spacing, column width, space between
  paragraphs and letters, heading size, justified text, pictures wider than
  the text, dimmed pictures on dark themes, footnotes beside the text or at
  the end.
- **Subscriptions:** every blog you follow. Click a name to rename it (empty
  it to get the feed's own name back), set its level, unsubscribe, or tick
  several and unsubscribe from them together. Import OPML… follows every feed
  in a file from another reader, keeping the names you gave them there;
  Export OPML… saves yours for one.
- **Lists:** how close rows are, how many posts Home has and how far back it
  looks, how many posts each blog shows on Blogs, whether read or paywalled posts
  show, whether Blogs suggests new blogs.
- **Behaviour:** whether the top bar stays while you read or fades, whether opening a
  post makes it read or ten seconds of reading does, whether links to posts
  you follow open in Larder, whether tabs come back at start, starting at
  login, how often blogs are checked.
- **Your data:** where your library is, a backup button, the bookmarklet, and
  a way to put every setting back.

| Keys | Does |
|---|---|
| Ctrl+L | go to the subscribe field |
| Ctrl+R | check every blog now |
| Ctrl+1, Ctrl+2, Ctrl+3 | Home, Blogs, Continue |
| Ctrl+Tab, Ctrl+Shift+Tab | next, previous tab |
| Ctrl+P | search |
| Ctrl+Shift+P | every command |
| Ctrl+, | settings |
| Esc | close search or the palette, back from a blog's page |
| F11 | full screen |
| Ctrl+Q | quit |

Click a post to read it in a tab, after the pages in the top bar; clicking a
post already open goes to its tab. A middle click or Ctrl+click opens a post in a
tab behind, for later; it counts as opened only once you look at it. Close a tab
with its ×, a middle click, Ctrl+W or Esc. Tabs come back when Larder starts
again, each where you left it. The bar at the top, with your tabs, stays while
you read; Settings can have it fade as you scroll down, and come back when you
scroll up or move the mouse. With posts open, the subscribe field folds to a
Subscribe link to leave the tabs room, and when there are too many to fit, the
mouse wheel scrolls through them. Larder remembers where you stopped and opens
the post there next time. Hover a footnote mark to see the note, or click it to keep the note
open; click a picture to see it full-window. Links to posts from blogs you follow
open in Larder, and everything else opens in your browser.

| Keys while reading | Does |
|---|---|
| Space, Page Down / Page Up | a screen down / up |
| j, k, ↓, ↑ | a little down / up |
| Home, End | top, bottom |
| Ctrl+Enter | open the post in your browser |
| Ctrl+S | save the post for later, or unsave it |
| Ctrl+W | close the post's tab |
| Esc | close a note or picture, then the post's tab |

On a desktop that can blur what is behind a window, such as COSMIC, the
background is frosted glass.

On COSMIC, Larder looks like COSMIC's own apps and follows its settings as you
change them. That, the window and the widgets are
[cosmic_kit](packages/cosmic_kit)'s, a package made to be shared with my other
apps.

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
it, but for the look among the settings (feed parsing, discovery, fetching, the SQLite store, refreshing, the
read time model and the ranker), and the
tests exercise it directly, including discovery and refreshing against fake blogs
served on localhost. `lib/platform` talks to the system (the window, where files
go), and `lib/ui` is the interface, built on Flutter's widgets layer without
Material and on cosmic_kit. The fonts come from the journal.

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
posts), `crypto` (checking the model download), `file_selector` (choosing an
OPML file to import or where to export one).

## Fonts

Serifs: Literata, Newsreader, Source Serif 4, Charis SIL, Crimson Pro, EB
Garamond and Libre Baskerville. Sans serifs: Inter, IBM Plex Sans, Source Sans 3
and Atkinson Hyperlegible. Monaspace Xenon for figures. All are under the SIL
Open Font License; the licenses are in `assets/fonts/licenses`.

Fonts whose license reserves their name (Source Serif 4, Source Sans 3, IBM Plex
Sans, Charis SIL, Libre Baskerville) are their projects' own files, unchanged.
The others are Google Fonts' Latin and Latin Extended subsets, in regular,
italic and bold, split so the more common file stays small.

## Icons

The window's buttons, and a tab's ×, are System76's
[cosmic-icons](https://github.com/pop-os/cosmic-icons), which come with
cosmic_kit, under CC BY-SA 4.0. COSMIC's widgets themselves (libcosmic) are
written in Rust, and cannot be used from a Flutter app.

Larder's own icon is `linux/dev.larder.larder.svg`. `install.sh` puts it among your
icons under the app's id, which is how the launcher and the dock find it.

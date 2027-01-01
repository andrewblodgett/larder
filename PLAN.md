# Larder: Plan

Larder is a personal feed reader for Linux (Pop!_OS, COSMIC), written in Dart/Flutter in the
same shape as `minimalist_journal`. Design goals come from Dynomight's "Feed readers
have colossal screaming design issues" (Dec 2026).

Status: milestones 1 to 5 done (see §9). Leave comments inline (e.g. `> FEEDBACK: ...`) anywhere.

---

## 1. Principles

The six laws from the essay, as they apply here:

| Law | How this app follows it |
|---|---|
| 1. No unread counts | Nowhere. Blogs show when they last posted; read posts dim slightly and stay put. |
| 2. No flat list of all recent posts | Home is ranked, not chronological, and never shows more than 2 posts of one blog in a row. Blogs groups posts by blog. |
| 3. No difficult/annoying choices | Subscribing is cheap; a noisy blog can be turned down to Quiet instead of unsubscribed. The ranker does curation by default. |
| 4. As engaging as you want | The ranker learns from your own ratings how much your reading behavior says about your taste, and weighs the two accordingly. No slider. |
| 5. Good tradeoffs | Ranking for what's shown first, predictability where you navigate. |
| 6. Different tradeoffs | Three pages, each making a different tradeoff. |

### The interface stays out of the way

Minimalist, like the journal. Chrome shows up only when you reach for it:

- **One quiet top bar** with the tab names in small text. It stays while you read,
  so your tabs are always in reach. (It used to fade as you scrolled, like the
  journal's Write page; that is now a setting, off by default.)
- **No buttons where a key will do.** Every action is in the command palette and has
  a shortcut; visible controls are kept to the few you'd use with the mouse anyway.
- **No badges, dots, counters, banners or toasts.** Refreshing happens silently. An
  error (a feed that keeps failing) shows up only where you look at your blogs: one
  faint line on the Blogs page, and the whole reason on that blog's page.
- **Typography does the work.** Hierarchy comes from size, weight and spacing, not
  boxes, dividers or icons. Frosted glass behind, a single column in front.
- **Settings are few** and live on one page.

### Where this departs from the essay

You chose full algorithmic prioritization. That's fine under the 4th law, and the
essay itself argues an engagement-leaning ranker can't do much harm inside a set of
subscriptions you picked. The essay's real worry is predictability, so the ranker
stays under three guards:

1. **A blog's page always shows every post**, including ones the ranker pushed
   down, with the reason: "predicted 1.5★: you've finished 1 of 9 posts titled
   *Open Thread*."
2. **The order is fixed for the whole session.** Scores get recomputed when the app
   opens or after a long idle, never while you're looking.
3. **No unread counts, ever.**

---

## 2. Stack

One Flutter Linux app, laid out like the journal:

- `lib/core`: plain Dart, no Flutter (fetching, parsing, storage, ranking). Tested directly.
- `lib/platform`: system integration (window, URL scheme handler).
- `lib/ui`: widgets layer, no Material.
- `linux/runner`: window frame and `frost.cc` for the COSMIC blur through
  `ext-background-effect-v1`.

**Copied from the journal** (copied, not shared as a package, until both apps
settle down): `frost.cc/h`, window frame, themes, typography, bundled fonts,
command palette, keys, `bert.dart` + `wordpiece.dart` + `safetensors.dart`,
`install.sh`, CI workflow.

**New dependencies**, kept to a minimum:

| Package | Why |
|---|---|
| `sqlite3` (FFI) | Posts, reading events, an FTS5 full-text index. Pop!_OS already ships libsqlite3. |
| `xml` | RSS/Atom parsing |
| `html` | Parses post bodies into a DOM for our own renderer |
| `flutter_math_fork` | Renders TeX (MathJax and KaTeX sources) |
| `flutter_svg` | SVG images (diagrams and charts in posts are often SVG) |

No HTTP package; `dart:io` HttpClient covers conditional GET.

---

## 3. Data model

| Table | Columns |
|---|---|
| `feeds` | url, title, site_url, etag, last_modified, last_fetch, backoff_until, level (pinned / normal / quiet) |
| `posts` | guid, feed_id, title, url, published, html, word_count, picture/table/equation/code counts, body_embedding, title_embedding (blobs), first_seen_session |
| `events` | post_id, kind (impression / open / scroll / dwell / close), timestamp, value |
| `ratings` | post_id, stars (0.5 to 5), timestamp |
| `positions` | post_id, paragraph_index, offset_in_paragraph |
| `home_order` | post_id, place, drawn_at: the day's Home, shown as Larder starts |
| `linked_sites` | site, outcome (found / poorMatch / noBlog / unreachable), checked_at, and the blog found: feed_url, site_url, title, expected, posts_per_week, best_post, topic (blob) |
| `site_links` | site, post_id, value: the posts you liked that link to each site |
| `unwanted_sites` | site: never suggested |
| `suggestion_answers` | feed_url, subscribed, answered_at, and what was known of the blog then: expected, posts_per_week, support, topic (blob) |
| `fits` | timestamp, model (ranker / read time), hyperparameters, held-out scores, adopted (the last 200 of each model) |

Every signal is stored as a raw event, and scores are derived from events. That way
the scoring math can change later without losing history. This is the most
important design decision in the project.

---

## 4. Views (tabs)

**Home (Chef's Choice).** One list a day of 12 unread posts (a setting) of the
last two months, short enough to finish: read posts stay, dimmed, and nothing
takes their place until the next day, from 4 a.m. By claim (§5), never more than 2
of one blog in a row. Newest first until the ranker has enough data. This is the main screen. (Built first as a per-blog Home plus a
short Picks tab; folded together in milestone 7, when the per-blog Home and
Blogs turned out to do the same job.)

**Blogs.** Every blog, pinned first, then by when it last posted, each with its
3 newest posts (a setting); Quiet blogs after a line. Shows "last posted 3 days
ago" where an unread count would go. Subscription levels are set here. A line at
the top ("3 blogs you might like") opens to blogs you might want to follow (§5,
"Suggesting blogs"): seen without scrolling past every blog, and no more than a line
until you ask.

**Continue.** Posts you started but didn't finish (resume where you left off), plus
saved posts.

**Blog page.** Every post from one blog, newest first, with predicted stars and the
reason for any post the ranker demoted.

### Subscription levels

Overrides on top of the ranker. Three levels:

- **Pinned:** always sorts to the top of Home, in up to half its places (more only
  when other blogs cannot fill the rest).
- **Normal:** the ranker decides.
- **Quiet:** stays off Home unless a post's predicted score clears a high bar.
  Always visible on Blogs and its own page.

---

## 5. Ranking model

Everything in this section is tuned automatically from your own data. There are no
knobs or sliders; the only inputs are how you read and, when you feel like it, a
star rating.

### Signals for each opened post

- **Completion** c ∈ [0, 1]: maximum scroll depth through the article body, but no
  more than 3 × t_active / t̂, so jumping to the end does not count as reading it.
- **Dwell** u = min(t_active / t̂, 1.5) / 1.5, where t̂ is the post's data-driven read
  time estimate (§6). t_active only counts while the window has focus and you've
  scrolled or moved the mouse in the last 30 s, so a post left open over lunch
  doesn't score as fascinating. t̂ is at least 30 s here: a two-line post read in
  6 s says little.
- **Eagerness** ℓ = exp(−Δ/τ). Δ runs from when you first saw the post on Home (or,
  not having seen it there, from when Larder first had it) to when you opened it or
  put it in a tab for later. Otherwise it measures how often you open the app, not
  how badly you wanted the post. τ is learned (below).
- **Rating** (optional) r ∈ {0.5, 1, …, 5}, normalized to s = (r − 0.5) / 4.5.

### What the model learns from: one latent value per post

Each post has an unobserved value v, how much you liked it. Every signal is a noisy
measurement of v:

- A rating measures it almost directly: s = v + ε_s. Its only noise is rounding to
  half stars, which is uniform with width Δ = 0.5/4.5 on the normalized scale, so
  σ_s² = Δ²/12. Nothing to tune.
- Reading behavior measures it indirectly. On posts you both read and rated, fit a
  small ridge regression ẽ = a + w_c·c + w_u·u + w_ℓ·ℓ predicting s from behavior.
  Its leave-one-out residual variance is σ_ẽ², how much your behavior says about
  your taste. τ is chosen from a short grid by the same leave-one-out error.

The best estimate of v for a post is then the inverse-variance weighted average of
whatever measurements it has:

v̂ = (s/σ_s² + ẽ/σ_ẽ²) / (1/σ_s² + 1/σ_ẽ²),  Var(v̂) = 1 / (1/σ_s² + 1/σ_ẽ²)

An unrated post just gets v̂ = ẽ with variance σ_ẽ². Each post enters the ranker's
regression with weight 1/Var(v̂). This replaces the β slider from the first draft:
if your reading behavior predicts your ratings well, σ_ẽ is small and behavior counts
nearly as much as a rating; if it doesn't, ratings dominate. Your data decides, and
it re-decides every refit. If you never rate anything, the implicit weights stay at
their defaults (0.55, 0, 0) and everything still works.

The defaults say that a post read to the end was fine (3 stars), and that only a
rating makes a favorite. Dwell and eagerness measure how well a post held your
attention, not how glad you were to have read it, so they start at 0 and count
only as far as your ratings bear them out. (They were 0.45, 0.35 and 0.20, which
made any post you finished promptly worth 4½ stars.)

**Seen but never opened:** v̂ = 0, with weight proportional to how likely you were to
have looked at that row. That probability is also estimated from data: the
click-through rate by row position, pooled across sessions. Without these weak
negatives the model only learns from posts you clicked, which biases it. Their
variance, at a row you surely looked at, is the same as σ_ẽ²'s default, 0.125, and
fixed: how well your reading predicts your ratings says nothing about what a skip
means.

**What is left out as noise:**

- A visit under 5 s (a misclick) is no evidence, unless you rated the post.
- A skip, or a post left unfinished, counts only a day later: until then you may
  yet come back to it. A post you saved or put in a tab behind was not skipped.
- σ_ẽ² is pooled with its default as if from ten more ratings, so that a dozen
  ratings that happen to line up do not make reading look near certain.
- A row counts as seen after 1 s in view, once you have moved the mouse over Home
  (Larder may have opened by itself at login), and each showing up to the one you
  picked the post from counts, the last as picked and the others as passed over.

### Semantic content

Rankings depend on what a post is about, not just who wrote it.

- **Body embedding.** The post's text is split into ~256-token passages, each
  embedded with the journal's `bert.dart` encoder (384 dims), and averaged into one
  unit vector. Computed when a post is fetched, in a background isolate, and stored.
  **Measured in milestone 1** (`tool/benchmark_encoder.dart`, gte-small's shape,
  compiled, one core): **1.3 s per 256-token passage**, 70 ms per title. A
  3,000-word post is 16 passages, about 20 s. Ongoing that is fine (a few minutes
  of background work a day), but subscribing to a blog brings its whole feed at
  once, and 100 blogs × 15 posts embedded in full would take hours. So:
  - embed the title plus the **first 4 passages** (~800 words, ~5 s), which carry
    most of what a post is about;
  - newest posts first, in 2 background isolates, leaving cores for the interface;
  - the remaining passages later, only if the ranker turns out to need them.

  > OPEN: a 6-layer model (all-MiniLM-L6-v2) would be about twice as fast, but the
  > journal found it ranked noticeably worse than gte-small. Worth testing on
  > posts in milestone 5 before deciding.
- **Title embedding**, separately. Titles carry their own signal ("Open Thread",
  "Links for November").
- **Dimension reduction.** 384 dims is a lot for a few hundred labeled posts. Fit
  PCA on *every* fetched post (unlabeled, so there's plenty of data) and keep the top
  64 body and 16 title components. The variance-explained cutoff can be chosen from
  data too.
- **Nearest neighbors.** Besides the linear term, which learns directions in topic
  space you like, add one feature: the similarity-weighted average v̂ of the k most
  similar posts you've read (leave-one-out when training). This captures "more like
  that particular post" in a way a linear model can't.

### Model: Bayesian linear regression

v̂ ≈ b_blog + wᵀφ(post)

- **φ(post):** PCA'd body and title embeddings, the nearest-neighbor score, log word
  count, paywall flag, series-title flag.
- **b_blog:** per-blog intercept with prior N(μ_global, σ_b²). A new blog starts at
  the global mean and moves toward its own as evidence comes in.
- **Fit:** closed form. Posterior precision Λ = XᵀWX/σ² + αI, posterior mean
  m = Λ⁻¹XᵀWy/σ², solved by Cholesky. Fast enough to run in an isolate at startup.
- **Hyperparameters (α, σ², σ_b) tuned automatically** by maximizing the marginal
  likelihood (the evidence approximation, MacKay 1992), which has simple fixed-point
  updates. No cross-validation loop, no manual regularization strength.
- **Posterior variance:** used for the last sixth of Home, by Thompson sampling (one
  draw from the posterior a day), one post from each blog not on the list yet. The
  rest of Home uses the posterior mean. (All of Home was drawn once; but a draw that
  favors a blog favors all its posts, so a news feed never opened took up to 8 of
  12 places on its lucky days.)

### Blog score (Home ordering)

score(blog) = max over recent posts of ŷ · exp(−age / τ_home)

A blog gets to the top by having one good recent post, not by posting a lot.
τ_home is picked from a short grid by replaying past sessions: which value would
have ranked the blogs you actually opened highest.

As built, Home orders posts, not blogs, and a post's claim also shrinks for each
day you passed it over there:

claim(post) = ŷ · exp(−age / τ_home) · 0.7^(days passed over)
              · (1 + its blog's posts a week)^(−¼) · 0.7^(places its blog has)

A day counts by the chance you looked at the row (the click-through rates by
place above), however often you came back that day, and only once it is a day
old. Posts you picked or saved are not passed over. The ranker alone cannot do
this: it learns from a skip once, so a post ignored ten times kept its place.
The replay that picks τ_home uses the first line of the claim, as it stood at each
showing.

The second line is a choice, not a prediction: it is there so that blogs that post
rarely stand out and a news site, which always has something new, does not fill the
list. Without it, one news site took 7 of 12 places. How often a blog posts is its 30
newest posts over the time since the oldest of them.

### Keeping the tuning honest

Every refit is scored on held-out data, the most recent two weeks of posts: rank correlation between predicted and estimated value on rated posts, and
how high the posts you actually opened sat in Home. The newest refit is always used:
not adopting one that scores worse is still to do. The history goes in a quiet Numbers page (like the
journal's) for when you're curious, and stays out of sight otherwise.

### Reasons

For a demoted post, show the predicted stars and the term contributing most
negatively, phrased in plain words: a series title, this blog's average, or the most
similar post you skipped ("similar to *Links for October*, which you didn't open").
Promoted posts can say the same in reverse ("similar to *Why is the human body so
crap except for the liver?*, which you rated 4.5★").

Home says why each post is there, with no stars: that its blog is pinned or is given a
turn, or else what multiplied its claim most, over an average post's from a blog that
posts as often as most. That is the term of the prediction that raised it most, or
how much less often than most its blog posts. A post nothing raised is there
because it is new, and says so. The reason is worked out and kept with the day's list,
so it is why the post was placed, not what the ranker thinks since.

### Suggesting blogs

Everything above chooses among blogs you picked. This finds ones to pick from, and
only ever suggests: a blog gets on Home by your subscribing to it, so the guards in §1
hold.

- **Candidates** are the sites linked to from posts you liked (v̂ ≥ 0.5: rated three
  stars or more, or read to the end). No service or list of blogs is needed, and a
  link is a recommendation by a writer you like. Left out: sites you follow,
  a short list of sites that are not blogs, and links to files.
- **Each day**, up to 10 sites not looked at lately, most vouched for first, but every
  third one that only a single blog links to: the sites that most link to are often
  ones you know of already.
- **Only the public internet.** Larder visits these without a click, so no request
  goes to a machine on your network. That is checked by the address each request has
  connected to, redirects and feeds' addresses included (`public_web.dart`).
- **Promise.** The feed is found as in subscribing, and the ranker predicts its 8 newest
  posts, each fetched whole from its page if the feed has only its start, as for the
  blogs you follow. It has no intercept for the blog, so that is 0, as for a new subscription.
  ŷ_blog is the mean of the best 3, since Home shows only the best of a blog: one with a
  few great posts is worth more than one whose posts are all fair. A blog that promises
  less than the ones you follow do on average, judged the same way, is not suggested.
- **Order:** claim(blog) = ỹ_blog · (1 + its posts a week)^(−¼) · (1 − ½^s). ỹ_blog is
  ŷ_blog with each prediction first lowered by its standard deviation (without σ_b,
  which is the same for every new blog), so that what the ranker is surer of goes first;
  s sums v̂ of the post you liked most that links to it from each of your blogs. The
  embeddings say what a blog is about but not whether it is good; the last factor
  is there for that. Like Home's, it is a choice and not a prediction.
- **Your answers** correct that order (`answers.dart`). The claim is taken as the odds
  that you subscribe, and what you said to past suggestions moves them by Bayesian
  logistic regression. The log-odds of all blogs have prior mean log(claim) and
  covariance k(a, b) = 1 + ¼ xₐ·x_b + 2¼ cos(tₐ, t_b): how often you say yes at all,
  the powers the claim's three factors are raised to (x holds their logs, so the
  powers are 1 ± ½ before any answer), and topic (t is the mean of the blog's post
  vectors, reduced as the ranker's are). The most likely log-odds then are
  log(claim(b)) + Σᵢ aᵢ k(b, i), where aᵢ is answer i (1 or 0) less the chance it was
  given: how much it surprised. So a "Not for me" counts against blogs on its topic,
  and if well-linked blogs keep being turned down, links count for less. With no
  answers the order is the claims'. Unsubscribing from a blog that was suggested makes
  its yes a no. Home does not learn from these: one title is thin evidence about posts.
- **Kept** so that no site is visited again for a while: 30 days for a blog found, 90
  for a poor match, 180 without a feed, 7 if it could not be reached.

Known limits: it reaches only one link from what you read; the blogs of a shared host
(people's pages at a university) count as one site; a paywalled blog is judged by what is
free; and a suggestion you leave alone teaches nothing, as you may not have seen it.

### Cold start

Until there are about 50 events: Home sorts by recency.

---

## 6. Read time estimate

Every post shows an estimated read time in small text beside its title ("9 min"),
and the Continue tab shows time left ("4 min left"). The estimate is learned from how
fast *you* read, not a fixed words-per-minute.

**Model.** For posts you read through (c ≥ 0.9), let t be the total active time,
summed across sessions if you came back to it. Fit

log t = log(words) − log v_you + b_blog + βᵀψ + ε

- v_you is your reading speed, with a prior centered on 238 wpm so the first
  estimates are sensible and drift toward yours as data comes in.
- b_blog captures blogs that are slower going (dense math, long quotes) with the
  same shrinkage as the ranker's intercepts.
- ψ holds log(1 + count) of pictures, tables, equations and code blocks, plus a few
  PCA components of the body embedding (some topics are slower to read).
- Bayesian ridge, hyperparameters by the same evidence maximization as §5.
- Posts with t below 0.5× the estimate (skimmed) or above 5× (left open) are
  dropped. The fit starts from the average reader, not the model in use, and is
  repeated until the posts kept stop changing. (The lower limit was 0.2×, near
  1,200 wpm: skimming a third of the posts you finished made every estimate about
  a third too short.)

**Display.** The posterior median, rounded to whole minutes, at least "1 min".
The ranker's dwell signal uses the same estimate, so the two improve together.

---

## 7. Reader

A custom renderer: parse with `html`, walk the DOM, and build widgets for a known
subset. More work up front, but every edge case becomes ours to fix.

Pictures, links and footnotes are part of the first working reader (milestone 2),
not polish. A post where any of the three is broken counts as a failing test.

- **Pictures:** JPEG, PNG, GIF (animated), WebP and SVG. Fetched in reading order,
  four at a time, as soon as a post opens, and cached on disk (the cache has no size
  limit yet; pruning old pictures is a polish item), scaled to the column width and
  never wider. Relative `src` paths resolved against the post's URL; `srcset` picks
  a size that suits the column; `<figure>` and `<figcaption>` rendered as an image with a caption. A picture that fails to load
  leaves its alt text in a thin outline instead of a broken-image icon. Clicking a
  picture opens it full-window over the frosted background; Esc closes it.
- **Links:** relative URLs resolved against the post. Links to `#anchors` inside the
  post scroll there. Links to a post from a blog you follow open in the reader.
  Everything else opens in your default browser, brought to the front (GTK launches it with a Wayland activation token; `xdg-open` is the fallback). Hovering a
  link shows its domain in small text at the bottom of the window, like a browser's
  status line.
- **Footnotes:** detect `a[href^="#fn"]`, Substack `footnote-anchor`,
  Jekyll/kramdown `.footnotes`, WordPress `.easy-footnote`, plus the general case of
  any `#anchor` link inside a `<sup>` whose target is near the end of the post.
  Popover on hover or click, every time, and the popover renders its own links,
  pictures and math. If a footnote can't be resolved, the link does nothing rather
  than open a browser.
- **Tables:** real 2D grids, horizontal scroll inside the column, never squashed.
- **Math:** TeX from MathJax `<script type="math/tex">` and KaTeX `annotation`, via
  `flutter_math_fork`.
- **Nesting:** recursive, so blockquotes in lists in blockquotes work.
- **Expandy boxes:** `<details>/<summary>` as a collapsible.
- **Resume position:** (paragraph index, offset within it), not pixels, so it
  survives a column-width change.
- **Appearance:** column width, fonts and themes from the journal's settings.
- **Open in browser:** always available (Ctrl+Enter).

**Fixture tests:** a folder of real tricky posts (Dynomight, a Substack, a
math-heavy blog, a table-heavy post, a WordPress footnote post, a post full of
relative image paths and `srcset`) with tests that every picture resolves, every
link resolves, and every footnote reference finds its footnote.

---

## 8. Small things

- **Search (Ctrl+P):** blog names by prefix as you type ("dyn" → Dynomight), post
  text through FTS5, optional meaning search with the same encoder.
- **Command palette (Ctrl+Shift+P):** every command with its keys, as in the journal.
- **Subscribe:** paste any page URL. Feed discovery tries `<link rel="alternate">`,
  then Substack's `/feed`, then common paths (`/feed`, `/rss`, `/atom.xml`,
  `/feed.xml`, `/index.xml`).
- **"Share" on Linux:** a `larder://subscribe?url=…` scheme handler registered
  in the `.desktop` file, plus a one-line browser bookmarklet that calls it. The
  subscribe screen points this out.
- **Fetching:** conditional GET (ETag / Last-Modified), at most 6 requests at once,
  exponential backoff per feed, refresh every ~30 min while open.
- **Truncated feeds (v2):** if a post looks cut off (paywall flag, or under 150
  words ending in "Read more"), fetch the page and extract the article.
- **Sync and phone:** none. Laptop only for now, per the essay's advice.

---

## 9. Milestones

1. ✅ **Skeleton.** New repo, journal chrome + frost copied, SQLite schema, subscribe
   by URL with feed discovery, fetch + parse. *Done when:* you can paste in a few
   blogs and see their posts in a plain list, and the encoder's speed on real posts
   is measured.
2. ✅ **Reader.** HTML renderer with pictures, links and footnotes first, then tables,
   math and resume position, plus the fading chrome. *Done when:* the fixture posts
   all pass.
3. ✅ **Home + Blogs + blog page.** Ordered by recency, read posts dimmed, last-posted
   times, subscription levels. As built: a post counts as read once opened (an
   `open` event; how much of it you read is milestone 4's). Home's order is taken
   when the app has caught up after opening and again when you come back to Home
   after an hour; a level change applies at once. The Blogs page's buckets by how
   much you read wait for milestone 4's signals. A failing blog shows one faint
   line on Blogs and the whole reason on its page.
4. ✅ **Signals and read time.** Event logging (scroll depth, active dwell,
   impressions), the star rating control, and the read time model (it's small and
   starts helping within days). Then use it for a couple of weeks. As built:
   - Events: `depth` (the farthest point, saved when it grows), `dwell` (pieces of
     active time, which add up), `impression` (a Home row at least half on screen
     while the window has focus, once per post per visit, valued by its place) and
     `rate`. Saved every 15 s and on leaving a post; quitting leaves the post first.
   - Depth counts only your own scrolling (and the 15 s check), because a fresh
     post's first layout, before its pictures load, is shorter than the real one.
   - Stars at the end of the article, drawn rather than typed; clicking the
     current rating clears it.
   - The read time model's hyperparameters come from a grid over the exact
     evidence; outliers are judged against the newest fit, refitting until the set
     of readings stops changing. ψ holds the four content counts only: the
     embedding components wait for milestone 5's encoder. No held-out check yet;
     the ranker's (§5) will cover both.
   - Blogs are grouped as New (followed under 30 days), Read most, Read
     sometimes, Rarely read, and Not posting lately, by the share of the last 90
     days' posts you opened, smoothed with a Beta(1, 3) prior: (opened + 1) /
     (published + 4), cut at 0.5 and 0.15.
5. ✅ **Ranker.** Embeddings and PCA, the latent-value combination, Bayesian regression
   with evidence tuning, held-out evaluation, blog scores, reasons, Picks with
   Thompson sampling. As built:
   - The model is the journal's gte-small, fetched and checked by
     `tool/build_search_model.dart` (CI runs it; CMake installs it as
     `data/search-model`). Two long-lived isolates embed the title and the first
     four passages, newest posts first; a post is embedded again only if its text
     changes, and everything again if the model does. Without the model Larder
     ranks without content features. All-MiniLM was not compared on posts (no
     network for the weights here); gte-small stays.
   - Latent values as above. Reading's weights come from ridge regression on
     rated posts (at least 10), pulled toward the defaults, with τ and the pull
     chosen by leave-one-out error; until then σ_ẽ² = 0.125. Δ for eagerness runs
     from when Larder first saw the post. Click-through by row is pooled into
     widening bands and kept non-increasing.
   - Each judged post counts with weight 1 / (σ² + Var(v̂)) rather than
     1 / Var(v̂): σ² is how far any post falls from what its features predict,
     so a rating counts more than reading, but not sixty times more.
   - σ², σ_b² and α come from grids by the exact evidence, searched by
     coordinate ascent (each in turn, until none moves) rather than MacKay's
     fixed-point updates: as robust, and as cheap with XᵀWX cached per σ².
   - PCA uses the 3,000 newest posts and drops components under 1% of the
     first's variance. Neighbours are the 10 most similar of the 2,000 newest
     judged posts, weighted by similarity and 1 / (Var + 0.05); a post is never
     its own neighbour. "Paywall" became an excerpt flag (under 150 words in the
     feed); a series is a title that, without its numbers and dates, three
     posts of one blog share.
   - Held-out check: the last 14 days' posts, scored by Spearman's ρ on ratings
     and by how often an opened post is predicted above a skipped one, with at
     least 10 of each. Content features are used whenever posts are embedded. (They
     had to beat a model without them on those posts, but that was often chance: in
     simulation a reader who cared for both topic and blog lost them in 5 of 12
     fits, while a reader who cared only for blogs lost almost nothing by
     keeping them, as the evidence shrinks them.) Every fit, with its report, goes
     in the fits table; the Numbers page to show them is left for later.
   - τ_home is chosen from 1 to 90 days by how well a post's claim (value ×
     exp(−age/τ), less the days passed over) when shown on Home separated the
     rows you opened from those you passed over. It stays at 7 days until 20 of each have been shown, and moves
     only for an area under the curve better by 0.02. A blog's score counts only unread posts.
   - Cold start: at least 50 posts with a value, 10 of them opened.
   - Turned down: the thumbs down on Home gives a post the value 0 with variance
     (0.5 / 4.5)², as sure as to half a star and ten times as sure as passing it
     over, until you read or rate it. The ranker is fitted again (about a second
     with 6,000 posts) before the next best claim takes the place. In simulation
     it lowers what is expected of the 20 posts most like it by about 7%, and of
     the rest of its blog by about 2.5%.
   - Quiet blogs come through with a post predicted at least 4★, and Home shows
     only that post of theirs.
   - Picks: up to 12 unread posts from the last 30 days, at most 2 a blog, Quiet
     blogs included, drawn again whenever Home's order is taken, and only posts
     drawn above an average post, so a short list is not padded.
   - The blog page shows ≈ stars under each unread post. At 3★ or more it adds
     the part that raised the prediction most, at 2★ or less the part that
     lowered it most, when one stands out. The direction follows the stars, not
     the average post, which sits low on the star scale because every post
     passed over counts as half a star.
   - A fit at years-of-use scale (10,000 posts, 3,000 judged, 100 blogs) takes
     6 s on one background core (`tool/benchmark_ranker.dart`); a prediction
     takes 0.5 ms.
6. ✅ **Polish.** Scheme handler + bookmarklet, meaning search, Continue tab,
   `install.sh`, CI release. As built:
   - Continue: posts opened, left between 10% and the read-through depth, with
     at least 30 s or 10% read, in the last 60 days, with minutes left; and
     posts saved for later (Ctrl+S, or Save in the byline), kept until unsaved.
   - Saving and the command palette share one list of commands
     (`lib/ui/commands.dart`) with the key handler, so keys and palette cannot
     disagree. Ctrl+1 to 3 are the pages; Ctrl+, is Settings.
   - Search (Ctrl+P): blog names by the starts of their words, then posts by
     SQLite FTS5 (porter stemming, the title weighted 4× in BM25, the last word
     a prefix, every typed word quoted so nothing is read as query syntax),
     then, once typing pauses, the 8 posts nearest in meaning by the embedding
     model, which jumps the queue ahead of posts waiting to be embedded. No
     similarity cutoff: what counts as close varies too much by model.
   - `larder://subscribe?url=…` links: one Larder runs at a time (a Unix
     socket in $XDG_RUNTIME_DIR); a second launch hands its arguments over and
     exits. The bookmarklet is in Settings. `install.sh` registers the scheme.
   - The subscribe field is always in the top bar; Enter or Subscribe looks
     the address up, and the outcome shows as a note that a click puts away.
   - Whole articles (added from use): a post whose feed text looks cut off
     (under 150 words, ending in "…", or a "Continue reading" link) has its
     page fetched, in the background for the last 30 days and at once when
     opened, and the article found by platform selectors or, failing those, a
     Readability-style paragraph score. It replaces the feed text only if it is
     longer and starts the same way (or, for a post that is only a picture, has
     that picture in it), and only from the blog's own site (a link post points
     elsewhere). Paywalls are detected (schema.org
     isAccessibleForFree, paywall-named elements); a paywalled post keeps its
     free part, is tagged in lists, and ends with a note and a browser link. A
     refresh never puts the excerpt back.
   - Settings (saved as settings.json): theme, frosted glass and its strength,
     text size, line spacing, column width, fonts (Literata, Newsreader or the
     system's), how often blogs are checked, the library's place, a dated
     backup (VACUUM INTO), and the bookmarklet.
   - Post rows keep their two times apart: the age under the title ("4 days
     ago"), the read time at the right ("7 min read").

7. ✅ **Tabs, one ranked Home, settings** (added from use). As built:
   - Posts open in tabs after the pages in the top bar, browser-style: a click
     opens a post in a tab after the current one, or goes to its tab; a middle
     click or Ctrl+click opens one behind, counted as opened only once shown.
     Ctrl+W or Esc closes, Ctrl+Tab and Ctrl+Shift+Tab step through the page
     and the tabs. Only the showing tab has a reader, so switching saves your
     place and dwell exactly as closing did. The tabs are saved to
     session.json on every change (written beside and renamed, one write at a
     time) and come back at start without counting as opens.
   - Home and Picks became one ranked Home (§4); Blogs became the per-blog
     list, and the reading buckets went.
   - "Read" is its own event, apart from "open", so a post can count as read
     after 10 s of active reading instead of on opening (a setting). Version
     6 of the schema gives every opened post a read event.
   - Fonts: seven serifs and four sans serifs bundled, any for posts or the
     interface. Those with a reserved name are their projects' files,
     unchanged; the others Latin and Latin Extended subsets.
   - Settings grew to about thirty, in Look, Fonts, Reading, Lists, Behaviour
     and Your data, every value checked on load so a hand-edited file never
     stops Larder. Accents are hues moved toward the theme's ink until they
     reach the contrast asked of faint text, so every accent reads on every
     theme (tested). Theme text is held to 10:1, 7.5:1 and 6:1 for ink,
     detail and faint (tested). Hyphenation is left out: Flutter breaks lines
     at soft hyphens but draws no hyphen.
   - Then, from use: the interface uses one font at four sizes (page title,
     item title, text, small) and three colors (ink for what you read or
     act on, detail for what is about something else, faint for hints);
     posts keep their own font. A picture alone on a line shows full size
     as a figure, and its title (xkcd's hovertext) becomes its caption, unless
     it only repeats the description and the post has more than the picture.
     The top bar is frosted over the reader. Settings gained Subscriptions:
     rename (schema 7 keeps your name apart from the feed's, so a feed
     renaming itself doesn't undo yours), levels, unsubscribing from several,
     and OPML import (four at a time; a feed that redirects to one you follow
     counts as followed) and export.
   - An audit after that: schema upgrades run each in one transaction, so
     quitting halfway leaves the file as it was; backups are made beside and
     moved into place; Windows-1252 pages decode properly; a refresh reads
     the lists again a few times a second rather than once per blog, and
     stops writing once the app closes; the Blogs page builds only what is on
     screen; every Unsubscribe asks with a second click.
   - Tabs in reach: the top bar no longer fades by default; tabs narrow only to
     96 px, then scroll, and the one showing always has its ×; the subscribe
     field folds to a link while posts are open. The window's buttons use
     COSMIC's own icons at libcosmic's sizes. The noise rules in §5 date from
     here, and so does not holding being offline against the blogs.
   - Starting: Home opens in the order it was last drawn (schema 9), where it
     used to open newest first and rearrange twice. It takes one new order
     when the first check of the blogs and the first fit are both done, if
     nobody has touched Home; otherwise the order waits behind a "Show new
     posts" link, with no count. Since then, one list a day (schema 10 keeps
     when it was drawn): reopening Larder the same day shows the same list, and
     coming back to Home on a new day starts over as opening Larder does. A
     check that finds the computer offline does not count as the day's first.
     Ctrl+R takes a new list. Frost, corners and the
     window's icons are ready before the first frame. The window keeps its
     size (`window.ini`, written by the runner). A second launch hands its
     activation token to the first, whose window comes forward.

   - Suggested blogs at the top of Blogs (schemas 12 and 13), from the links in posts you
     liked; §5 has how. A setting turns it off.

The ranker is fifth on purpose. It needs real reading data, and steps 1 to 4 give
you a reader worth using while that data accumulates.

---

## 10. Open questions

1. **Scale.** About how many blogs do you expect to follow? Tens versus hundreds
   changes fetch scheduling and how fast the ranker gets enough data.
2. ~~**Rating UI.**~~ Answered: at the end of the article only.
3. ~~**Read styling.**~~ Settled in milestone 3: a slight dim (the title in the
   secondary text color).
4. ~~**Picks size and cap.**~~ Picks folded into Home in milestone 7.

/// Everything the settings page changes, saved as settings.json beside the
/// library: how Larder looks ([Appearance]), what lists show ([Lists]), how
/// it behaves ([Behaviour]), and how often it checks blogs.
library;

import 'dart:convert';

import 'appearance.dart';
import 'json_fields.dart';

/// How often Larder can be set to check every blog.
const checkIntervals = [
  Duration(minutes: 15),
  Duration(minutes: 30),
  Duration(hours: 1),
  Duration(hours: 3),
  Duration(hours: 6),
];

class Settings {
  const Settings({
    this.appearance = const Appearance(),
    this.lists = const Lists(),
    this.behaviour = const Behaviour(),
    this.checkEvery = const Duration(minutes: 30),
  });

  /// From settings.json's text. Anything unreadable keeps its default.
  factory Settings.fromJsonText(String text) {
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      return const Settings();
    }
    final fields = JsonFields(json);
    const defaults = Settings();
    final minutes = fields.pick<int?>('checkEveryMinutes', null);
    final every = minutes == null ? null : Duration(minutes: minutes);
    return Settings(
      appearance: Appearance.fromJson(fields.section('appearance')),
      lists: Lists.fromJson(fields.section('lists')),
      behaviour: Behaviour.fromJson(fields.section('behaviour')),
      checkEvery: checkIntervals.contains(every) ? every! : defaults.checkEvery,
    );
  }

  String toJsonText() => const JsonEncoder.withIndent('  ').convert({
    'appearance': appearance.toJson(),
    'lists': lists.toJson(),
    'behaviour': behaviour.toJson(),
    'checkEveryMinutes': checkEvery.inMinutes,
  });

  final Appearance appearance;
  final Lists lists;
  final Behaviour behaviour;
  final Duration checkEvery;

  Settings copyWith({
    Appearance? appearance,
    Lists? lists,
    Behaviour? behaviour,
    Duration? checkEvery,
  }) => Settings(
    appearance: appearance ?? this.appearance,
    lists: lists ?? this.lists,
    behaviour: behaviour ?? this.behaviour,
    checkEvery: checkEvery ?? this.checkEvery,
  );
}

/// How many of each blog's newest posts Blogs shows.
const postsPerBlogChoices = [1, 2, 3, 5, 8];

/// How many posts Home has each day.
const homeLengthChoices = [8, 12, 20, 150];

/// How far back Home looks for unread posts, in days.
const homeReachChoices = [14, 30, 60, 180];

/// What the lists of posts show.
class Lists {
  const Lists({
    this.postsPerBlog = 3,
    this.readOnBlogs = true,
    this.paywalled = true,
    this.homeLength = 12,
    this.homeReachDays = 60,
    this.suggestions = true,
  });

  factory Lists.fromJson(Object? json) {
    const defaults = Lists();
    final fields = JsonFields(json);
    return Lists(
      postsPerBlog: fields.pick(
        'postsPerBlog',
        defaults.postsPerBlog,
        postsPerBlogChoices.contains,
      ),
      readOnBlogs: fields.pick('readOnBlogs', defaults.readOnBlogs),
      paywalled: fields.pick('paywalled', defaults.paywalled),
      homeLength: fields.pick('homeLength', defaults.homeLength, homeLengthChoices.contains),
      homeReachDays: fields.pick(
        'homeReachDays',
        defaults.homeReachDays,
        homeReachChoices.contains,
      ),
      suggestions: fields.pick('suggestions', defaults.suggestions),
    );
  }

  Map<String, Object?> toJson() => {
    'postsPerBlog': postsPerBlog,
    'readOnBlogs': readOnBlogs,
    'paywalled': paywalled,
    'homeLength': homeLength,
    'homeReachDays': homeReachDays,
    'suggestions': suggestions,
  };

  Lists copyWith({
    int? postsPerBlog,
    bool? readOnBlogs,
    bool? paywalled,
    int? homeLength,
    int? homeReachDays,
    bool? suggestions,
  }) => Lists(
    postsPerBlog: postsPerBlog ?? this.postsPerBlog,
    readOnBlogs: readOnBlogs ?? this.readOnBlogs,
    paywalled: paywalled ?? this.paywalled,
    homeLength: homeLength ?? this.homeLength,
    homeReachDays: homeReachDays ?? this.homeReachDays,
    suggestions: suggestions ?? this.suggestions,
  );

  /// How many of each blog's newest posts Blogs shows.
  final int postsPerBlog;

  /// Whether Blogs shows posts you have read (dimmed) or only unread ones.
  final bool readOnBlogs;

  /// Whether lists show posts behind a paywall.
  final bool paywalled;

  /// How many posts Home has each day.
  final int homeLength;

  /// How far back Home looks for unread posts.
  final int homeReachDays;

  /// Whether Larder looks for blogs you might want to follow, and Blogs ends
  /// with the best of them.
  final bool suggestions;

  Duration get homeReach => Duration(days: homeReachDays);
}

/// When a post counts as read: as it opens, or once you have read some of it.
enum MarkRead { onOpen, afterReading }

/// Where a link in a post to another post you have opens.
enum LinksToPosts { larder, browser }

/// How Larder behaves.
class Behaviour {
  const Behaviour({
    this.fadeTopBar = false,
    this.markRead = MarkRead.onOpen,
    this.linksToPosts = LinksToPosts.larder,
    this.reopenTabs = true,
  });

  factory Behaviour.fromJson(Object? json) {
    const defaults = Behaviour();
    final fields = JsonFields(json);
    return Behaviour(
      fadeTopBar: fields.pick(_fadeTopBarField, defaults.fadeTopBar),
      markRead: fields.choice('markRead', MarkRead.values, defaults.markRead),
      linksToPosts: fields.choice('linksToPosts', LinksToPosts.values, defaults.linksToPosts),
      reopenTabs: fields.pick('reopenTabs', defaults.reopenTabs),
    );
  }

  /// Not "fadeTopBar", as it was while fading was the default: every saved
  /// settings file says true there, chosen or not, and would keep it fading.
  static const _fadeTopBarField = 'topBarFades';

  Map<String, Object?> toJson() => {
    _fadeTopBarField: fadeTopBar,
    'markRead': markRead.name,
    'linksToPosts': linksToPosts.name,
    'reopenTabs': reopenTabs,
  };

  Behaviour copyWith({
    bool? fadeTopBar,
    MarkRead? markRead,
    LinksToPosts? linksToPosts,
    bool? reopenTabs,
  }) => Behaviour(
    fadeTopBar: fadeTopBar ?? this.fadeTopBar,
    markRead: markRead ?? this.markRead,
    linksToPosts: linksToPosts ?? this.linksToPosts,
    reopenTabs: reopenTabs ?? this.reopenTabs,
  );

  /// Whether the top bar, with your tabs, fades away as you read on (it comes
  /// back when the mouse moves or you scroll back up).
  final bool fadeTopBar;

  final MarkRead markRead;
  final LinksToPosts linksToPosts;

  /// Whether the tabs open when Larder closed come back when it starts.
  final bool reopenTabs;
}

/// How long you must have read a post, with [MarkRead.afterReading], before
/// it counts as read.
const readingBeforeRead = Duration(seconds: 10);

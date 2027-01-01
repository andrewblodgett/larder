/// The top of the Blogs page: one line that there are blogs you might want to
/// follow (see core/suggestions.dart), which opens to show them, each with why,
/// and a button to follow it or to not be shown it again. Its name opens its
/// site in the browser, to look first.
library;

import 'dart:async';

import 'package:cosmic_kit/cosmic_kit.dart';
import 'package:flutter/widgets.dart';

import '../core/discovery.dart';
import '../core/store.dart';
import '../core/suggestions.dart';
import '../platform/open_outside.dart';
import 'library.dart';

class SuggestedBlogs extends StatelessWidget {
  const SuggestedBlogs({
    super.key,
    required this.library,
    required this.open,
    required this.onToggle,
  });

  final Library library;

  /// Whether the blogs show, and not only the line.
  final bool open;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final blogs = library.suggestions;
    final count = blogs.length == 1 ? 'A blog' : '${blogs.length} blogs';
    return Padding(
      padding: const EdgeInsets.only(bottom: 26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: TextLink(open ? 'Hide suggestions' : '$count you might like', onTap: onToggle),
          ),
          if (open) ...[
            const SizedBox(height: 18),
            for (final blog in blogs)
              _SuggestedBlog(key: ValueKey(blog.site), blog: blog, library: library),
            const Hairline(),
          ],
        ],
      ),
    );
  }
}

class _SuggestedBlog extends StatefulWidget {
  const _SuggestedBlog({super.key, required this.blog, required this.library});

  final SuggestedBlog blog;
  final Library library;

  @override
  State<_SuggestedBlog> createState() => _SuggestedBlogState();
}

class _SuggestedBlogState extends State<_SuggestedBlog> {
  bool _subscribing = false;
  String? _error;

  /// Follows the blog, which then leaves the suggestions.
  Future<void> _subscribe() async {
    setState(() {
      _subscribing = true;
      _error = null;
    });
    String? error;
    try {
      await widget.library.subscribe('${widget.blog.feedUrl}');
    } on DiscoveryError catch (failure) {
      error = failure.message;
    }
    if (!mounted) return;
    setState(() {
      _subscribing = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final look = Look.of(context);
    final blog = widget.blog;
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Clickable(
                    onTap: () => unawaited(openInBrowser(blog.siteUrl)),
                    builder: (context, hovered, focused) => SectionTitle(
                      blog.title,
                      style: look.type.heading.copyWith(
                        color: hovered || focused ? look.colors.ink : look.colors.detail,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Button(
                _subscribing ? 'Subscribing…' : 'Subscribe',
                onTap: _subscribing ? null : _subscribe,
              ),
              const SizedBox(width: 8),
              Button('Not for me', onTap: () => widget.library.dismissSuggestion(blog)),
            ],
          ),
          const SizedBox(height: 4),
          Text('${whySuggested(blog)}.', style: look.type.small),
          if (blog.bestPost case final post?)
            Text('You may like its “$post”.', style: look.type.small),
          if (_error case final error?) Text(error, style: look.type.small),
        ],
      ),
    );
  }
}

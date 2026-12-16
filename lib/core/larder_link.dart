/// `larder://` links, which the desktop hands to Larder (the launcher entry
/// registers the scheme; install.sh writes it). One so far:
///
///     larder://subscribe?url=https%3A%2F%2Fexample.com%2Fsome-post
///
/// which the bookmarklet opens with the page you are on. The address it
/// carries is only ever subscribed to after discovery finds a feed there,
/// exactly as if you had pasted it.
library;

/// The bookmarklet: a bookmark whose address is this script. Clicking it on
/// any page of a blog sends that page to Larder.
const bookmarklet =
    "javascript:location.href='larder://subscribe?url='+encodeURIComponent(location.href)";

/// The address a `larder://subscribe` link asks to follow, or null if [text]
/// is not one (or carries no usable web address).
Uri? subscribeAddress(String text) {
  final link = Uri.tryParse(text.trim());
  if (link == null || link.scheme != 'larder' || link.host != 'subscribe') return null;
  final address = Uri.tryParse(link.queryParameters['url'] ?? '');
  if (address == null || !['http', 'https'].contains(address.scheme) || address.host.isEmpty) {
    return null;
  }
  return address;
}

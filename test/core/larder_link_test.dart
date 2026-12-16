import 'package:flutter_test/flutter_test.dart';
import 'package:larder/core/larder_link.dart';

void main() {
  test('a subscribe link gives its address', () {
    expect(
      subscribeAddress('larder://subscribe?url=https%3A%2F%2Fexample.com%2Fa%3Fb%3D1'),
      Uri.parse('https://example.com/a?b=1'),
    );
  });

  test('anything else gives nothing', () {
    for (final text in [
      'https://example.com/',
      'larder://other?url=https%3A%2F%2Fexample.com',
      'larder://subscribe',
      'larder://subscribe?url=file%3A%2F%2F%2Fetc%2Fpasswd',
      'larder://subscribe?url=javascript%3Aalert(1)',
      'larder://subscribe?url=https%3A%2F%2F',
      '',
    ]) {
      expect(subscribeAddress(text), isNull, reason: text);
    }
  });
}

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/features/extensions/extension_actions.dart';

void main() {
  test('a server that cannot be reached is told of in plain words', () {
    for (final said in [
      'Unable to resolve host "api.example.com": No address associated with '
          'hostname',
      'failed to connect to /1.2.3.4 (port 443) after 10000ms',
      'Connection reset',
      'timeout',
      'Read timed out',
      'unexpected end of stream on https://example.com/...',
    ]) {
      expect(
        extensionError(PlatformException(code: 'x', message: said)),
        contains('Check your internet'),
        reason: said,
      );
    }
  });

  test('what an extension says itself is left as it is', () {
    expect(
      extensionError(PlatformException(code: 'x', message: 'Sign in first')),
      'Sign in first',
    );
    expect(extensionError(StateError('Nothing found')), 'Nothing found');
  });
}

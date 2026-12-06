import 'package:atlas_core/atlas_core.dart';
import 'package:test/test.dart';

void main() {
  test('safeWebUri accepts web links and rejects everything dangerous', () {
    expect(safeWebUri('github.com/me').toString(), 'https://github.com/me');
    expect(safeWebUri('  http://x.io/a?b=1 ').toString(), 'http://x.io/a?b=1');
    expect(safeWebUri('https://sub.example.org:8443/p').toString(), 'https://sub.example.org:8443/p');
    expect(safeWebUri('localhost:3000').toString(), 'https://localhost:3000');
    for (final bad in [
      null, '', '   ', 'javascript:alert(1)', 'file:///etc/passwd', 'mailto:a@b.co', 'ftp://x.io',
      'intent://x#Intent;end', 'hello world', 'nodots', 'https://google.com@evil.com', 'data:text/html,hi', 'https://',
    ]) {
      expect(safeWebUri(bad), isNull, reason: '$bad');
    }
  });
}

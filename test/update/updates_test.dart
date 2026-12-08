import 'package:amn/update/updates.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('newer compares versions part by part', () {
    expect(Updates.newer('0.4.1', '0.4.0'), isTrue);
    expect(Updates.newer('0.10.0', '0.9.9'), isTrue);
    expect(Updates.newer('1.0.0', '0.99.0'), isTrue);
    expect(Updates.newer('0.4.0', '0.4.0'), isFalse);
    expect(Updates.newer('0.4.0', '0.4.1'), isFalse);
    expect(Updates.newer('0.4.1+18', '0.4.0'), isTrue);
  });

  test('a release needs its amn-<version>.apk asset', () {
    final r = Release.fromJson({
      'tag_name': 'v0.5.0',
      'body': 'Notes',
      'assets': [
        {'name': 'other.txt', 'browser_download_url': 'https://x/other.txt', 'size': 1},
        {'name': 'amn-0.5.0.apk', 'browser_download_url': 'https://x/amn-0.5.0.apk', 'size': 1234},
      ],
    })!;
    expect(r.version, '0.5.0');
    expect(r.url, 'https://x/amn-0.5.0.apk');
    expect(r.size, 1234);
    expect(Release.fromJson({'tag_name': 'v0.5.0', 'assets': []}), isNull);
  });
}

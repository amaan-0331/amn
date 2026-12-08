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

  test('release notes become plain lines, without the Install section', () {
    const notes = Release(version: '0.4.2', url: '', assetName: '', size: 0, notes: '''## New

- **Startup updates.** AMN asks when it starts.

## Changed

- Built with Flutter 3.50.

## Install

Download it below.
''');
    expect(notes.summary, ['• Startup updates. AMN asks when it starts.', '• Built with Flutter 3.50.']);
  });

  test('patch sections are read by number and kept out of the release notes', () {
    const r = Release(version: '0.6.0', url: '', assetName: '', size: 0, notes: '''## New

- Lines.

## Patch 2

- **Faster** People.
- Fixed a crash.

## Patch 1

- Fixed dates.

## Install

Download it below.
''');
    expect(r.summary, ['• Lines.']);
    expect(r.patches, {
      2: ['• Faster People.', '• Fixed a crash.'],
      1: ['• Fixed dates.'],
    });
  });

  group('changes', () {
    Release release(String version, {Map<int, String> patches = const {}}) => Release(
          version: version,
          url: '',
          assetName: 'amn-$version.apk',
          size: 0,
          notes: [
            '- $version notes',
            for (final MapEntry(:key, :value) in patches.entries) '## Patch $key\n\n- $value',
            '## Install\n\nDownload it below.',
          ].join('\n\n'),
        );
    final all = [
      release('0.6.0', patches: {1: '0.6.0 fix'}),
      release('0.4.0', patches: {1: '0.4.0 fix'}),
      release('0.5.0', patches: {1: '0.5.0 fix one', 2: '0.5.0 fix two'}),
    ];
    List<String> titles(List<Change> changes) => [for (final c in changes) c.title];

    test('a new version brings every version and patch since the installed one', () {
      final changes = Updates.changesSince(all, version: '0.4.0', patch: 0, upTo: '0.6.0');
      expect(titles(changes), [
        'AMN 0.6.0',
        'AMN 0.5.0 · patch 2',
        'AMN 0.5.0 · patch 1',
        'AMN 0.5.0',
        'AMN 0.4.0 · patch 1',
      ]);
      expect(changes.first.lines, ['• 0.6.0 notes']);
      expect(changes[1].lines, ['• 0.5.0 fix two']);
    });

    test('patches already running are left out', () {
      expect(titles(Updates.changesSince(all, version: '0.5.0', patch: 1, upTo: '0.6.0')), [
        'AMN 0.6.0',
        'AMN 0.5.0 · patch 2',
      ]);
    });

    test('a patch brings only this version\'s newer patches', () {
      expect(titles(Updates.changesSince(all, version: '0.5.0', patch: 0)), ['AMN 0.5.0 · patch 2', 'AMN 0.5.0 · patch 1']);
      expect(titles(Updates.changesSince(all, version: '0.5.0', patch: 2)), isEmpty);
      expect(titles(Updates.changesSince(all, version: '0.7.0', patch: 0)), isEmpty);
    });

    test('the newest release newer than the installed one is offered', () {
      expect(Updates.newest(all, after: '0.4.0')?.version, '0.6.0');
      expect(Updates.newest(all, after: '0.6.0'), isNull);
    });
  });
}

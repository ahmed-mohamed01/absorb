import 'dart:convert';

import 'package:absorb/services/fork/position_sync_chain.dart';
import 'package:flutter_test/flutter_test.dart';

String session(List<Map<String, dynamic>> tracks) =>
    jsonEncode({'audioTracks': tracks});

Map<String, dynamic> track(int id, double? duration, {String host = ''}) => {
  'contentUrl': '$host/api/items/3274/file/$id?asset=aud_x',
  if (duration != null) 'duration': duration,
};

void main() {
  const one = [(id: 39739, duration: 95900.0)];
  const two = [(id: 1, duration: 50000.0), (id: 2, duration: 45900.0)];

  test('a download of the indexed file fits', () {
    expect(downloadMismatch(session([track(39739, 95900)]), one), isNull);
    expect(downloadMismatch(session([track(39739, 95901.5)]), one), isNull);
  });

  test('an older recording does not, whatever its id', () {
    // The real case: the phone kept an 85,106 s download after the server's
    // audio was replaced with a 95,900 s one.
    expect(
      downloadMismatch(session([track(30001, 85106)]), one),
      contains('85106s'),
    );
    expect(
      downloadMismatch(session([track(39739, 85106)]), one),
      contains('85106s'),
    );
  });

  test('the same audio under a new file id still fits', () {
    expect(downloadMismatch(session([track(40000, 95900)]), one), isNull);
  });

  test('the file id decides only when a track has no length', () {
    expect(
      downloadMismatch(session([track(30001, null)]), one),
      contains('30001'),
    );
    expect(downloadMismatch(session([track(39739, null)]), one), isNull);
    expect(
      downloadMismatch(session([track(30001, 0)]), one),
      contains('30001'),
    );
    expect(
      downloadMismatch(session([track(30001, null, host: 'https://h')]), one),
      contains('30001'),
    );
  });

  test('every file of a book in several is checked', () {
    expect(
      downloadMismatch(session([track(1, 50000), track(2, 45900)]), two),
      isNull,
    );
    expect(
      downloadMismatch(session([track(1, 50000), track(2, 40000)]), two),
      startsWith('file 2'),
    );
  });

  test('another number of files does not fit', () {
    expect(
      downloadMismatch(session([track(39739, 95900)]), two),
      contains('1 files'),
    );
  });

  test('without tracks the book length decides', () {
    expect(
      downloadMismatch(jsonEncode({'duration': 85106.0}), one),
      contains('book is 85106s'),
    );
    expect(downloadMismatch(jsonEncode({'duration': 95900.0}), one), isNull);
    expect(downloadMismatch(jsonEncode({'audioTracks': []}), one), isNull);
  });

  test('nothing to go on is not a mismatch', () {
    expect(downloadMismatch(null, one), isNull);
    expect(downloadMismatch('not json', one), isNull);
    expect(
      downloadMismatch(
        jsonEncode({
          'audioTracks': ['x'],
        }),
        one,
      ),
      isNull,
    );
  });

  test('a kept copy says which files it was made for', () {
    expect(timingIndexVersionFiles('39777:9bf2|1057|39739:95900.0'), one);
    expect(timingIndexVersionFiles('1:a|2|1:50000.0,2:45900.0'), two);
    expect(timingIndexVersionFiles('1:a|b|c|2|1:50000.0'), [
      (id: 1, duration: 50000.0),
    ]);
    expect(timingIndexVersionFiles('garbage'), isNull);
    expect(timingIndexVersionFiles('1:a|2|x:y'), isNull);
  });

  test('a version reads back the audio files it was made from', () {
    final files = [(id: 11, duration: 4000.5), (id: 12, duration: 91899.5)];
    final v = timingIndexVersion(
      indexFileId: '7',
      indexVersion: '3',
      ebookFileId: '9',
      files: files,
    );
    expect(v, '7:3|9|11:4000.5,12:91899.5');
    expect(timingIndexVersionFiles(v), files);
  });

  group('a stale download in the sync model', () {
    const ebook = SyncChainEdition(formatName: 'EPUB e-book');
    const audio = SyncChainEdition(formatName: 'M4B audiobook');
    const stale = SyncChainIndex(
      status: EditionSyncIndexStatus.ready,
      on: true,
      staleDownload: true,
    );
    const fine = SyncChainIndex(status: EditionSyncIndexStatus.ready, on: true);
    SyncChainSnapshot snap(SyncChainIndex index) => SyncChainSnapshot(
      bookId: 3274,
      ebook: ebook,
      audiobook: audio,
      index: index,
      readAloudSlot: const SyncChainReadAloudSlot(
        entry: ReadAloudEntryAvailable(),
      ),
    );

    test(
      'the card says the download is out of date, with the switch off and locked',
      () {
        final c = editionSyncCard(snap(stale))!;
        expect(c.status.label, PositionSyncCopy.indexDownloadStale);
        expect(c.status.tone, ChainTone.warning);
        expect(c.status.detail, PositionSyncCopy.indexDetailDownloadStale);
        expect(c.on, isFalse);
        expect(c.locked, isTrue);
        expect(editionSyncCard(snap(fine))!.locked, isFalse);
      },
    );

    test('the sheet shows the index switch off and disabled', () {
      final row = buildSyncChain(
        snap(stale),
      ).rows.whereType<ChainConnectorRow>().first;
      expect(row.toggle!.on, isFalse);
      expect(row.toggle!.disabled, isTrue);
      expect(row.pill, PositionSyncCopy.indexDownloadStale);
    });

    test('no read-aloud is offered', () {
      final slot = buildSyncChain(
        snap(stale),
      ).rows.whereType<ChainReadAloudSlotRow>().single;
      expect(slot.action, isNull);
      expect(slot.secondary, isNull);
      expect(slot.note, PositionSyncCopy.slotAudioTextMismatch);
      final offered = buildSyncChain(
        snap(fine),
      ).rows.whereType<ChainReadAloudSlotRow>().single;
      expect(offered.action?.id, ChainActionId.createReadAloud);
    });

    test('the pair does not count as in sync', () {
      expect(countInSync(snap(stale)), 0);
      expect(countInSync(snap(fine)), 2);
    });
  });
}

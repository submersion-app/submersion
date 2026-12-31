import 'dart:io';
import 'dart:math';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks/hooks.dart';
import 'package:path/path.dart' as p;
import 'package:submersion_vision/src/ort/ort_release.dart';

import '../hook/build.dart' as hook;

/// The build hook's library step: the pinned archive is downloaded and read
/// only when a library is missing or changed, and every file is checked
/// against its pin.
void main() {
  late Directory shared;
  final library = [1, 2, 3, 4];
  final zip = ZipEncoder().encode(
    Archive()..addFile(ArchiveFile('lib/libort.so', library.length, library)),
  );

  OrtArchive archive({List<int>? zipBytes}) => OrtArchive(
    url: 'https://example.org/ort.zip',
    sha256: sha256.convert(zipBytes ?? zip).toString(),
    libraries: [
      OrtLibrary(
        assetName: 'src/ort/ort_native.dart',
        entry: 'lib/libort.so',
        sha256: sha256.convert(library).toString(),
      ),
    ],
  );

  setUp(() => shared = Directory.systemTemp.createTempSync('ort_hook_'));
  tearDown(() => shared.deleteSync(recursive: true));

  test('a library already in place needs no download', () async {
    Directory(p.join(shared.path, 'linux-x64')).createSync();
    File(
      p.join(shared.path, 'linux-x64', 'libort.so'),
    ).writeAsBytesSync(library);

    final files = await hook.ensureLibraries(
      archive(),
      shared,
      'linux-x64',
      fetch: (url, to) async => fail('nothing should be downloaded'),
    );

    expect(files.single.$2.readAsBytesSync(), library);
  });

  test('a missing library is taken out of the downloaded archive', () async {
    final fetched = <String>[];

    final files = await hook.ensureLibraries(
      archive(),
      shared,
      'linux-x64',
      fetch: (url, to) async {
        fetched.add(url);
        await to.writeAsBytes(zip);
      },
    );

    expect(fetched, ['https://example.org/ort.zip']);
    expect(files.single.$2.readAsBytesSync(), library);
    expect(
      shared
          .listSync(recursive: true)
          .where(
            (f) => f.path.endsWith('.part') || f.path.endsWith('.fetched'),
          ),
      isEmpty,
    );
  });

  test(
    'a download that does not match its pin fails and is not kept',
    () async {
      await expectLater(
        hook.ensureLibraries(
          archive(),
          shared,
          'linux-x64',
          fetch: (url, to) async => to.writeAsBytes([9, 9, 9]),
        ),
        throwsA(isA<BuildError>()),
      );
      expect(File(p.join(shared.path, 'ort.zip')).existsSync(), isFalse);
    },
  );

  test('a bad download never replaces or removes an archive another build '
      'already placed', () async {
    final placed = File(p.join(shared.path, 'ort.zip'));

    await expectLater(
      hook.ensureLibraries(
        archive(),
        shared,
        'linux-x64',
        fetch: (url, to) async {
          // Another build (Android builds each ABI at once) finishes its
          // download while this one is still fetching a corrupt copy.
          placed.writeAsBytesSync(zip);
          await to.writeAsBytes([9, 9, 9]);
        },
      ),
      throwsA(isA<BuildError>()),
    );
    expect(placed.readAsBytesSync(), zip);
    expect(
      shared.listSync().map((f) => p.basename(f.path)),
      unorderedEquals(['linux-x64', 'ort.zip']),
    );
  });

  test(
    'a download that cannot be moved into place is not left behind',
    () async {
      // A directory where the archive belongs makes the move fail.
      Directory(
        p.join(shared.path, 'ort.zip', 'held'),
      ).createSync(recursive: true);

      await expectLater(
        hook.ensureLibraries(
          archive(),
          shared,
          'linux-x64',
          fetch: (url, to) async => to.writeAsBytes(zip),
        ),
        throwsA(isA<FileSystemException>()),
      );
      expect(
        shared.listSync().where((f) => f.path.endsWith('.fetched')),
        isEmpty,
      );
    },
  );

  test('a download that stalls fails instead of hanging the build', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) {
      // Headers and a little of the body, then nothing more.
      request.response
        ..statusCode = HttpStatus.ok
        ..contentLength = 1000
        ..add([1, 2, 3]);
      request.response.flush();
    });
    final to = File(p.join(shared.path, 'ort.zip'));

    await expectLater(
      hook
          .fetchUrl(
            'http://127.0.0.1:${server.port}/ort.zip',
            to,
            idle: const Duration(milliseconds: 200),
          )
          .timeout(const Duration(seconds: 10)),
      throwsA(isA<InfraError>()),
    );
    expect(to.existsSync(), isFalse);
    expect(shared.listSync().where((f) => f.path.endsWith('.part')), isEmpty);
  });

  group('a refused download', () {
    // Answers each request with the next of [statuses], then the last again.
    Future<(String, List<int>)> serve(List<int> statuses) async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final sent = <int>[];
      server.listen((request) {
        final status = statuses[min(sent.length, statuses.length - 1)];
        sent.add(status);
        request.response.statusCode = status;
        if (status == HttpStatus.ok) request.response.add(zip);
        request.response.close();
      });
      return ('http://127.0.0.1:${server.port}/ort.zip', sent);
    }

    test('is tried again when the server is busy', () async {
      final (url, sent) = await serve([429, 503, 200]);
      final to = File(p.join(shared.path, 'ort.zip'));

      await hook.fetchUrl(url, to, backoff: const Duration(milliseconds: 1));

      expect(sent, [429, 503, 200]);
      expect(to.readAsBytesSync(), zip);
    });

    for (final (how, stalls) in [('cut off', false), ('stalled', true)]) {
      test('is tried again when the refusal itself is $how', () async {
        // Raw sockets, since HttpServer always sends the length it promised.
        final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(server.close);
        var requests = 0;
        server.listen((socket) {
          addTearDown(socket.destroy);
          socket.listen((_) async {
            requests++;
            if (requests > 1) {
              socket.write('HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok');
              return socket.flush();
            }
            socket.write('HTTP/1.1 503 Busy\r\nContent-Length: 99\r\n\r\nabc');
            await socket.flush();
            if (!stalls) socket.destroy();
          }, onError: (_) {});
        });
        final to = File(p.join(shared.path, 'ort.zip'));

        await hook.fetchUrl(
          'http://127.0.0.1:${server.port}/ort.zip',
          to,
          idle: const Duration(seconds: 1),
          backoff: const Duration(milliseconds: 1),
        );

        expect(requests, 2);
        expect(to.readAsStringSync(), 'ok');
      });
    }

    test('fails once every attempt is used', () async {
      final (url, sent) = await serve([429]);
      final to = File(p.join(shared.path, 'ort.zip'));

      await expectLater(
        hook.fetchUrl(
          url,
          to,
          attempts: 3,
          backoff: const Duration(milliseconds: 1),
        ),
        throwsA(
          isA<InfraError>().having(
            (e) => e.message,
            'message',
            contains('HTTP 429 (attempt 3 of 3)'),
          ),
        ),
      );
      expect(sent, [429, 429, 429]);
      expect(to.existsSync(), isFalse);
    });

    test('is not tried again when the file is missing', () async {
      final (url, sent) = await serve([404, 200]);

      await expectLater(
        hook.fetchUrl(
          url,
          File(p.join(shared.path, 'ort.zip')),
          backoff: const Duration(milliseconds: 1),
        ),
        throwsA(isA<InfraError>()),
      );
      expect(sent, [404]);
    });

    test('waits twice as long each time, about a minute in all', () {
      final waits = [
        for (var attempt = 1; attempt < hook.fetchAttempts; attempt++)
          hook.waitAfter(attempt, hook.fetchBackoff).inSeconds,
      ];
      expect(waits, [1, 2, 4, 8, 16, 32]);
    });
  });

  test('temporary files are named for the process, so two builds at once '
      'never share one', () {
    final target = File(p.join(shared.path, 'ort.zip'));
    expect(hook.partFile(target).path, '${target.path}.$pid.part');
  });
}

// Encrypted database files in the `schema` and `explain` commands.
//
// The default build has plain sqlite: the tests that need encryption are
// skipped there and run by tool/check_encryption.sh, which builds the
// package with `hooks: user_defines: sqlite3: source: sqlite3mc`. That
// script sets QUERY_DOCTOR_EXPECT_SQLITE3MC, so they cannot be skipped by
// mistake.
import 'dart:convert';
import 'dart:io';

import 'package:drift_query_doctor/src/cli/cli.dart';
import 'package:drift_query_doctor/src/cli/encryption.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

/// Test-only keys, not secrets.
const _key = 'correct horse battery staple';
const _fixtureKey = 'fixture-key';

/// `test/fixtures/encrypted.db`: written once with sqlite3mc's default
/// cipher (chacha20) and [_fixtureKey]; tables `recipes` and `steps`.
const _fixture = 'test/fixtures/encrypted.db';

bool get _hasSqlite3mc {
  final db = sqlite3.openInMemory();
  try {
    return cipherLibrary(db) == CipherLibrary.sqlite3mc;
  } finally {
    db.close();
  }
}

Future<({int code, String out, String err})> cli(
  List<String> args, {
  Map<String, String> env = const {},
}) async {
  final out = StringBuffer(), err = StringBuffer();
  final code = await runCli(args, out: out, err: err, environment: env);
  final r = (code: code, out: out.toString(), err: err.toString());
  // The key is never printed, whatever happens.
  for (final secret in [_key, _fixtureKey, '00112233']) {
    expect(r.out, isNot(contains(secret)));
    expect(r.err, isNot(contains(secret)));
  }
  return r;
}

void main() {
  final mc = _hasSqlite3mc;
  final expectMc = Platform.environment['QUERY_DOCTOR_EXPECT_SQLITE3MC'] == '1';
  final needsMc = mc
      ? false
      : 'needs a sqlite3mc build: tool/check_encryption.sh';
  final needsPlain = mc ? 'needs a plain sqlite build' : false;

  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('query_doctor_key_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('the build is the one the script asked for', () {
    expect(mc, expectMc);
  });

  group('any build', () {
    test('an encrypted file without a key: exit 65, no stack trace', () async {
      final r = await cli(['schema', _fixture]);
      expect(r.code, 65);
      expect(
        r.err.trim(),
        'Could not open $_fixture: wrong key, wrong cipher, or not a database',
      );
      expect(r.out, isEmpty);
    });

    test('a file that is no database: the same message', () async {
      final path = '${tmp.path}/junk.db';
      File(path).writeAsBytesSync(List.generate(4096, (i) => i * 7 % 251));
      final r = await cli(['explain', path, 'SELECT 1']);
      expect(r.code, 65);
      expect(r.err, contains('wrong key, wrong cipher, or not a database'));
    });

    test('--key-env names an unset variable', () async {
      final r = await cli(['schema', _fixture, '--key-env', 'NOPE_KEY']);
      expect(r.code, 64);
      expect(r.err, contains('Environment variable NOPE_KEY is not set'));
    });

    test('usage: one key only, --cipher needs a key, bad values', () async {
      expect(
        (await cli([
          'schema',
          _fixture,
          '--key',
          _key,
          '--hex-key',
          'ab',
        ])).code,
        64,
      );
      expect(
        (await cli(['schema', _fixture, '--cipher', 'sqlcipher'])).code,
        64,
      );
      expect(
        (await cli(['schema', _fixture, '--key', _key, '--legacy', 'x'])).code,
        64,
      );
      final hex = await cli(['schema', _fixture, '--hex-key', '0011223']);
      expect(hex.code, 64);
      expect(hex.err, contains('--hex-key must be an even number'));
    });

    test('Unlock.toString hides the key', () {
      expect(const Unlock(key: _key).toString(), isNot(contains(_key)));
    });
  });

  group('plain sqlite build', () {
    test('a key with no encryption available: exit 65, no fallback', () async {
      final r = await cli(
        ['schema', _fixture, '--key-env', 'QD_KEY'],
        env: {'QD_KEY': _fixtureKey},
      );
      expect(r.code, 65);
      expect(r.err.trim(), noEncryptionMessage);
      expect(r.out, isEmpty);
    }, skip: needsPlain);
  });

  group('sqlite3mc build', () {
    String write(String name, List<String> pragmas) {
      final path = '${tmp.path}/$name.db';
      final db = sqlite3.open(path);
      for (final p in pragmas) {
        db.execute(p);
      }
      db.execute('''
        CREATE TABLE recipes (id INTEGER PRIMARY KEY, cuisine TEXT);
        CREATE TABLE steps (id INTEGER PRIMARY KEY, recipe_id INTEGER,
          position INTEGER);
        INSERT INTO recipes (cuisine) VALUES ('thai');
      ''');
      db.close();
      return path;
    }

    List<String> tables(String json) => [
      for (final t in (jsonDecode(json) as Map)['tables'] as List)
        (t as Map)['name'] as String,
    ];

    test(
      'round trip with the default cipher, key from the environment',
      () async {
        final path = write('default', ["PRAGMA key = '$_key'"]);
        expect(
          File(path).readAsBytesSync().take(6),
          isNot(utf8.encode('SQLite')),
        );

        final r = await cli(
          ['schema', path, '-f', 'json', '--key-env', 'QD_KEY'],
          env: {'QD_KEY': _key},
        );
        expect(r.code, 0, reason: r.err);
        expect(tables(r.out), ['recipes', 'steps']);
        expect(r.out, isNot(contains(_key)));

        final withKey = await cli(['schema', path, '--key', _key]);
        expect(withKey.out, startsWith('erDiagram'));
      },
      skip: needsMc,
    );

    test('the committed fixture opens with its key', () async {
      final r = await cli([
        'schema',
        _fixture,
        '-f',
        'json',
        '--key',
        _fixtureKey,
      ]);
      expect(r.code, 0, reason: r.err);
      expect(tables(r.out), ['recipes', 'steps']);
    }, skip: needsMc);

    test('SQLCipher 4 files: --cipher sqlcipher --legacy 4', () async {
      final path = write('sqlcipher', [
        "PRAGMA cipher = 'sqlcipher'",
        'PRAGMA legacy = 4',
        "PRAGMA key = '$_key'",
      ]);
      final r = await cli([
        'schema', path, '-f', 'json', //
        '--cipher', 'sqlcipher', '--legacy', '4', '--key', _key,
      ]);
      expect(r.code, 0, reason: r.err);
      expect(tables(r.out), ['recipes', 'steps']);

      // Without --cipher, sqlite3mc's default cipher cannot read it.
      final wrong = await cli(['schema', path, '--key', _key]);
      expect(wrong.code, 65);
      expect(wrong.err, contains('wrong key, wrong cipher, or not a database'));
    }, skip: needsMc);

    test('a raw key with --hex-key', () async {
      final path = write('hex', ["PRAGMA hexkey = '00112233445566778899'"]);
      final r = await cli([
        'schema', path, '-f', 'json', '--hex-key', '00112233445566778899', //
      ]);
      expect(r.code, 0, reason: r.err);
      expect(tables(r.out), ['recipes', 'steps']);
    }, skip: needsMc);

    test('a wrong key: exit 65 with the message, never the key', () async {
      final path = write('wrong', ["PRAGMA key = '$_key'"]);
      final r = await cli(['schema', path, '--key', 'not the key']);
      expect(r.code, 65);
      expect(
        r.err.trim(),
        'Could not open $path: wrong key, wrong cipher, or not a database',
      );
      expect(r.err, isNot(contains('not the key')));
    }, skip: needsMc);

    test('explain --with-index on an encrypted file', () async {
      final path = write('explain', ["PRAGMA key = '$_key'"]);
      final r = await cli(
        [
          'explain', path, 'SELECT * FROM steps WHERE recipe_id = ?', //
          '--with-index', 'CREATE INDEX steps_recipe_id ON steps (recipe_id)',
          '--key-env', 'QD_KEY', '-f', 'json', '--fail',
        ],
        env: {'QD_KEY': _key},
      );
      expect(r.code, 0, reason: r.err);
      final json = jsonDecode(r.out) as Map<String, Object?>;
      expect((json['before']! as Map)['issues'], hasLength(1));
      expect((json['after']! as Map)['issues'], isEmpty);
      expect(r.out, isNot(contains(_key)));
    }, skip: needsMc);
  });

  test('--with-index copies the schema and statistics, not the rows', () {
    final path = '${tmp.path}/stats.db';
    final src = sqlite3.open(path)
      ..execute('''
        CREATE TABLE steps (id INTEGER PRIMARY KEY, recipe_id INTEGER);
        CREATE INDEX steps_recipe_id ON steps (recipe_id);
        CREATE VIEW first_steps AS SELECT * FROM steps WHERE id = 1;
        INSERT INTO steps (recipe_id) VALUES (1), (1), (2);
        ANALYZE;
      ''');
    addTearDown(src.close);
    final copy = planCopy(src);
    addTearDown(copy.close);
    expect(copy.select('SELECT count(*) AS n FROM steps').first['n'], 0);
    expect(
      copy.select("SELECT name FROM sqlite_schema WHERE type = 'view'"),
      hasLength(1),
    );
    expect(
      copy.select('SELECT tbl, idx, stat FROM sqlite_stat1'),
      src.select('SELECT tbl, idx, stat FROM sqlite_stat1'),
    );
  });
}

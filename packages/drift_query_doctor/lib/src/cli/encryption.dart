// Not exported: the CLI's internals, documented by its --help.
// ignore_for_file: public_member_api_docs

import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:sqlite3/sqlite3.dart';

import 'cli.dart';

/// How to unlock an encrypted database file. Never printed: [toString] hides
/// the key.
class Unlock {
  const Unlock({this.key, this.hexKey, this.cipher, this.legacy});

  final String? key;
  final String? hexKey;
  final String? cipher;
  final int? legacy;

  @override
  String toString() => 'Unlock(cipher: $cipher, legacy: $legacy, key: ***)';
}

/// The message when a key is given but sqlite has no encryption.
const noEncryptionMessage =
    'This sqlite has no encryption. Run the command from a package whose '
    'pubspec sets hooks: user_defines: sqlite3: source: sqlite3mc, or add '
    'that to your app.';

/// Which encryption the loaded sqlite library has.
enum CipherLibrary { none, sqlite3mc, sqlcipher }

/// The library's encryption, asked of [db]. Use an in-memory database: on
/// an encrypted file, preparing any statement reads its schema, which fails
/// before the key is set.
CipherLibrary cipherLibrary(Database db) {
  try {
    db.select('SELECT sqlite3mc_version()');
    return CipherLibrary.sqlite3mc;
  } on SqliteException {
    // Not SQLite3MultipleCiphers; maybe SQLCipher.
  }
  try {
    if (db.select('PRAGMA cipher_version').isNotEmpty) {
      return CipherLibrary.sqlcipher;
    }
  } on SqliteException {
    // Neither.
  }
  return CipherLibrary.none;
}

/// Options shared by commands that open a database file.
extension KeyOptions on Command<int> {
  void addKeyOptions() {
    argParser
      ..addOption(
        'key-env',
        help:
            'Read the passphrase from this environment variable. Preferred: '
            'it stays out of shell history.',
        valueHelp: 'VAR',
      )
      ..addOption(
        'key',
        help:
            'Passphrase of an encrypted database. Needs a sqlite3mc build; '
            'see the README.',
        valueHelp: 'passphrase',
      )
      ..addOption(
        'hex-key',
        help: 'Raw key of an encrypted database, as hex.',
        valueHelp: 'hex',
      )
      ..addOption(
        'cipher',
        help:
            'Cipher of the file, sent as PRAGMA cipher before the key: '
            'sqlcipher, chacha20, aes256cbc, aes128cbc, rc4, ascon128, '
            'aegis. Default: the library default (chacha20 for sqlite3mc).',
        valueHelp: 'name',
      )
      ..addOption(
        'legacy',
        help:
            'Cipher version, sent as PRAGMA legacy, e.g. 4 for files from '
            'SQLCipher 4 (sqlcipher_flutter_libs).',
        valueHelp: 'n',
      );
  }

  /// The unlock options, or null if no key was given.
  Unlock? unlock(Map<String, String> environment) {
    final args = argResults!;
    final env = args.option('key-env');
    final given = [
      if (args.option('key') != null) '--key',
      if (args.option('hex-key') != null) '--hex-key',
      if (env != null) '--key-env',
    ];
    if (given.length > 1) {
      throw UsageException('Give only one of ${given.join(', ')}.', usage);
    }
    final legacyText = args.option('legacy');
    final legacy = legacyText == null ? null : int.tryParse(legacyText);
    if (legacyText != null && (legacy == null || legacy < 0)) {
      throw UsageException('--legacy must be a whole number.', usage);
    }
    final cipher = args.option('cipher');
    if (cipher != null && !RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(cipher)) {
      throw UsageException('--cipher must be a cipher name.', usage);
    }
    if (given.isEmpty) {
      if (cipher != null || legacy != null) {
        throw UsageException(
          '--cipher and --legacy need a key: --key-env, --key or --hex-key.',
          usage,
        );
      }
      return null;
    }

    var key = args.option('key');
    final hexKey = args.option('hex-key');
    if (env != null) {
      key = environment[env];
      if (key == null || key.isEmpty) {
        throw CliError(
          ExitCode.usage,
          'Environment variable $env is not set or empty.',
        );
      }
    }
    if (hexKey != null && !RegExp(r'^(?:[0-9A-Fa-f]{2})+$').hasMatch(hexKey)) {
      throw UsageException(
        '--hex-key must be an even number of hex digits.',
        usage,
      );
    }
    return Unlock(key: key, hexKey: hexKey, cipher: cipher, legacy: legacy);
  }
}

String _quote(String s) => "'${s.replaceAll("'", "''")}'";

/// Sends [unlock]'s pragmas to [db]: cipher and legacy, then the key. Fails
/// with [ExitCode.data] if the library has no encryption. Error messages
/// never contain the key.
void applyUnlock(Database db, Unlock unlock, String label) {
  final probe = sqlite3.openInMemory();
  final CipherLibrary library;
  try {
    library = cipherLibrary(probe);
  } finally {
    probe.close();
  }
  if (library == CipherLibrary.none) {
    throw CliError(ExitCode.data, noEncryptionMessage);
  }
  final pragmas = <String>[
    if (library == CipherLibrary.sqlite3mc) ...[
      if (unlock.cipher case final c?) 'PRAGMA cipher = ${_quote(c)}',
      if (unlock.legacy case final l?) 'PRAGMA legacy = $l',
    ] else ...[
      // SQLCipher has one cipher; its versions are "compatibility".
      if (unlock.legacy case final l?) 'PRAGMA cipher_compatibility = $l',
    ],
  ];
  if (library == CipherLibrary.sqlcipher &&
      unlock.cipher != null &&
      unlock.cipher!.toLowerCase() != 'sqlcipher') {
    throw CliError(
      ExitCode.data,
      'This sqlite is SQLCipher, which only reads the sqlcipher cipher. Use '
      'a sqlite3mc build for ${unlock.cipher}.',
    );
  }
  for (final p in pragmas) {
    try {
      db.execute(p);
    } on SqliteException catch (e) {
      throw CliError(ExitCode.data, '$p failed for $label: ${e.message}');
    }
  }
  try {
    db.execute(
      unlock.hexKey != null
          ? 'PRAGMA hexkey = ${_quote(unlock.hexKey!)}'
          : 'PRAGMA key = ${_quote(unlock.key!)}',
    );
  } on SqliteException {
    // The exception's text would include the statement, and so the key.
    throw CliError(ExitCode.data, 'Could not set the key for $label.');
  }
}

/// Opens [path] read-only and, with [unlock], decrypts it; then checks the
/// file is readable. A wrong key, a wrong cipher, a missing key and a file
/// that is no database all fail with [ExitCode.data], never a stack trace.
Database openDatabase(String path, Unlock? unlock) {
  if (!File(path).existsSync()) {
    throw CliError(ExitCode.noInput, 'No such database file: $path');
  }
  final Database db;
  try {
    db = sqlite3.open(path, mode: OpenMode.readOnly);
  } on SqliteException catch (e) {
    throw CliError(ExitCode.data, 'Cannot open $path: ${e.message}');
  }
  try {
    if (unlock != null) applyUnlock(db, unlock, path);
    // The first read decrypts page 1: this is where a wrong key shows.
    db.select('SELECT count(*) FROM sqlite_schema');
    return db;
  } on SqliteException catch (e) {
    db.close();
    if (e.resultCode == 26 || e.extendedResultCode == 26) {
      throw CliError(
        ExitCode.data,
        'Could not open $path: wrong key, wrong cipher, or not a database',
      );
    }
    throw CliError(ExitCode.data, 'Cannot open $path: ${e.message}');
  } on Object {
    db.close();
    rethrow;
  }
}

/// A plain in-memory database with [db]'s schema and planner statistics
/// (`sqlite_stat1`), to try statements such as `CREATE INDEX` on.
///
/// Query plans depend only on those, never on the rows, so no data is
/// copied: nothing decrypted leaves the file's connection. A full copy
/// would not work for encrypted files anyway: SQLite3MultipleCiphers
/// refuses the backup API between an encrypted and a plain database,
/// `VACUUM INTO` an in-memory target, and keys on in-memory databases.
Database planCopy(Database db) {
  final copy = sqlite3.openInMemory();
  try {
    // Shadow tables (an FTS5 table's `_data`, `_idx`, ...) are made again
    // by their virtual table, so copying them too would fail.
    final rows = db.select(
      "SELECT type, sql FROM sqlite_schema WHERE sql IS NOT NULL "
      "AND name NOT LIKE 'sqlite\\_%' ESCAPE '\\' "
      "AND name NOT IN "
      "(SELECT name FROM pragma_table_list WHERE type = 'shadow')",
    );
    // Tables first, then what depends on them.
    const order = {'table': 0, 'index': 1, 'view': 2, 'trigger': 3};
    final statements = [
      for (final r in rows) (order[r['type']] ?? 4, r['sql']! as String),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    for (final (_, sql) in statements) {
      copy.execute(sql);
    }
    final hasStats = db
        .select("SELECT 1 FROM sqlite_schema WHERE name = 'sqlite_stat1'")
        .isNotEmpty;
    if (hasStats) {
      copy
        ..execute('ANALYZE')
        ..execute('DELETE FROM sqlite_stat1');
      final insert = copy.prepare(
        'INSERT INTO sqlite_stat1 (tbl, idx, stat) VALUES (?, ?, ?)',
      );
      for (final r in db.select('SELECT tbl, idx, stat FROM sqlite_stat1')) {
        insert.execute([r['tbl'], r['idx'], r['stat']]);
      }
      insert.close();
      // Load the copied statistics into the planner.
      copy.execute('ANALYZE sqlite_schema');
    }
    return copy;
  } on SqliteException catch (e) {
    copy.close();
    throw CliError(
      ExitCode.data,
      'Could not copy the schema into memory: ${e.message}',
    );
  }
}

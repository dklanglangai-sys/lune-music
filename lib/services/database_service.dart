import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'storage_service.dart';

/// SQLite-backed store for the music library (tracks, playlists, favorites,
/// blacklist and scan folders).
///
/// Chosen over the previous single JSON file because the library is the
/// largest and most frequently-queried dataset: SQLite gives atomic writes,
/// per-row updates and indexed lookups, and the file lives in the app's own
/// support directory so it survives app upgrades unchanged.
///
/// On desktop and in tests the FFI implementation is used; on Android/iOS the
/// native `sqflite` driver is used.
class DatabaseService {
  DatabaseService(this.storage);

  final StorageService storage;

  /// Underlying connection, or null until [init] succeeds. May be shared with
  /// other [DatabaseService] instances that target the same file (see
  /// [_openShared]).
  Database? _db;

  /// Whether this instance currently holds a reference to a shared connection.
  bool _ownsReference = false;

  Database get db {
    final d = _db;
    if (d == null) throw StateError('DatabaseService.init() has not been called');
    return d;
  }

  bool get isOpen => _db != null;

  /// Lazily-initialised map of file path -> shared connection + reference count.
  ///
  /// sqflite caches a single underlying [Database] per path per isolate, so two
  /// [DatabaseService] instances pointing at the same `lune.db` file would
  /// otherwise share one connection and closing either would break the other
  /// (this is exactly what the tests exercise: a "reloaded" controller and the
  /// original controller both open the same temp database). Sharing the
  /// connection explicitly and closing it only when the last reference is
  /// released avoids that footgun.
  static final Map<String, _SharedConnection> _shared = {};

  Future<void> init() async {
    if (_db != null) return;
    // On Windows/macOS/Linux (and in tests) use the bundled FFI implementation.
    if (!kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }
    // A file-backed database under the storage root. It lives in the app's own
    // support directory, so it survives app upgrades unchanged.
    final path = p.join(storage.rootDir.path, 'lune.db');
    final conn = await _openShared(path);
    _db = conn.db;
    _ownsReference = true;
  }

  Future<_SharedConnection> _openShared(String path) async {
    final existing = _shared[path];
    if (existing != null) {
      existing.refs++;
      return existing;
    }
    final db = await openDatabase(
      path,
      version: 3,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) async {
        await _createSchema(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute('ALTER TABLE tracks ADD COLUMN translation TEXT');
          await db.execute('''
            CREATE TABLE IF NOT EXISTS search_history (
              query TEXT PRIMARY KEY,
              used_at_ms INTEGER NOT NULL
            )
          ''');
        }
        if (oldVersion < 3) {
          await db.execute('ALTER TABLE tracks ADD COLUMN file_size INTEGER');
          await db.execute('ALTER TABLE tracks ADD COLUMN year INTEGER');
          await db.execute('ALTER TABLE tracks ADD COLUMN play_count INTEGER NOT NULL DEFAULT 0');
        }
      },
    );
    final conn = _SharedConnection(db);
    _shared[path] = conn;
    return conn;
  }

  Future<void> _createSchema(Database db) async {
    await db.execute('''
      CREATE TABLE tracks (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        artist TEXT NOT NULL,
        album TEXT NOT NULL,
        duration_ms INTEGER,
        cover_path TEXT,
        artwork_url TEXT,
        lyric TEXT,
        translation TEXT,
        origin TEXT NOT NULL,
        file_path TEXT,
        platform TEXT,
        track_number INTEGER,
        added_at_ms INTEGER,
        file_size INTEGER,
        year INTEGER,
        play_count INTEGER NOT NULL DEFAULT 0,
        extra TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE playlists (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        description TEXT NOT NULL,
        created_at_ms INTEGER NOT NULL,
        updated_at_ms INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE playlist_tracks (
        playlist_id TEXT NOT NULL,
        track_id TEXT NOT NULL,
        position INTEGER NOT NULL,
        PRIMARY KEY (playlist_id, track_id)
      )
    ''');
    await db.execute('''
      CREATE TABLE favorites (
        track_id TEXT PRIMARY KEY,
        position INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE blacklist (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        artist TEXT NOT NULL,
        file_path TEXT,
        platform TEXT,
        added_at_ms INTEGER
      )
    ''');
    await db.execute('''
      CREATE TABLE folders (
        path TEXT PRIMARY KEY
      )
    ''');
    await db.execute('''
      CREATE TABLE kv (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE search_history (
        query TEXT PRIMARY KEY,
        used_at_ms INTEGER NOT NULL
      )
    ''');
    await db.execute('CREATE INDEX idx_tracks_title ON tracks(title)');
    await db.execute('CREATE INDEX idx_tracks_artist ON tracks(artist)');
    await db.execute('CREATE INDEX idx_playlist_tracks ON playlist_tracks(playlist_id)');
  }

  Future<void> close() async {
    final d = _db;
    _db = null;
    if (d == null) return;
    if (!_ownsReference) return; // never acquired a reference (init not run)
    _ownsReference = false;
    final path = p.join(storage.rootDir.path, 'lune.db');
    final conn = _shared[path];
    if (conn == null) return;
    conn.refs--;
    if (conn.refs > 0) return; // other holders still using it
    _shared.remove(path);
    await conn.db.close();
  }

  // ----------------------------------------------------------- Key-value API

  /// Reads a JSON-encoded value from the kv table (used for small settings
  /// blobs that don't warrant a dedicated schema).
  Future<String?> readKv(String key) async {
    final rows = await db.query('kv', where: 'key = ?', whereArgs: [key], limit: 1);
    if (rows.isEmpty) return null;
    return rows.first['value'] as String?;
  }

  Future<void> writeKv(String key, String value) async {
    await db.insert('kv', {'key': key, 'value': value},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }
}

/// A single open [Database] for one file path, shared by reference count.
class _SharedConnection {
  _SharedConnection(this.db);

  final Database db;
  int refs = 1;
}

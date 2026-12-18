import 'dart:convert';

import 'package:drift/drift.dart';

import '../contracts.dart';
import 'media_scanner.dart';

/// Explicit SQL through Drift keeps all migrations and invariants together.
/// Only constants appear as SQL; every user- or file-derived value is bound.
class Catalog extends GeneratedDatabase {
  Catalog(super.executor);

  @override
  int get schemaVersion => 1;
  @override
  Iterable<TableInfo> get allTables => const [];

  static const _v1 = [
    '''CREATE TABLE tracks (
      id TEXT PRIMARY KEY NOT NULL,
      fingerprint TEXT UNIQUE NOT NULL,
      title TEXT NOT NULL, artist TEXT NOT NULL, album TEXT NOT NULL,
      genre TEXT NOT NULL, year INTEGER, bitrate INTEGER, sample_rate INTEGER,
      duration_ms INTEGER NOT NULL, cover TEXT, envelope BLOB,
      added_at INTEGER NOT NULL
    )''',
    '''CREATE TABLE roots (
      id TEXT PRIMARY KEY NOT NULL, name TEXT NOT NULL
    )''',
    // The empty root denotes an explicit import, not a watched folder.
    "INSERT INTO roots(id, name) VALUES ('', '')",
    '''CREATE TABLE locations (
      root TEXT NOT NULL REFERENCES roots(id) ON DELETE CASCADE,
      uri TEXT NOT NULL,
      track_id TEXT NOT NULL REFERENCES tracks(id) ON DELETE CASCADE,
      bytes INTEGER NOT NULL, modified INTEGER NOT NULL,
      PRIMARY KEY(root, uri)
    )''',
    'CREATE INDEX lookup_track ON locations(track_id)',
    'CREATE INDEX lookup_uri ON locations(uri)',
    '''CREATE TABLE exclusions (
      root TEXT NOT NULL REFERENCES roots(id) ON DELETE CASCADE,
      uri TEXT NOT NULL, PRIMARY KEY(root, uri)
    )''',
    '''CREATE TABLE favorites (
      track_id TEXT PRIMARY KEY NOT NULL REFERENCES tracks(id) ON DELETE CASCADE
    )''',
    '''CREATE TABLE plays (
      event INTEGER PRIMARY KEY, at_ms INTEGER NOT NULL,
      track_id TEXT NOT NULL REFERENCES tracks(id) ON DELETE CASCADE
    )''',
    '''CREATE TABLE playlists (
      id TEXT PRIMARY KEY NOT NULL, name TEXT NOT NULL CHECK(length(trim(name))>0)
    )''',
    '''CREATE TABLE members (
      playlist TEXT NOT NULL REFERENCES playlists(id) ON DELETE CASCADE,
      position INTEGER NOT NULL,
      track_id TEXT NOT NULL REFERENCES tracks(id) ON DELETE CASCADE,
      PRIMARY KEY(playlist, position), UNIQUE(playlist, track_id)
    )''',
    'CREATE TABLE prefs (key TEXT PRIMARY KEY NOT NULL, json TEXT NOT NULL)',
  ];

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (_) => transaction(() async {
      for (final sql in _v1) {
        await customStatement(sql);
      }
    }),
    beforeOpen: (_) async {
      await customStatement('PRAGMA foreign_keys = ON');
      await customStatement('PRAGMA busy_timeout = 3000');
    },
  );

  // Disk thumbnails, not album images, are referenced by the in-memory list.
  // Common writes (e.g. a play or favourite) should not reload 10k tracks.
  List<Track>? _cache;

  Future<List<Track>> _loadTracks() async {
    if (_cache case final cached?) return cached;
    final result = <Track>[];
    // Fetch in bounded chunks and yield to the Flutter scheduler in between.
    var after = 0;
    while (true) {
      final rows = await customSelect(
        '''
        SELECT t.rowid AS n, t.*, (
          SELECT l.uri FROM locations l WHERE l.track_id=t.id
          ORDER BY l.root = '' DESC, l.rowid DESC LIMIT 1
        ) AS chosen_uri FROM tracks t
        WHERE t.rowid > ? ORDER BY t.rowid ASC LIMIT 256
      ''',
        variables: [Variable.withInt(after)],
      ).get();
      for (final row in rows) {
        after = row.read<int>('n');
        final uri = row.readNullable<String>('chosen_uri');
        if (uri == null) continue;
        final packed = row.readNullable<Uint8List>('envelope');
        result.add(
          Track(
            id: row.read<String>('id'),
            uri: uri,
            title: row.read<String>('title'),
            artist: row.read<String>('artist'),
            album: row.read<String>('album'),
            genre: row.read<String>('genre'),
            year: row.readNullable<int>('year'),
            bitrate: row.readNullable<int>('bitrate'),
            sampleRate: row.readNullable<int>('sample_rate'),
            duration: Duration(milliseconds: row.read<int>('duration_ms')),
            artworkPath: row.readNullable<String>('cover'),
            addedAt: row.read<int>('added_at'),
            waveform: packed == null
                ? const []
                : List<double>.unmodifiable(packed.map((v) => v / 255)),
          ),
        );
      }
      if (rows.length < 256) break;
      await Future<void>.delayed(Duration.zero);
    }
    return _cache = List.unmodifiable(result);
  }

  Future<List<MusicFolder>> folders() async => [
    for (final row in await customSelect(
      "SELECT id, name FROM roots WHERE id <> '' ORDER BY rowid",
    ).get())
      MusicFolder(id: row.read('id'), name: row.read('name')),
  ];

  Future<LibrarySnapshot> snapshot() => transaction(() async {
    final tracks = await _loadTracks();
    final favorites = await customSelect(
      'SELECT track_id FROM favorites',
    ).get();
    final history = await customSelect('''
        SELECT track_id FROM plays GROUP BY track_id ORDER BY max(event) DESC
    ''').get();
    final playlists = await customSelect(
      'SELECT * FROM playlists ORDER BY rowid',
    ).get();
    final members = await customSelect(
      'SELECT playlist, track_id FROM members ORDER BY playlist, position',
    ).get();
    final ids = <String, List<String>>{};
    for (final r in members) {
      (ids[r.read<String>('playlist')] ??= []).add(r.read('track_id'));
    }
    final prefs = <String, Object?>{};
    for (final row in await customSelect('SELECT * FROM prefs').get()) {
      try {
        prefs[row.read('key')] = jsonDecode(row.read<String>('json'));
      } on FormatException {
        // A malformed preference doesn't make the local library inaccessible.
      }
    }
    return LibrarySnapshot(
      tracks: tracks,
      folders: List.unmodifiable(await folders()),
      playlists: List.unmodifiable([
        for (final row in playlists)
          Playlist(
            id: row.read('id'),
            name: row.read('name'),
            trackIds: List.unmodifiable(
              ids[row.read<String>('id')] ?? const [],
            ),
          ),
      ]),
      favorites: Set.unmodifiable(
        favorites.map((r) => r.read<String>('track_id')),
      ),
      history: List.unmodifiable(
        history.map((r) => r.read<String>('track_id')),
      ),
      preferences: Map.unmodifiable(prefs),
    );
  });

  Future<void> play(String id) => transaction(() async {
    await customStatement('INSERT INTO plays(at_ms,track_id) VALUES(?,?)', [
      DateTime.now().millisecondsSinceEpoch,
      id,
    ]);
    await customStatement(
      'DELETE FROM plays WHERE event <= (SELECT max(event) FROM plays) - 1000',
    );
  });

  Future<void> storePlaylist(Playlist p) => transaction(() async {
    await customStatement(
      '''
        INSERT INTO playlists(id, name) VALUES(?,?)
        ON CONFLICT(id) DO UPDATE SET name=excluded.name
    ''',
      [p.id, p.name.trim()],
    );
    await customStatement('DELETE FROM members WHERE playlist=?', [p.id]);
    await batch((b) {
      for (final (index, id) in p.trackIds.indexed) {
        b.customStatement(
          'INSERT INTO members(playlist,position,track_id) VALUES(?,?,?)',
          [p.id, index, id],
        );
      }
    });
  });

  Future<void> preferences(Map<String, Object?> values) => batch((b) {
    for (final item in values.entries) {
      b.customStatement('INSERT OR REPLACE INTO prefs(key,json) VALUES(?,?)', [
        item.key,
        jsonEncode(item.value),
      ]);
    }
  });

  Future<Map<String, (int, int)?>> known(String root) async {
    final v = [Variable.withString(root)];
    final rows = await customSelect(
      'SELECT uri, bytes, modified FROM locations WHERE root=?',
      variables: v,
    ).get();
    final excluded = await customSelect(
      'SELECT uri FROM exclusions WHERE root=?',
      variables: v,
    ).get();
    return {
      for (final row in rows)
        row.read<String>('uri'): (
          row.read<int>('bytes'),
          row.read<int>('modified'),
        ),
      for (final row in excluded) row.read<String>('uri'): null,
    };
  }

  // Distinguish a new track, a different reference to existing bytes and a
  // same-path re-tag. Preserve the stable id, playlist order and favourites
  // when metadata changes at the only location of an existing track.
  Future<bool> _put(String root, MediaEntry e, Track t) async {
    final existing = await customSelect(
      'SELECT id FROM tracks WHERE fingerprint=?',
      variables: [Variable.withString(t.id)],
    ).getSingleOrNull();
    final old = await customSelect(
      '''
        SELECT track_id FROM locations WHERE uri=? LIMIT 1
    ''',
      variables: [Variable.withString(e.uri)],
    ).getSingleOrNull();
    final previous = old?.read<String>('track_id');
    String? id = existing?.read<String>('id');
    if (previous != null && id == null) {
      final other = await customSelect(
        'SELECT 1 FROM locations WHERE track_id=? AND uri<>? LIMIT 1',
        variables: [Variable.withString(previous), Variable.withString(e.uri)],
      ).getSingleOrNull();
      if (other == null) id = previous;
    }
    final fresh = id == null;
    id ??= digestOf('${t.id}:${DateTime.now().microsecondsSinceEpoch}');
    if (existing == null || previous == id || e.identity != null) {
      await customStatement(
        '''
        INSERT INTO tracks(id,fingerprint,title,artist,album,genre,year,bitrate,
            sample_rate,duration_ms,cover,envelope,added_at)
        VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?)
        ON CONFLICT(id) DO UPDATE SET
          fingerprint=excluded.fingerprint, title=excluded.title,
          artist=excluded.artist, album=excluded.album, genre=excluded.genre,
          year=excluded.year, bitrate=excluded.bitrate,
          sample_rate=excluded.sample_rate, duration_ms=excluded.duration_ms,
          cover=excluded.cover, envelope=excluded.envelope
      ''',
        [
          id,
          t.id,
          t.title,
          t.artist,
          t.album,
          t.genre,
          t.year,
          t.bitrate,
          t.sampleRate,
          t.duration.inMilliseconds,
          t.artworkPath,
          t.waveform.isEmpty
              ? null
              : Uint8List.fromList([
                  for (final v in t.waveform) (v * 255).round(),
                ]),
          DateTime.now().millisecondsSinceEpoch,
        ],
      );
    }
    if (previous != null && previous != id) {
      await customStatement(
        '''
        UPDATE locations SET track_id=?, bytes=?, modified=? WHERE uri=?
      ''',
        [id, e.size, e.modified, e.uri],
      );
      await customStatement(
        '''
        DELETE FROM tracks WHERE id=? AND NOT EXISTS
        (SELECT 1 FROM locations WHERE track_id=?)
      ''',
        [previous, previous],
      );
    }
    await customStatement(
      '''
      INSERT OR REPLACE INTO locations(root,uri,track_id,bytes,modified)
      VALUES(?,?,?,?,?)
    ''',
      [root, e.uri, id, e.size, e.modified],
    );
    if (root.isEmpty) {
      await customStatement('DELETE FROM exclusions WHERE uri=?', [e.uri]);
    }
    return fresh;
  }

  Future<int> putAll(String root, List<(MediaEntry, Track)> entries) =>
      transaction(() async {
        var count = 0;
        for (final (e, t) in entries) {
          if (await _put(root, e, t)) count++;
        }
        _cache = null;
        return count;
      });

  Future<List<String>> forgetTrack(String id) => transaction(() async {
    final uris = await customSelect(
      "SELECT uri FROM locations WHERE root='' AND track_id=?",
      variables: [Variable.withString(id)],
    ).get();
    // A periodic scan must not bring back a deliberately removed track.
    await customStatement(
      '''
      INSERT OR IGNORE INTO exclusions(root,uri)
      SELECT root,uri FROM locations WHERE root<>'' AND track_id=?
    ''',
      [id],
    );
    await customStatement('DELETE FROM tracks WHERE id=?', [id]);
    _cache = null;
    return [for (final row in uris) row.read<String>('uri')];
  });

  Future<bool> forgetFolder(String id) => transaction(() async {
    final found = await customSelect(
      "SELECT id FROM roots WHERE id=? AND id<>''",
      variables: [Variable.withString(id)],
    ).getSingleOrNull();
    if (found == null) return false;
    await customStatement('DELETE FROM roots WHERE id=?', [id]);
    await customStatement('''
      DELETE FROM tracks WHERE NOT EXISTS
        (SELECT 1 FROM locations WHERE track_id=tracks.id)
    ''');
    _cache = null;
    return true;
  });

  Future<Set<String>> coversInUse() async => {
    for (final r in await customSelect(
      'SELECT DISTINCT cover FROM tracks WHERE cover IS NOT NULL',
    ).get())
      r.read<String>('cover'),
  };
}

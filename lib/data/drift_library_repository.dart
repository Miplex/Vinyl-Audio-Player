import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../contracts.dart';
import 'catalog.dart';
import 'media_scanner.dart';

/// The catalog stores references, not copies. Removing a track **never**
/// deletes the original audio. Android uses persistent document-provider
/// grants rather than cache paths returned by a file picker.
class DriftLibraryRepository implements LibraryRepository {
  DriftLibraryRepository._(this._db, this._covers, this._android);

  static const _saf = MethodChannel('app.vinylaudio/library');
  final Catalog _db;
  final Directory _covers;
  final bool _android;
  bool _closing = false;
  Future<void> _pending = Future.value();

  static Future<DriftLibraryRepository> open() async =>
      openAt(await getApplicationSupportDirectory());

  /// Explicit, isolated catalog root for portability and restart testing.
  static Future<DriftLibraryRepository> openAt(
    Directory directory, {
    bool? useDocumentProvider,
  }) async {
    final covers = Directory(p.join(directory.path, 'vinyl-covers'));
    await covers.create(recursive: true);
    final db = Catalog(
      NativeDatabase.createInBackground(
        File(p.join(directory.path, 'vinyl.sqlite')),
      ),
    );
    try {
      // Trigger migrations here, so failures go to the bootstrap's retry UI.
      await db.customSelect('SELECT 1 FROM roots LIMIT 1').get();
      return DriftLibraryRepository._(
        db,
        covers,
        useDocumentProvider ?? Platform.isAndroid,
      );
    } catch (_) {
      await db.close();
      rethrow;
    }
  }

  @override
  Future<LibrarySnapshot> read() => _db.snapshot();

  @override
  Future<void> setFavorite(String id, bool value) => _db.customStatement(
    value
        ? 'INSERT OR IGNORE INTO favorites(track_id) VALUES(?)'
        : 'DELETE FROM favorites WHERE track_id=?',
    [id],
  );

  @override
  Future<void> recordPlayed(String id) => _db.play(id);

  @override
  Future<void> savePlaylist(Playlist playlist) => _db.storePlaylist(playlist);

  @override
  Future<void> deletePlaylist(String id) =>
      _db.customStatement('DELETE FROM playlists WHERE id=?', [id]);

  @override
  Future<void> savePreferences(Map<String, Object?> values) =>
      _db.preferences(values);

  // File imports and removals are serialized to ensure a scan cannot undo
  // a concurrent removal. Other writes and reads only wait for short batches.
  Future<T> _index<T>(Future<T> Function() operation) {
    if (_closing) return Future.error(StateError('Library closed'));
    final job = _pending.then((_) => operation());
    _pending = job.then<void>((_) {}, onError: (Object _) {});
    return job;
  }

  @override
  Future<ImportReport> importFiles() async {
    if (_android) {
      final entries = await _saf.invokeListMethod<Object?>('pickFiles');
      if (entries == null || entries.isEmpty || _closing) {
        return const ImportReport();
      }
      return _index(() => _scan('', androidEntries: entries));
    }
    final files = await FilePicker.platform.pickFiles(
      dialogTitle: 'Import audio',
      allowMultiple: true,
      type: FileType.custom,
      allowedExtensions: audioExtensions.toList(),
    );
    if (files == null || _closing) return const ImportReport();
    return importPaths(files.paths.whereType<String>().toList());
  }

  Future<ImportReport> importPaths(List<String> paths) =>
      _index(() => _scan('', explicit: paths));

  @override
  Future<ImportReport> addFolder() async {
    final selected = _android
        ? await _saf.invokeMethod<String>('pickFolder')
        : await FilePicker.platform.getDirectoryPath(
            dialogTitle: 'Add music folder',
          );
    if (selected == null || selected.isEmpty || _closing) {
      return const ImportReport();
    }
    return addDirectory(selected);
  }

  Future<ImportReport> addDirectory(String path) => _index(() async {
    final String root, displayName;
    if (_android) {
      final uri = Uri.parse(path);
      if (uri.scheme != 'content' || uri.pathSegments.isEmpty) {
        throw const FormatException('Invalid document tree');
      }
      root = path;
      final name = uri.pathSegments.last.split(':').last;
      displayName = name.isEmpty ? uri.authority : p.posix.basename(name);
    } else {
      final folder = Directory(path);
      if (!await folder.exists()) return const ImportReport(errors: 1);
      root = p.normalize(await folder.resolveSymbolicLinks());
      displayName = p.basename(root);
    }
    await _db.customStatement(
      'INSERT OR IGNORE INTO roots(id,name) VALUES(?,?)',
      [root, displayName.isEmpty ? root : displayName],
    );
    return _scan(root);
  });

  @override
  Future<ImportReport> scanFolders() => _index(() async {
    var added = 0, duplicates = 0, errors = 0;
    for (final root in await _db.folders()) {
      if (_closing) break;
      try {
        final r = await _scan(root.id);
        added += r.added;
        duplicates += r.duplicates;
        errors += r.errors;
      } on FileSystemException {
        errors++;
      } on PlatformException {
        // A revoked tree grant must not erase the user's playlists or
        // prevent other selected folders from being scanned.
        errors++;
      }
    }
    return ImportReport(added: added, duplicates: duplicates, errors: errors);
  });

  Stream<MediaEntry?> _desktop(String root, List<String>? paths) async* {
    if (paths != null) {
      for (final raw in paths) {
        if (_closing) return;
        try {
          final path = await File(raw).resolveSymbolicLinks();
          yield await _file(path);
        } on FileSystemException {
          yield null;
        }
      }
      return;
    }
    final pending = [Directory(root)];
    while (pending.isNotEmpty && !_closing) {
      final dir = pending.removeLast();
      try {
        await for (final child in dir.list(followLinks: false)) {
          if (_closing) return;
          if (child is Directory) {
            pending.add(child);
          } else if (child is File && supportedName(child.path)) {
            yield await _file(child.path);
          }
        }
      } on FileSystemException {
        yield null;
      }
    }
  }

  Future<MediaEntry?> _file(String path) async {
    if (!supportedName(path)) return null;
    final file = File(path);
    final stat = await file.stat();
    if (stat.type != FileSystemEntityType.file || stat.size == 0) return null;
    return MediaEntry(
      file.uri.toString(),
      p.basename(path),
      stat.size,
      stat.modified.microsecondsSinceEpoch,
    );
  }

  Stream<MediaEntry?> _documents(String root, List<Object?>? entries) async* {
    final files =
        entries ??
        await _saf.invokeListMethod<Object?>('scanFolder', {'uri': root});
    if (files == null) return;
    for (final raw in files) {
      if (_closing) return;
      try {
        final item = MediaEntry.android(raw as Map<Object?, Object?>);
        if (supportedName(item.name) && item.size != 0) {
          yield item;
        } else if (entries != null) {
          yield null;
        }
      } on Object {
        yield null;
      }
    }
  }

  /// All metadata extraction and full-file digests run away from Flutter's
  /// main isolate. Rescans first compare a cheap (URI, size, mtime) stamp.
  /// Missing/offline media is retained until explicit removal.
  Future<ImportReport> _scan(
    String root, {
    List<String>? explicit,
    List<Object?>? androidEntries,
  }) async {
    final known = await _db.known(root);
    var added = 0, duplicates = 0, errors = 0;
    final pending = <WorkItem>[];
    var bytes = 0;
    Future<void> flush() async {
      if (_closing || pending.isEmpty) return;
      final tracks = await analyzeBatch(pending, _covers.path);
      final success = <(MediaEntry, Track)>[];
      for (final (i, track) in tracks.indexed) {
        if (track == null) {
          errors++;
        } else {
          success.add((pending[i].entry, track));
        }
      }
      if (success.isNotEmpty && !_closing) {
        final count = await _db.putAll(root, success);
        added += count;
        duplicates += success.length - count;
      }
      pending.clear();
      bytes = 0;
    }

    final candidates = _android
        ? _documents(root, androidEntries)
        : _desktop(root, explicit);
    await for (final e in candidates) {
      if (_closing) break;
      if (e == null) {
        errors++;
        continue;
      }
      if (known.containsKey(e.uri)) {
        final stamp = known[e.uri];
        if (stamp == null) continue;
        if (stamp == (e.size, e.modified)) {
          duplicates++;
          continue;
        }
      }
      Map<Object?, Object?>? tags;
      if (_android) {
        try {
          tags = await _saf.invokeMapMethod<Object?, Object?>('metadata', {
            'uri': e.uri,
          });
        } on PlatformException {
          // A provider may lack seekable metadata but allow stream playback.
          // Keep a filename fallback for that case, not an ephemeral copy.
          tags = const {};
        }
      }
      known[e.uri] = (e.size, e.modified);
      pending.add((entry: e, androidTags: tags));
      bytes += e.size;
      if (pending.length >= 24 || bytes >= 32 * 1024 * 1024) {
        await flush();
      }
    }
    await flush();
    return ImportReport(added: added, duplicates: duplicates, errors: errors);
  }

  @override
  Future<void> removeFolder(String id) => _index(() async {
    final removed = await _db.forgetFolder(id);
    if (!removed) return;
    if (_android) await _revoke('forgetFolder', id);
    await _collectCovers();
  });

  @override
  Future<void> removeTrack(String id) => _index(() async {
    final explicit = await _db.forgetTrack(id);
    if (_android) {
      for (final uri in explicit) {
        await _revoke('forgetFile', uri);
      }
    }
    await _collectCovers();
  });

  Future<void> _revoke(String method, String uri) async {
    try {
      await _saf.invokeMethod<void>(method, {'uri': uri});
    } on PlatformException {
      // Already-revoked or missing provider; catalog removal is committed.
    }
  }

  Future<void> _collectCovers() async {
    final keep = await _db.coversInUse();
    final thumbnail = RegExp(r'^[0-9a-f]{64}\.jpg(\.tmp)?$');
    try {
      await for (final item in _covers.list(followLinks: false)) {
        if (item is File &&
            thumbnail.hasMatch(p.basename(item.path)) &&
            !keep.contains(item.path)) {
          await item.delete();
        }
      }
    } on FileSystemException {
      // Best-effort cache pruning, never delete audio or unrelated files.
    }
  }

  @override
  Future<void> close() async {
    if (_closing) return;
    _closing = true;
    await _pending;
    await _db.close();
  }
}

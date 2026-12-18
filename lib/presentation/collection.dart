part of 'vinyl_shell.dart';

/// All secondary workspaces use the same responsive surface. The title and
/// close button remain visible when a keyboard or a long list occupies it.
Future<T?> _sheet<T>(BuildContext context, String title, WidgetBuilder body) {
  final cubit = context.vinyl;
  return showDialog<T>(
    context: context,
    barrierColor: Colors.black38,
    builder: (ctx) {
      final mobile = MediaQuery.sizeOf(ctx).width < 610;
      return BlocProvider.value(
        value: cubit,
        child: Dialog(
          elevation: 0,
          backgroundColor: ctx.colors.surface,
          surfaceTintColor: Colors.transparent,
          alignment: mobile ? Alignment.bottomCenter : Alignment.center,
          insetPadding: EdgeInsets.all(mobile ? 10 : 26),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(26),
          ),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 455, maxHeight: 710),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 8, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: _Text(title, size: 20, weight: FontWeight.w600),
                      ),
                      _Glyph(
                        Icons.close_rounded,
                        'Close',
                        () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                ),
                Flexible(child: Builder(builder: body)),
              ],
            ),
          ),
        ),
      );
    },
  );
}

Widget _scrolled(List<Widget> children) => SingleChildScrollView(
  padding: const EdgeInsets.fromLTRB(14, 0, 14, 15),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: children,
  ),
);

class _Option extends StatelessWidget {
  const _Option(
    this.icon,
    this.name,
    this.onTap, {
    this.hint,
    this.trailing,
    this.chosen = false,
    this.danger = false,
  });
  final IconData icon;
  final String name;
  final VoidCallback? onTap;
  final String? hint;
  final Widget? trailing;
  final bool chosen, danger;
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      color: chosen ? c.paper : Colors.transparent,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 12),
          child: Row(
            children: [
              Icon(icon, size: 21, color: danger ? c.alert : c.soft),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _Text(
                      name,
                      weight: chosen ? FontWeight.w600 : FontWeight.w500,
                      size: 15,
                      color: danger ? c.alert : c.ink,
                      max: 2,
                    ),
                    if (hint != null) ...[
                      const SizedBox(height: 3),
                      _Text(hint!, color: c.soft, size: 13, max: 3),
                    ],
                  ],
                ),
              ),
              if (trailing != null)
                trailing!
              else if (chosen)
                Icon(Icons.check_rounded, size: 19, color: c.ink),
            ],
          ),
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.name);
  final String name;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(9, 19, 9, 8),
    child: _Text(
      name,
      size: 13,
      weight: FontWeight.w600,
      color: context.colors.soft,
      max: 2,
    ),
  );
}

Future<bool> _confirm(
  BuildContext context,
  String title,
  String message,
  String action,
) async {
  return await _sheet<bool>(
        context,
        title,
        (ctx) => _scrolled([
          Padding(
            padding: const EdgeInsets.fromLTRB(7, 0, 7, 21),
            child: _Text(message, size: 15, color: ctx.colors.soft, max: 6),
          ),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 8,
            children: [
              _Pill('Cancel', () => Navigator.pop(ctx, false)),
              _Pill(action, () => Navigator.pop(ctx, true), solid: true),
            ],
          ),
        ]),
      ) ??
      false;
}

Future<void> _sources(BuildContext context) async {
  final v = context.vinyl;
  final result = await _sheet<String>(context, 'Add music', (ctx) {
    ctx.select((VinylCubit v) {
      final s = v.state;
      return (s.library, s.busy);
    });
    final s = ctx.vinyl.state;
    return _scrolled([
      _Option(
        Icons.audio_file_outlined,
        'Open files',
        s.busy ? null : () => Navigator.pop(ctx, 'files'),
        hint: 'Select one or more local tracks.',
      ),
      _Option(
        Icons.create_new_folder_outlined,
        'Add folder',
        s.busy ? null : () => Navigator.pop(ctx, 'folder'),
        hint: 'Watch a folder for new music.',
      ),
      if (s.library.folders.isNotEmpty) ...[
        const _Section('Music folders'),
        for (final folder in s.library.folders)
          _Option(
            Icons.folder_open_rounded,
            folder.name,
            null,
            trailing: _Glyph(
              Icons.remove_circle_outline_rounded,
              'Remove folder',
              s.busy
                  ? null
                  : () async {
                      final yes = await _confirm(
                        ctx,
                        'Remove folder?',
                        'Stop scanning ${folder.name}. Your audio files will not be deleted.',
                        'Remove',
                      );
                      if (yes && ctx.mounted) v.removeFolder(folder.id);
                    },
            ),
          ),
        _Option(
          Icons.refresh_rounded,
          s.busy ? 'Scanning…' : 'Rescan folders',
          s.busy ? null : () => Navigator.pop(ctx, 'scan'),
        ),
      ],
    ]);
  });
  if (!context.mounted) return;
  switch (result) {
    case 'files':
      await v.importFiles();
    case 'folder':
      await v.addFolder();
    case 'scan':
      await v.scanFolders();
  }
}

Future<void> _search(BuildContext context) => _sheet<void>(
  context,
  'Search and filter',
  (ctx) => const _SearchControls(),
);

class _SearchControls extends StatefulWidget {
  const _SearchControls();
  @override
  State<_SearchControls> createState() => _SearchControlsState();
}

class _SearchControlsState extends State<_SearchControls> {
  late final TextEditingController controller;
  @override
  void initState() {
    super.initState();
    controller = TextEditingController(text: context.vinyl.state.query);
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext ctx) {
    final v = ctx.vinyl;
    ctx.select((VinylCubit v) {
      final s = v.state;
      return (s.library, s.query, s.genre, s.sort, s.view, s.playlistId);
    });
    final s = ctx.vinyl.state;
    final tracks = s.visibleTracks;
    return _scrolled([
      TextField(
        controller: controller,
        autofocus: true,
        textInputAction: TextInputAction.search,
        onSubmitted: (_) => Navigator.pop(ctx),
        onChanged: v.setQuery,
        decoration: InputDecoration(
          hintText: 'Title, artist, album or genre',
          filled: true,
          fillColor: ctx.colors.paper,
          contentPadding: const EdgeInsets.symmetric(vertical: 15),
          prefixIcon: const Icon(Icons.search_rounded),
          suffixIcon: s.query.isNotEmpty
              ? _Glyph(Icons.close_rounded, 'Clear search', () {
                  controller.clear();
                  v.setQuery('');
                })
              : null,
          border: OutlineInputBorder(
            borderSide: BorderSide.none,
            borderRadius: BorderRadius.circular(18),
          ),
        ),
      ),
      if (s.view == LibraryView.all || s.view == LibraryView.favorites) ...[
        const _Section('Sort tracks by'),
        _Choices<TrackSort>(s.sort, const {
          TrackSort.title: 'Title',
          TrackSort.artist: 'Artist',
          TrackSort.album: 'Album',
          TrackSort.newest: 'Newest',
        }, v.setSort),
      ],
      if (s.genres.isNotEmpty) ...[
        const _Section('Genre'),
        _Choices<String>(s.genre, {
          '': 'All genres',
          for (final g in s.genres) g: g,
        }, v.setGenre),
      ],
      const SizedBox(height: 24),
      _Pill(
        'Show ${tracks.length} ${tracks.length == 1 ? 'track' : 'tracks'}',
        () => Navigator.pop(ctx),
        solid: true,
      ),
    ]);
  }
}

Future<String?> _name(BuildContext context, {Playlist? playlist}) async {
  String name = playlist?.name ?? '';
  return _sheet<String>(
    context,
    playlist == null ? 'New playlist' : 'Rename playlist',
    (ctx) => StatefulBuilder(
      builder: (ctx, set) => _scrolled([
        TextFormField(
          autofocus: true,
          initialValue: name,
          maxLength: 90,
          onChanged: (value) => set(() => name = value),
          decoration: InputDecoration(
            labelText: 'Playlist name',
            filled: true,
            fillColor: ctx.colors.paper,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(15),
              borderSide: BorderSide.none,
            ),
          ),
          onFieldSubmitted: (value) {
            if (value.trim().isNotEmpty) Navigator.pop(ctx, value.trim());
          },
        ),
        const SizedBox(height: 10),
        _Pill(
          playlist == null ? 'Create playlist' : 'Save name',
          name.trim().isEmpty ? null : () => Navigator.pop(ctx, name.trim()),
          solid: true,
        ),
      ]),
    ),
  );
}

Future<void> _newPlaylist(BuildContext context, {Track? track}) async {
  final v = context.vinyl;
  final name = await _name(context);
  if (name == null || !context.mounted) return;
  final oldId = v.state.playlistId;
  await v.createPlaylist(name);
  final p = v.state.library.playlists
      .where((p) => p.id == v.state.playlistId && p.id != oldId)
      .firstOrNull;
  if (p != null) {
    v.setQuery('');
    v.setGenre('');
    if (track != null) await v.addToPlaylist(p, track);
  }
}

Future<void> _collections(BuildContext context) async {
  final v = context.vinyl;
  await _sheet<void>(context, 'Music Library', (ctx) {
    ctx.select((VinylCubit v) {
      final s = v.state;
      return (s.library, s.view, s.playlistId);
    });
    final s = ctx.vinyl.state;
    void choose(LibraryView view, {String? playlist}) {
      v.setQuery('');
      v.setGenre('');
      v.setView(view, playlistId: playlist);
      Navigator.pop(ctx);
    }

    return _scrolled([
      _Option(
        Icons.library_music_outlined,
        'All tracks',
        () => choose(LibraryView.all),
        chosen: s.view == LibraryView.all,
      ),
      _Option(
        Icons.favorite_outline_rounded,
        'Favorites',
        () => choose(LibraryView.favorites),
        chosen: s.view == LibraryView.favorites,
      ),
      _Option(
        Icons.auto_awesome_motion_outlined,
        'Recently added',
        () => choose(LibraryView.recent),
        chosen: s.view == LibraryView.recent,
      ),
      _Option(
        Icons.history_rounded,
        'History',
        () => choose(LibraryView.history),
        chosen: s.view == LibraryView.history,
      ),
      _Option(
        Icons.queue_music_rounded,
        'Play queue',
        () => _queue(ctx),
        hint: '${s.queue.length} tracks',
      ),
      const _Section('Playlists'),
      _Option(Icons.playlist_add_rounded, 'New playlist', () {
        Navigator.pop(ctx);
        _newPlaylist(context);
      }),
      for (final p in s.library.playlists)
        _Option(
          Icons.queue_music_rounded,
          p.name,
          () => choose(LibraryView.playlist, playlist: p.id),
          hint: '${p.trackIds.length} tracks',
          chosen: p.id == s.playlistId,
          trailing: _Glyph(
            Icons.more_horiz_rounded,
            'Manage ${p.name}',
            () => _managePlaylist(ctx, p),
          ),
        ),
    ]);
  });
}

Future<void> _managePlaylist(BuildContext context, Playlist p) async {
  final v = context.vinyl;
  final action = await _sheet<String>(
    context,
    p.name,
    (ctx) => _scrolled([
      _Option(
        Icons.edit_outlined,
        'Rename playlist',
        () => Navigator.pop(ctx, 'rename'),
      ),
      if (p.trackIds.isNotEmpty)
        _Option(
          Icons.reorder_rounded,
          'Edit track order',
          () => Navigator.pop(ctx, 'edit'),
        ),
      _Option(
        Icons.delete_outline,
        'Delete playlist',
        () => Navigator.pop(ctx, 'delete'),
        danger: true,
      ),
    ]),
  );
  if (!context.mounted) return;
  switch (action) {
    case 'rename':
      final name = await _name(context, playlist: p);
      if (name != null) await v.renamePlaylist(p, name);
    case 'delete':
      if (await _confirm(
        context,
        'Delete playlist?',
        'Remove “${p.name}” from playlists. No audio files will be deleted.',
        'Delete',
      )) {
        await v.deletePlaylist(p);
      }
    case 'edit':
      v.setQuery('');
      v.setGenre('');
      v.setView(LibraryView.playlist, playlistId: p.id);
      await _sheet<void>(context, p.name, (ctx) {
        ctx.select((VinylCubit v) {
          final s = v.state;
          return (s.library, s.query, s.genre, s.sort, s.view, s.playlistId);
        });
        final s = ctx.vinyl.state;
        final visible = s.visibleTracks;
        if (visible.isEmpty) {
          return _scrolled([const _Section('This playlist is empty')]);
        }
        return ReorderableListView.builder(
          shrinkWrap: true,
          buildDefaultDragHandles: false,
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 18),
          itemCount: visible.length,
          onReorderItem: (old, to) =>
              v.reorderPlaylist(p, old, to > old ? to + 1 : to),
          itemBuilder: (ctx, i) {
            final t = visible[i];
            return Material(
              key: ValueKey(t.id),
              color: ctx.colors.surface,
              child: Row(
                children: [
                  ReorderableDragStartListener(
                    index: i,
                    child: const Padding(
                      padding: EdgeInsets.all(13),
                      child: Icon(Icons.drag_handle_rounded),
                    ),
                  ),
                  Expanded(child: _Text(t.title, weight: FontWeight.w500)),
                  _Glyph(
                    Icons.remove_circle_outline_rounded,
                    'Remove from playlist',
                    () => v.removeFromPlaylist(p, t),
                  ),
                ],
              ),
            );
          },
        );
      });
  }
}

Future<void> _playlistPicker(BuildContext context, Track t) async {
  final v = context.vinyl;
  await _sheet<void>(context, 'Add to playlist', (ctx) {
    ctx.select((VinylCubit v) {
      final s = v.state;
      return (s.library);
    });
    final s = ctx.vinyl.state;
    return _scrolled([
      _Option(Icons.playlist_add_rounded, 'New playlist', () {
        Navigator.pop(ctx);
        _newPlaylist(context, track: t);
      }),
      for (final p in s.library.playlists)
        _Option(
          Icons.queue_music_rounded,
          p.name,
          p.trackIds.contains(t.id)
              ? null
              : () {
                  Navigator.pop(ctx);
                  v.addToPlaylist(p, t);
                },
          chosen: p.trackIds.contains(t.id),
        ),
    ]);
  });
}

Future<void> _trackMenu(BuildContext context, Track t) async {
  final v = context.vinyl;
  final s = v.state;
  final liked = s.library.favorites.contains(t.id);
  final activePlaylist = s.library.playlists
      .where((p) => p.id == s.playlistId && p.trackIds.contains(t.id))
      .firstOrNull;
  final action = await _sheet<String>(
    context,
    t.title,
    (ctx) => _scrolled([
      _Option(
        Icons.info_outline_rounded,
        'Track information',
        () => Navigator.pop(ctx, 'info'),
      ),
      _Option(
        liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
        liked ? 'Remove from favorites' : 'Add to favorites',
        () => Navigator.pop(ctx, 'favorite'),
      ),
      _Option(
        Icons.playlist_add_rounded,
        'Add to playlist',
        () => Navigator.pop(ctx, 'playlist'),
      ),
      _Option(
        Icons.queue_music_rounded,
        'Add to queue',
        () => Navigator.pop(ctx, 'queue'),
      ),
      if (activePlaylist != null)
        _Option(
          Icons.playlist_remove_rounded,
          'Remove from playlist',
          () => Navigator.pop(ctx, 'unlist'),
        ),
      _Option(
        Icons.remove_circle_outline_rounded,
        'Remove from library',
        () => Navigator.pop(ctx, 'remove'),
        danger: true,
      ),
    ]),
  );
  if (!context.mounted) return;
  switch (action) {
    case 'favorite':
      await v.toggleFavorite(t);
    case 'queue':
      await v.addToQueue(t);
    case 'info':
      await _details(context, t);
    case 'playlist':
      await _playlistPicker(context, t);
    case 'unlist':
      if (activePlaylist != null) await v.removeFromPlaylist(activePlaylist, t);
    case 'remove':
      if (await _confirm(
        context,
        'Remove this track?',
        'The audio file stays on your device. If it lives in a watched folder, scanning can restore it.',
        'Remove',
      )) {
        await v.removeTrack(t);
      }
  }
}

Future<void> _details(BuildContext context, Track t) {
  final u = Uri.tryParse(t.uri);
  final path = u?.scheme == 'file' ? u!.toFilePath() : t.uri;
  final data = {
    'Title': t.title,
    'Artist': _artist(t),
    if (t.album.isNotEmpty) 'Album': t.album,
    if (t.genre.isNotEmpty) 'Genre': t.genre,
    if (t.year != null) 'Year': t.year.toString(),
    if (t.duration > Duration.zero) 'Duration': _time(t.duration),
    if (t.bitrate != null) 'Bit rate': '${(t.bitrate! / 1000).round()} kbps',
    if (t.sampleRate != null) 'Sample rate': '${t.sampleRate} Hz',
    'Location': path,
  };
  return _sheet<void>(
    context,
    'Track information',
    (ctx) => _scrolled([
      Center(child: _Sleeve(t, size: 110)),
      for (final e in data.entries) ...[
        _Section(e.key),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9),
          child: SelectableText(
            e.value,
            style: TextStyle(fontSize: 15, color: ctx.colors.ink),
          ),
        ),
      ],
    ]),
  );
}

Future<void> _queue(BuildContext context) =>
    _sheet<void>(context, 'Play queue', (ctx) {
      final v = ctx.vinyl;
      ctx.select((VinylCubit v) {
        final s = v.state;
        return (s.queue, s.playback.index);
      });
      final s = ctx.vinyl.state;
      return s.queue.isEmpty
          ? _scrolled([const _Section('Select a track to start a queue.')])
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(13, 0, 13, 18),
              shrinkWrap: true,
              itemCount: s.queue.length,
              itemBuilder: (_, i) {
                final t = s.queue[i];
                return _Option(
                  i == s.playback.index
                      ? Icons.album_outlined
                      : Icons.play_arrow_rounded,
                  t.title,
                  () {
                    Navigator.pop(ctx);
                    v.playQueueIndex(i);
                  },
                  hint: _artist(t),
                  chosen: i == s.playback.index,
                  trailing: _Glyph(
                    Icons.remove_circle_outline_rounded,
                    'Remove from queue',
                    () => v.removeFromQueue(i),
                  ),
                );
              },
            );
    });

import 'dart:io';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';
import 'package:saf/saf.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:device_info_plus/device_info_plus.dart';

import '../models/song.dart';
import '../providers/app_state.dart';
import '../utils/permissions.dart';

class MusicScreen extends StatelessWidget {
  const MusicScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final songs = appState.songs;

    return Scaffold(
      appBar: AppBar(title: const Text('Music Library')),
      body: songs.isEmpty
          ? const _EmptyState()
          : ListView.builder(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: songs.length,
              itemBuilder: (context, index) {
                final song = songs[index];
                return _SongTile(song: song);
              },
            ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _showAddSongDialog(context),
        child: const Icon(Icons.add),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.music_note, size: 48, color: Colors.grey.shade400),
            const SizedBox(height: 16),
            Text(
              'No songs yet',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              'Tap + to add songs from your files.',
              style: Theme.of(context).textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _SongTile extends StatefulWidget {
  const _SongTile({required this.song});

  final Song song;

  @override
  State<_SongTile> createState() => _SongTileState();
}

class _SongTileState extends State<_SongTile> {
  bool? _fileExists;

  @override
  void initState() {
    super.initState();
    _checkFileExists();
  }

  Future<void> _checkFileExists() async {
    if (widget.song.filePath == null) {
      if (mounted) {
        setState(() => _fileExists = false);
      }
    }

    try {
      if (widget.song.filePath!.startsWith('content://')) {
        // For content URIs, check via SAF with timeout
        final saf = Saf();
        final doc = await saf
            .stat(widget.song.filePath!)
            .timeout(const Duration(seconds: 2), onTimeout: () => null);
        if (mounted) {
          setState(() => _fileExists = doc != null);
        }
      } else {
        // Traditional file path
        final exists = await widget.song.fileExists;
        if (mounted) {
          setState(() => _fileExists = exists);
        }
      }
    } catch (e) {
      // Permission denied or other error
      if (mounted) {
        setState(() => _fileExists = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final song = widget.song;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: ListTile(
        leading: _buildFileIndicator(),
        title: Text(song.name),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${song.bpm} BPM'),
            if (song.artist != null)
              Text(
                song.artist!,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: Colors.grey.shade500),
              ),
            if (song.notes != null && song.notes!.isNotEmpty)
              Text(
                song.notes!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: Colors.grey.shade500),
              ),
          ],
        ),
        trailing: PopupMenuButton<String>(
          onSelected: (value) {
            if (value == 'edit') {
              _showEditSongDialog(context, song);
            } else if (value == 'delete') {
              _confirmDelete(context, song);
            }
          },
          itemBuilder: (context) => const [
            PopupMenuItem(value: 'edit', child: Text('Edit')),
            PopupMenuItem(value: 'delete', child: Text('Delete')),
          ],
        ),
        onTap: () => _playIfAvailable(context, song),
      ),
    );
  }

  Future<void> _playIfAvailable(BuildContext context, Song song) async {
    // Request notification permission on Android 13+ before playing
    if (Platform.isAndroid) {
      final androidInfo = await DeviceInfoPlugin().androidInfo;
      if (androidInfo.version.sdkInt >= 33) {
        final status = await Permission.notification.request();
        if (status.isDenied && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Notification permission needed for background playback',
              ),
            ),
          );
        }
      }
    }

    if (song.filePath == null) {
      // No file yet, just open edit
      _showEditSongDialog(context, song);
      return;
    }

    // Check permission first
    final hasPermission = await hasAudioPermission();
    if (!hasPermission) {
      final granted = await requestAudioPermission();
      if (!granted) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Storage permission required to play audio'),
            ),
          );
        }
        return;
      }
    }

    if (_fileExists == null) {
      // Still checking, wait a moment
      await Future.delayed(const Duration(milliseconds: 100));
    }

    if (_fileExists == true) {
      try {
        await context.read<AppState>().playSong(song);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('Error playing song: $e')));
        }
      }
    } else {
      // File not available, show edit dialog instead
      _showEditSongDialog(context, song);
    }
  }

  Widget _buildFileIndicator() {
    if (_fileExists == null) {
      return const SizedBox(
        width: 24,
        height: 24,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    }

    if (_fileExists!) {
      return const Icon(Icons.play_circle_outline, color: Colors.teal);
    }

    return Icon(Icons.music_off, color: Colors.grey.shade400);
  }
}

void _showAddSongDialog(BuildContext context) {
  _showSongDialog(context);
}

void _showEditSongDialog(BuildContext context, Song song) {
  _showSongDialog(context, existing: song);
}

void _showSongDialog(BuildContext context, {Song? existing}) {
  final nameController = TextEditingController(text: existing?.name ?? '');
  final artistController = TextEditingController(text: existing?.artist ?? '');
  final pathController = TextEditingController(text: existing?.filePath ?? '');
  final notesController = TextEditingController(text: existing?.notes ?? '');
  var bpm = existing?.bpm ?? 120;

  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => Padding(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          top: 20,
          bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              existing == null ? 'Add Song' : 'Edit Song',
              style: Theme.of(ctx).textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: nameController,
              decoration: const InputDecoration(
                labelText: 'Song name',
                border: OutlineInputBorder(),
              ),
              textCapitalization: TextCapitalization.words,
            ),
            const SizedBox(height: 16),

            TextField(
              controller: artistController,
              decoration: const InputDecoration(
                labelText: 'Artist (optional)',
                border: OutlineInputBorder(),
              ),
              textCapitalization: TextCapitalization.words,
            ),
            const SizedBox(height: 16),

            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: pathController,
                    decoration: const InputDecoration(
                      labelText: 'File path',
                      border: OutlineInputBorder(),
                    ),
                    readOnly: true,
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  onPressed: () async {
                    // Request permission first
                    final hasPermission = await requestAudioPermission();
                    if (!hasPermission) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Storage permission required to access audio files',
                            ),
                          ),
                        );
                      }
                      return;
                    }

                    // Use SAF to pick file
                    final saf = Saf();
                    final file = await saf.pickFile(
                      mimeTypes: ['audio/*'],
                      persistablePermission: true,
                    );

                    if (file != null && context.mounted) {
                      setState(() {
                        // Store the content:// URI directly - just_audio can play this!
                        pathController.text = file.uri;
                        if (nameController.text.isEmpty) {
                          nameController.text = file.name.replaceAll(
                            RegExp(r'\.[^.]+$'),
                            '',
                          );
                        }
                      });
                    }
                  },
                  icon: const Icon(Icons.folder_open),
                  tooltip: 'Browse for file',
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                // Decrement buttons
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _BpmButton(
                      label: '-5',
                      onPressed: () =>
                          setState(() => bpm = (bpm - 5).clamp(60, 300)),
                    ),
                    const SizedBox(height: 4),
                    _BpmButton(
                      label: '-1',
                      small: true,
                      onPressed: () =>
                          setState(() => bpm = (bpm - 1).clamp(60, 300)),
                    ),
                  ],
                ),
                const SizedBox(width: 12),
                // BPM text field
                Expanded(
                  child: TextField(
                    decoration: const InputDecoration(
                      labelText: 'BPM',
                      border: OutlineInputBorder(),
                      suffixText: 'BPM',
                    ),
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.center,
                    controller: TextEditingController(text: bpm.toString()),
                    onChanged: (value) {
                      final newBpm = int.tryParse(value);
                      if (newBpm != null) {
                        bpm = newBpm.clamp(60, 300);
                      }
                    },
                  ),
                ),
                const SizedBox(width: 12),
                // Increment buttons
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _BpmButton(
                      label: '+5',
                      onPressed: () =>
                          setState(() => bpm = (bpm + 5).clamp(60, 300)),
                    ),
                    const SizedBox(height: 4),
                    _BpmButton(
                      label: '+1',
                      small: true,
                      onPressed: () =>
                          setState(() => bpm = (bpm + 1).clamp(60, 300)),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: notesController,
              decoration: const InputDecoration(
                labelText: 'Notes (optional)',
                border: OutlineInputBorder(),
              ),
              maxLines: 2,
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: () {
                final name = nameController.text.trim();
                if (name.isEmpty) return;

                final path = pathController.text.trim();
                final artist = artistController.text.trim();
                final notes = notesController.text.trim();

                final song = Song(
                  id: existing?.id ?? const Uuid().v4(),
                  name: name,
                  filePath: path.isEmpty ? null : path,
                  artist: artist.isEmpty ? null : artist,
                  bpm: bpm,
                  notes: notes.isEmpty ? null : notes,
                );

                final appState = ctx.read<AppState>();
                if (existing == null) {
                  appState.addSong(song);
                } else {
                  appState.updateSong(song);
                }

                Navigator.pop(ctx);
              },
              child: Text(existing == null ? 'Add Song' : 'Save Changes'),
            ),
          ],
        ),
      ),
    ),
  );
}

void _confirmDelete(BuildContext context, Song song) {
  showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Delete song?'),
      content: Text('Remove "${song.name}" from the library?'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () {
            context.read<AppState>().deleteSong(song.id);
            Navigator.pop(ctx);
          },
          child: const Text('Delete', style: TextStyle(color: Colors.red)),
        ),
      ],
    ),
  );
}

class _BpmButton extends StatelessWidget {
  const _BpmButton({
    required this.label,
    required this.onPressed,
    this.small = false,
  });

  final String label;
  final VoidCallback onPressed;
  final bool small;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: small ? 40 : 48,
      height: small ? 32 : 40,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          padding: EdgeInsets.zero,
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: small ? 12 : 14,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }
}

import 'dart:io';
import 'package:saf/saf.dart';

class Song {
  final String id;
  final String name;
  final String? filePath;
  final String? artist;
  final int bpm;
  final String? notes;

  const Song({
    required this.id,
    required this.name,
    this.filePath,
    this.artist,
    required this.bpm,
    this.notes,
  });

  /// Check if the song file exists/accessible
  Future<bool> get fileExists async {
    if (filePath == null) return false;
    if (filePath!.startsWith('content://')) {
      // For content URIs, check via SAF
      final saf = Saf();
      final doc = await saf.stat(filePath!);
      return doc != null;
    }
    // Traditional file path
    try {
      return await File(filePath!).exists();
    } catch (e) {
      return false;
    }
  }

  factory Song.fromJson(Map<String, dynamic> json) => Song(
        id: json['id'] as String,
        name: json['name'] as String,
        filePath: json['filePath'] as String?,
        artist: json['artist'] as String?,
        bpm: json['bpm'] as int,
        notes: json['notes'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        if (filePath != null) 'filePath': filePath,
        if (artist != null) 'artist': artist,
        'bpm': bpm,
        if (notes != null) 'notes': notes,
      };

  Song copyWith({
    String? id,
    String? name,
    String? filePath,
    bool clearFilePath = false,
    String? artist,
    bool clearArtist = false,
    int? bpm,
    String? notes,
    bool clearNotes = false,
  }) =>
      Song(
        id: id ?? this.id,
        name: name ?? this.name,
        filePath: clearFilePath ? null : (filePath ?? this.filePath),
        artist: clearArtist ? null : (artist ?? this.artist),
        bpm: bpm ?? this.bpm,
        notes: clearNotes ? null : (notes ?? this.notes),
      );
}

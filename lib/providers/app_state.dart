import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:audio_session/audio_session.dart';

import '../models/move.dart';
import '../models/song.dart';
import '../models/student.dart';
import '../services/storage_service.dart';
import '../utils/move_session_sort.dart';

class AppState extends ChangeNotifier {
  List<Move> _catalog = [];
  List<Student> _students = [];
  List<Song> _songs = [];

  bool _loading = true;

  List<Move> get catalog => List.unmodifiable(_catalog);
  List<Student> get students => List.unmodifiable(_students);
  List<Song> get songs => List.unmodifiable(_songs);
  bool get loading => _loading;

  // Session state (persists across tab switches)
  bool _sessionActive = false;
  bool _queueFilterActive = false;
  // studentId -> set of roles they're playing for this session
  Map<String, Set<Role>> _sessionAttendees = {};
  // In-memory teach queue: move ids queued for this session
  Set<String> _queuedMoveIds = {};
  String _activeSortId = defaultSessionSortId;
  Set<String> _activeFilterIds = {};

  bool get sessionActive => _sessionActive;
  bool get queueFilterActive => _queueFilterActive;
  Map<String, Set<Role>> get sessionAttendees => Map.unmodifiable(_sessionAttendees);
  Set<String> get queuedMoveIds => Set.unmodifiable(_queuedMoveIds);
  String get activeSortId => _activeSortId;
  Set<String> get activeFilterIds => Set.unmodifiable(_activeFilterIds);

  Future<void> load() async {
    _loading = true;
    notifyListeners();

    _catalog = await StorageService.instance.loadCatalog();
    _students = await StorageService.instance.loadAllStudents();
    _songs = await StorageService.instance.loadSongs();

    _loading = false;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Session management
  // ---------------------------------------------------------------------------
  // Start a new session
  void startSession(Map<String, Set<Role>> attendees) {
    _sessionActive = true;
    _sessionAttendees = attendees;
    _queuedMoveIds = {};
    notifyListeners();
  }

  // End the current session
  void endSession() {
    _sessionActive = false;
    _sessionAttendees = {};
    _queuedMoveIds = {};
    notifyListeners();
  }

  // Toggle attendee role
  void toggleSessionAttendee(String studentId, Role role) {
    final roles = _sessionAttendees.putIfAbsent(studentId, () => {});
    if (roles.contains(role)) {
      roles.remove(role);
      if (roles.isEmpty) _sessionAttendees.remove(studentId);
    } else {
      roles.add(role);
    }
    notifyListeners();
  }

  // Queue management
  void toggleQueueMove(String moveId) {
    if (_queuedMoveIds.contains(moveId)) {
      _queuedMoveIds.remove(moveId);
    } else {
      _queuedMoveIds.add(moveId);
    }
    notifyListeners();
  }

  void setQueueFilterActive(bool active) {
    _queueFilterActive = active;
    notifyListeners();
  }

  void toggleQueueFilter() {
    _queueFilterActive = !_queueFilterActive;
    notifyListeners();
  }

  // Sort/filter
  void setActiveSortId(String id) {
    _activeSortId = id;
    notifyListeners();
  }

  void toggleFilter(String filterId) {
    if (_activeFilterIds.contains(filterId)) {
      _activeFilterIds.remove(filterId);
    } else {
      _activeFilterIds.add(filterId);
    }
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Song mutations
  // ---------------------------------------------------------------------------

  Future<void> addSong(Song song) async {
    _songs = [..._songs, song]
      ..sort((a, b) => a.bpm.compareTo(b.bpm));
    await StorageService.instance.saveSongs(_songs);
    notifyListeners();
  }

  Future<void> updateSong(Song song) async {
    _songs = [
      for (final s in _songs) s.id == song.id ? song : s,
    ]..sort((a, b) => a.bpm.compareTo(b.bpm));
    await StorageService.instance.saveSongs(_songs);
    notifyListeners();
  }

  Future<void> deleteSong(String songId) async {
    _songs = _songs.where((s) => s.id != songId).toList();
    await StorageService.instance.saveSongs(_songs);
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Catalog mutations
  // ---------------------------------------------------------------------------

  Future<void> addMove(Move move) async {
    _catalog = [..._catalog, move];
    await StorageService.instance.saveCatalog(_catalog);
    notifyListeners();
  }

  Future<void> updateMove(Move move) async {
    _catalog = [
      for (final m in _catalog) m.id == move.id ? move : m,
    ];
    await StorageService.instance.saveCatalog(_catalog);
    notifyListeners();
  }

  Future<void> deleteMove(String moveId) async {
    _catalog = _catalog.where((m) => m.id != moveId).toList();
    await StorageService.instance.saveCatalog(_catalog);
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Student mutations
  // ---------------------------------------------------------------------------

  Future<void> addStudent(Student student) async {
    _students = [..._students, student]
      ..sort((a, b) => a.name.compareTo(b.name));
    await StorageService.instance.saveStudent(student);
    notifyListeners();
  }

  Future<void> updateStudent(Student student) async {
    _students = [
      for (final s in _students) s.id == student.id ? student : s,
    ]..sort((a, b) => a.name.compareTo(b.name));
    await StorageService.instance.saveStudent(student);
    notifyListeners();
  }

  Future<void> deleteStudent(String studentId) async {
    _students = _students.where((s) => s.id != studentId).toList();
    await StorageService.instance.deleteStudent(studentId);
    notifyListeners();
  }

  /// Archives or unarchives a student. Archived students are hidden from
  /// the active list and session attendee picker but retain all their data.
  Future<void> setStudentArchived(String studentId, {required bool archived}) async {
    final student = _students.firstWhere((s) => s.id == studentId);
    await updateStudent(student.copyWith(isArchived: archived));
  }

  // ---------------------------------------------------------------------------
  // Progress mutations (used from session screen)
  // ---------------------------------------------------------------------------

  /// Adjust exposure count for a move+role across a set of students by [delta]
  /// (positive or negative). Exposures are clamped at a minimum of 0.
  /// On increment, auto-stamps today's date as [lastExposure].
  /// On decrement to zero, clears [lastExposure].
  Future<void> adjustExposures(
    String moveId,
    Role role,
    List<String> studentIds,
    int delta,
  ) async {
    final today = DateTime.now().toIso8601String().substring(0, 10);
    final updated = <Student>[];
    for (final student in _students) {
      if (!studentIds.contains(student.id)) continue;
      final movesMap = Map<String, Map<Role, MoveProgress>>.from(
        student.moves.map((k, v) => MapEntry(k, Map<Role, MoveProgress>.from(v))),
      );
      final roleMap = movesMap[moveId] ?? {};
      final current = roleMap[role] ?? const MoveProgress();
      final newExposures = (current.exposures + delta).clamp(0, 1 << 30);
      roleMap[role] = current.copyWith(
        exposures: newExposures,
        lastExposure: newExposures > 0 && delta > 0 ? today : null,
        clearLastExposure: newExposures == 0,
      );
      movesMap[moveId] = roleMap;
      updated.add(student.copyWith(moves: movesMap));
    }
    for (final s in updated) {
      await updateStudent(s);
    }
  }

  /// Convenience wrapper for adjusting a single student's exposure count.
  Future<void> adjustExposureForStudent(
    String studentId,
    String moveId,
    Role role,
    int delta,
  ) =>
      adjustExposures(moveId, role, [studentId], delta);

  /// Adjust practice count for a single student+move+role by [delta],
  /// clamped at 0. On increment, auto-stamps today's date as [lastPracticed].
  /// On decrement to zero, clears [lastPracticed].
  Future<void> adjustPracticeCount(
    String studentId,
    String moveId,
    Role role,
    int delta,
  ) async {
    final student = _students.firstWhere((s) => s.id == studentId);
    final movesMap = Map<String, Map<Role, MoveProgress>>.from(
      student.moves.map((k, v) => MapEntry(k, Map<Role, MoveProgress>.from(v))),
    );
    final roleMap = movesMap[moveId] ?? {};
    final current = roleMap[role] ?? const MoveProgress();
    final newCount = (current.practiceCount + delta).clamp(0, 1 << 30);
    final today = DateTime.now().toIso8601String().substring(0, 10); // yyyy-MM-dd
    roleMap[role] = current.copyWith(
      practiceCount: newCount,
      lastPracticed: newCount > 0 && delta > 0 ? today : null,
      clearLastPracticed: newCount == 0,
    );
    movesMap[moveId] = roleMap;
    await updateStudent(student.copyWith(moves: movesMap));
  }

  /// Set proficiency level for a single student + move + role.
  Future<void> setLevel(
    String studentId,
    String moveId,
    Role role,
    ProficiencyLevel level,
  ) async {
    final student = _students.firstWhere((s) => s.id == studentId);
    final movesMap = Map<String, Map<Role, MoveProgress>>.from(
      student.moves.map((k, v) => MapEntry(k, Map<Role, MoveProgress>.from(v))),
    );
    final roleMap = movesMap[moveId] ?? {};
    final current = roleMap[role] ?? const MoveProgress();
    roleMap[role] = current.copyWith(level: level);
    movesMap[moveId] = roleMap;
    await updateStudent(student.copyWith(moves: movesMap));
  }

  /// Update BPM for a student + role.
  Future<void> setBpm(String studentId, Role role, int bpm) async {
    final student = _students.firstWhere((s) => s.id == studentId);
    final newBpm = Map<Role, int>.from(student.bpm)..[role] = bpm;
    await updateStudent(student.copyWith(bpm: newBpm));
  }

  // Audio player
  AudioPlayer? _audioPlayer;
  Song? _currentSong;
  bool _isPlaying = false;
  bool _audioInitialized = false;
  bool _audioInitializing = false;

  // Pause/resume fading
  static const _fadeDuration = Duration(seconds: 1);
  static const _fadeSteps = 20;
  // Covers the fade-out plus the following fade-in, so playback is back at
  // full volume by the time it reaches the point where pause was pressed.
  static const _rewindOnPause = Duration(seconds: 2);

  // Bumped to cancel whichever fade is currently running.
  int _fadeGeneration = 0;
  bool _isFadingOut = false;

  Song? get currentSong => _currentSong;
  // Report "paused" as soon as the fade-out starts, so the button responds
  // immediately and a second tap resumes.
  bool get isPlaying => _isPlaying && !_isFadingOut;
  AudioPlayer? get audioPlayer => _audioPlayer;
  bool get isAudioInitialized => _audioInitialized;

  AppState() {
    _initAudio();
  }

  Future<void> _initAudio() async {
    // Prevent multiple simultaneous initializations
    if (_audioInitialized || _audioInitializing) return;

    _audioInitializing = true;

    try {
      print('Initializing audio...');

      // 1. Configure audio session for background playback
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());

      // 2. Initialize background service
      await JustAudioBackground.init(
        androidNotificationChannelId: 'com.example.swingbook.audio',
        androidNotificationChannelName: 'SwingBook Music',
        androidNotificationOngoing: true,
        androidShowNotificationBadge: true,
      );

      // 3. Create player AFTER init completes
      _audioPlayer = AudioPlayer();
      print('AudioPlayer created successfully');

      // 4. Listen to state changes
      _audioPlayer!.playerStateStream.listen((state) {
        _isPlaying = state.playing;
        // Paused from elsewhere (notification, headphones, phone call) in the
        // middle of our fade-out: abandon the fade and restore the volume.
        if (!state.playing && _isFadingOut) {
          _cancelFade();
          _audioPlayer!.setVolume(1);
        }
        notifyListeners();
      });

      _audioInitialized = true;
      notifyListeners();
      print('Audio player created successfully');
    } catch (e, stackTrace) {
      print('Audio initialization error: $e');
      print(stackTrace);
    } finally {
      _audioInitializing = false;
    }
  }

  @override
  void dispose() {
    _cancelFade();
    _audioPlayer?.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Audio playback
  // ---------------------------------------------------------------------------

  Future<void> playSong(Song song) async {
    print('playSong called, initialized: $_audioInitialized');

    // Wait for initialization if needed
    while (_audioInitializing) {
      await Future.delayed(const Duration(milliseconds: 50));
    }

    print('After init, player: $_audioPlayer');

    if (!_audioInitialized || _audioPlayer == null) {
      throw Exception('Audio not initialized');
    }

    try {
      if (song.filePath == null) {
        throw Exception('No audio file for this song');
      }

      // Verify access
      final exists = await song.fileExists;
      if (!exists) {
        throw Exception('Song file not accessible');
      }

      _currentSong = song;
      // A new song starts immediately at full volume, with no fade.
      _cancelFade();
      await _audioPlayer!.pause();
      await _audioPlayer!.setVolume(1);
      notifyListeners();

      // Create media item for background playback
      final mediaItem = MediaItem(
        id: song.id,
        title: song.name,
        artist: song.artist ?? 'Unknown Artist',
        album: 'SwingBook',
      );

      final AudioSource source;
      if (song.filePath!.startsWith('content://')) {
        source = AudioSource.uri(
          Uri.parse(song.filePath!),
          tag: mediaItem,
        );
      } else {
        source = AudioSource.file(
          song.filePath!,
          tag: mediaItem,
        );
      }

      await _audioPlayer!.setAudioSource(source);
      await _audioPlayer!.play();
    } catch (e) {
      _currentSong = null;
      notifyListeners();
      rethrow;
    }
  }

  /// Fades out, pauses, then rewinds a little so no music is lost.
  Future<void> pause() async {
    final player = _audioPlayer;
    if (player == null || !player.playing) return;

    // Nothing audible left to fade once the song has finished.
    if (player.processingState == ProcessingState.completed) {
      _cancelFade();
      await player.pause();
      return;
    }

    _isFadingOut = true;
    notifyListeners();

    // False means resume, stop or a new song took over during the fade.
    if (!await _fadeVolume(0)) return;

    final generation = _fadeGeneration;
    _isFadingOut = false;
    await player.pause();

    final target = player.position - _rewindOnPause;
    await player.seek(target.isNegative ? Duration.zero : target);

    // Restore full volume so resuming from the notification (which bypasses
    // resume() below) isn't silent.
    if (generation == _fadeGeneration) await player.setVolume(1);
  }

  /// Resumes with a fade-in. If called during a fade-out, fades back up from
  /// the current volume without rewinding.
  Future<void> resume() async {
    final player = _audioPlayer;
    if (player == null || _currentSong == null) return;

    _cancelFade();

    if (!player.playing) {
      await player.setVolume(0);
      // play() doesn't complete until playback next pauses or stops.
      unawaited(player.play());
    }
    notifyListeners();

    await _fadeVolume(1);
  }

  void _cancelFade() {
    _fadeGeneration++;
    _isFadingOut = false;
  }

  /// Ramps the volume to [target] over [_fadeDuration]. Returns false if the
  /// fade was cancelled or replaced before finishing.
  Future<bool> _fadeVolume(double target) async {
    final player = _audioPlayer!;
    final generation = ++_fadeGeneration;
    final start = player.volume;
    final stepDuration = _fadeDuration ~/ _fadeSteps;

    for (var step = 1; step <= _fadeSteps; step++) {
      await Future.delayed(stepDuration);
      if (generation != _fadeGeneration) return false;
      await player.setVolume(start + (target - start) * step / _fadeSteps);
    }
    return generation == _fadeGeneration;
  }

  Future<void> togglePlayPause() async {
    if (_isPlaying) {
      await pause();
    } else {
      await resume();
    }
  }

  Future<void> stop() async {
    _cancelFade();
    if (_audioPlayer != null) {
      await _audioPlayer!.stop();
      await _audioPlayer!.setVolume(1);
    }
    _currentSong = null;
    notifyListeners();
  }
}

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/move.dart';
import '../models/student.dart';
import '../providers/app_state.dart';
import '../theme.dart';
import '../utils/date_format.dart';
import '../utils/move_sort.dart';
import '../widgets/move_description_dialog.dart';

class StudentDetailScreen extends StatefulWidget {
  const StudentDetailScreen({
    super.key,
    required this.studentId,
    this.sessionExposureDeltas = const {},
  });

  final String studentId;

  /// In-memory session exposure deltas for the current session, if any.
  /// Keyed studentId -> moveId -> net delta. Defaults to empty when
  /// accessed outside a session (e.g. from the Students tab).
  final Map<String, Map<String, int>> sessionExposureDeltas;

  @override
  State<StudentDetailScreen> createState() => _StudentDetailScreenState();
}

class _StudentDetailScreenState extends State<StudentDetailScreen> {
  Role? _roleFilter; // null = show all roles the student has

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final student = appState.students
        .where((s) => s.id == widget.studentId)
        .firstOrNull;

    if (student == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Student')),
        body: const Center(child: Text('Student not found.')),
      );
    }

    final visibleRoles =
        (_roleFilter != null ? [_roleFilter!] : student.roles.toList())
          ..sort((a, b) => a.name.compareTo(b.name));

    return Scaffold(
      appBar: AppBar(
        title: Text(student.name),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            tooltip: 'Edit student',
            onPressed: () => _showEditStudent(context, student),
          ),
        ],
      ),
      body: Column(
        children: [
          _BpmSection(student: student, roles: visibleRoles),
          if (student.roles.length > 1)
            _RoleFilterBar(
              roles: student.roles,
              selected: _roleFilter,
              onChanged: (r) => setState(() => _roleFilter = r),
            ),
          const Divider(height: 1),
          Expanded(
            child: _MovesList(
              student: student,
              visibleRoles: visibleRoles,
              sessionExposureDeltas: widget.sessionExposureDeltas,
            ),
          ),
        ],
      ),
    );
  }
}

class _BpmSection extends StatelessWidget {
  const _BpmSection({required this.student, required this.roles});

  final Student student;
  final List<Role> roles;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final isDark = brightness == Brightness.dark;
    final bannerColor = isDark
        ? AppTheme.tealDark.withValues(alpha: 0.15)
        : AppTheme.teal.withValues(alpha: 0.06);
    final iconColor = isDark ? AppTheme.tealDark : AppTheme.teal;

    return Container(
      width: double.infinity,
      color: bannerColor,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Wrap(
        spacing: 24,
        runSpacing: 8,
        children: roles.map((role) {
          final bpm = student.bpm[role];
          return InkWell(
            onTap: () => _editBpm(context, student, role),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.speed, size: 18, color: iconColor),
                const SizedBox(width: 6),
                Text(
                  '${role == Role.lead ? "Lead" : "Follow"} max BPM: ',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                Text(
                  bpm != null ? '$bpm' : 'Not set',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: iconColor,
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(Icons.edit, size: 14, color: Colors.grey),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }
}

void _editBpm(BuildContext context, Student student, Role role) {
  final controller = TextEditingController(
    text: student.bpm[role]?.toString() ?? '',
  );
  showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('${role == Role.lead ? "Lead" : "Follow"} max BPM'),
      content: TextField(
        controller: controller,
        keyboardType: TextInputType.number,
        autofocus: true,
        decoration: const InputDecoration(labelText: 'BPM'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () {
            final value = int.tryParse(controller.text.trim());
            if (value != null) {
              ctx.read<AppState>().setBpm(student.id, role, value);
            }
            Navigator.pop(ctx);
          },
          child: const Text('Save'),
        ),
      ],
    ),
  );
}

class _RoleFilterBar extends StatelessWidget {
  const _RoleFilterBar({
    required this.roles,
    required this.selected,
    required this.onChanged,
  });

  final Set<Role> roles;
  final Role? selected;
  final ValueChanged<Role?> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Wrap(
        spacing: 8,
        children: [
          ChoiceChip(
            label: const Text('Both'),
            selected: selected == null,
            onSelected: (_) => onChanged(null),
          ),
          ...roles.map(
            (r) => ChoiceChip(
              label: Text(r == Role.lead ? 'Lead' : 'Follow'),
              selected: selected == r,
              onSelected: (_) => onChanged(r),
            ),
          ),
        ],
      ),
    );
  }
}

class _MovesList extends StatelessWidget {
  const _MovesList({
    required this.student,
    required this.visibleRoles,
    required this.sessionExposureDeltas,
  });

  final Student student;
  final List<Role> visibleRoles;
  final Map<String, Map<String, int>> sessionExposureDeltas;

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final moves = sortedMoves(appState.catalog).where((move) {
      // Only show moves that apply to at least one visible role
      return visibleRoles.any((role) => move.appliesTo(role));
    }).toList();

    if (moves.isEmpty) {
      return const Center(child: Text('No moves in catalog yet.'));
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: moves.length,
      itemBuilder: (context, i) {
        final move = moves[i];
        return _MoveRow(
          student: student,
          move: move,
          roles: visibleRoles,
          sessionExposureDeltas: sessionExposureDeltas,
        );
      },
    );
  }
}

class _MoveRow extends StatelessWidget {
  const _MoveRow({
    required this.student,
    required this.move,
    required this.roles,
    required this.sessionExposureDeltas,
  });

  final Student student;
  final Move move;
  final List<Role> roles;
  final Map<String, Map<String, int>> sessionExposureDeltas;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              onTap: () =>
                  showMovePopup(context, move, const <String, Set<Role>>{}),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          move.name,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        if (move.hasDescription)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              move.description!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color: Colors.grey.shade500,
                                    fontStyle: FontStyle.italic,
                                  ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.info_outline,
                    size: 14,
                    color: Colors.grey.shade500,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            ...roles.map((role) {
              final progress = student.progressFor(move.id, role);
              final sessionDelta =
                  sessionExposureDeltas[student.id]?[move.id] ?? 0;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Role label + level selector
                    Row(
                      children: [
                        SizedBox(
                          width: 56,
                          child: Text(
                            role == Role.lead ? 'Lead' : 'Follow',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: Colors.grey.shade600),
                          ),
                        ),
                        Expanded(
                          child: _LevelSelector(
                            level: progress.level,
                            onChanged: (level) => context
                                .read<AppState>()
                                .setLevel(student.id, move.id, role, level),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    // Exposure row — labeled, dated, with session delta
                    Padding(
                      padding: const EdgeInsets.only(left: 56),
                      child: _CounterRow(
                        label: 'Taught',
                        count: progress.exposures,
                        lastDate: progress.lastExposure,
                        nullDateLabel: 'unknown',
                        sessionDelta: sessionDelta,
                        onAdjust: (delta) =>
                            context.read<AppState>().adjustExposureForStudent(
                              student.id,
                              move.id,
                              role,
                              delta,
                            ),
                        canDecrement: progress.exposures > 0,
                      ),
                    ),
                    // Practice row — labeled, dated
                    Padding(
                      padding: const EdgeInsets.only(left: 56, top: 2),
                      child: _CounterRow(
                        label: 'Practiced',
                        count: progress.practiceCount,
                        lastDate: progress.lastPracticed,
                        nullDateLabel:
                            null, // no date yet is normal, don't say "unknown"
                        onAdjust: (delta) =>
                            context.read<AppState>().adjustPracticeCount(
                              student.id,
                              move.id,
                              role,
                              delta,
                            ),
                        canDecrement: progress.practiceCount > 0,
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}

/// Compact -/count/+ control for adjusting exposure count by 1.
/// A labeled counter row showing count, optional date, an optional session
/// delta badge, and +/- stepper buttons. Used for both "Taught" (exposure)
/// and "Practiced" rows under each move.
class _CounterRow extends StatelessWidget {
  const _CounterRow({
    required this.label,
    required this.count,
    required this.lastDate,
    required this.onAdjust,
    required this.canDecrement,
    this.nullDateLabel,
    this.sessionDelta = 0,
  });

  final String label;
  final int count;
  // ISO-8601 date string, or null if never.
  final String? lastDate;
  // What to show when lastDate is null and count > 0. If null, shows nothing.
  final String? nullDateLabel;
  final ValueChanged<int> onAdjust;
  final bool canDecrement;
  final int sessionDelta;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final teal = isDark ? AppTheme.tealDark : AppTheme.teal;
    final formattedDate = lastDate != null ? formatShortDate(lastDate!) : null;
    final dateText = formattedDate ?? (count > 0 ? nullDateLabel : null);

    return Row(
      children: [
        Text(
          '$label: ${count}×',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: teal),
        ),
        if (sessionDelta != 0) ...[
          const SizedBox(width: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            decoration: BoxDecoration(
              color: sessionDelta > 0
                  ? AppTheme.gold.withValues(alpha: 0.85)
                  : Colors.red.shade400,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              sessionDelta > 0 ? '+$sessionDelta' : '$sessionDelta',
              style: const TextStyle(
                fontSize: 9,
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
        if (dateText != null) ...[
          Text(
            '  ·  $dateText',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Colors.grey.shade500,
              fontStyle: FontStyle.italic,
            ),
          ),
        ],
        const Spacer(),
        _StepperButton(
          icon: Icons.remove,
          tooltip: 'Decrease $label',
          onPressed: canDecrement ? () => onAdjust(-1) : null,
        ),
        _StepperButton(
          icon: Icons.add,
          tooltip: 'Increase $label',
          onPressed: () => onAdjust(1),
        ),
      ],
    );
  }
}

class _StepperButton extends StatelessWidget {
  const _StepperButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: Icon(icon, size: 14),
      tooltip: tooltip,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
      onPressed: onPressed,
    );
  }
}

class _LevelSelector extends StatelessWidget {
  const _LevelSelector({required this.level, required this.onChanged});

  final ProficiencyLevel level;
  final ValueChanged<ProficiencyLevel> onChanged;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final isDark = brightness == Brightness.dark;
    final unselectedBg = isDark
        ? const Color(0xFF2A3032)
        : Colors.grey.shade100;
    final unselectedBorder = isDark
        ? const Color(0xFF3A4144)
        : Colors.grey.shade300;
    final unselectedText = isDark ? Colors.grey.shade500 : Colors.grey.shade500;

    return Row(
      children: ProficiencyLevel.values.map((l) {
        final isSelected = l == level;
        final selectedColor = AppTheme.levelColor(l.index, brightness);
        final selectedText = l.index >= 3
            ? (isDark ? AppTheme.surfaceDark : Colors.white)
            : (isDark ? AppTheme.onSurfaceDark : AppTheme.charcoal);

        return Expanded(
          child: GestureDetector(
            onTap: () => onChanged(l),
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 2),
              height: 28,
              decoration: BoxDecoration(
                color: isSelected ? selectedColor : unselectedBg,
                borderRadius: BorderRadius.circular(6),
                border: isSelected ? null : Border.all(color: unselectedBorder),
              ),
              alignment: Alignment.center,
              child: Text(
                l.shortLabel,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                  color: isSelected ? selectedText : unselectedText,
                ),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}

/// Compact inline row showing practice count + last date + +/- controls.
void _showEditStudent(BuildContext context, Student student) {
  final nameController = TextEditingController(text: student.name);
  final roles = Set<Role>.from(student.roles);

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
            Text('Edit student', style: Theme.of(ctx).textTheme.titleLarge),
            const SizedBox(height: 16),
            TextField(
              controller: nameController,
              decoration: const InputDecoration(
                labelText: 'Name',
                border: OutlineInputBorder(),
              ),
              textCapitalization: TextCapitalization.words,
            ),
            const SizedBox(height: 16),
            Text('Roles', style: Theme.of(ctx).textTheme.labelLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                FilterChip(
                  label: const Text('Lead'),
                  selected: roles.contains(Role.lead),
                  onSelected: (sel) => setState(() {
                    if (sel) {
                      roles.add(Role.lead);
                    } else {
                      roles.remove(Role.lead);
                    }
                  }),
                ),
                FilterChip(
                  label: const Text('Follow'),
                  selected: roles.contains(Role.follow),
                  onSelected: (sel) => setState(() {
                    if (sel) {
                      roles.add(Role.follow);
                    } else {
                      roles.remove(Role.follow);
                    }
                  }),
                ),
              ],
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: () {
                final name = nameController.text.trim();
                if (name.isEmpty || roles.isEmpty) return;
                ctx.read<AppState>().updateStudent(
                  student.copyWith(name: name, roles: roles),
                );
                Navigator.pop(ctx);
              },
              child: const Text('Save changes'),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => _confirmDeleteStudent(ctx, student),
              style: TextButton.styleFrom(foregroundColor: Colors.red),
              child: const Text('Delete student'),
            ),
          ],
        ),
      ),
    ),
  );
}

void _confirmDeleteStudent(BuildContext context, Student student) {
  showDialog(
    context: context,
    builder: (dialogCtx) => AlertDialog(
      title: const Text('Delete student?'),
      content: Text(
        'This permanently removes ${student.name} and all their progress data.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogCtx),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () {
            dialogCtx.read<AppState>().deleteStudent(student.id);
            Navigator.pop(dialogCtx); // close confirm dialog
            Navigator.pop(dialogCtx); // close edit sheet
            Navigator.pop(dialogCtx); // close detail screen
          },
          style: TextButton.styleFrom(foregroundColor: Colors.red),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
}

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform;
import 'package:file_selector/file_selector.dart';
import 'package:share_plus/share_plus.dart';

import 'package:flutter/material.dart';
import 'package:checkmate/theme/cm_theme.dart';

import '../services/teacher_analytics.dart';
import '../services/teacher_analytics_excel.dart';

part 'teacher_analytics_charts.dart';
part 'teacher_analytics_questions.dart';

typedef _Selection = ({int subject, int section, int exam});
const _all = (subject: 0, section: 0, exam: 0);

String _pct(double? x) => x == null
    ? '—'
    : '${x.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '')}%';

class _Scope {
  const _Scope(
    this.selection,
    this.subjects,
    this.sections,
    this.exams,
    this.classIds,
  );
  final _Selection selection;
  final Map<int, String> subjects, sections, exams;
  final Set<int> classIds;
  String get subject => subjects[selection.subject]!;
  String get section => sections[selection.section]!;
  String get exam => exams[selection.exam]!;
}

class TeacherAnalyticsPanel extends StatefulWidget {
  const TeacherAnalyticsPanel({
    super.key,
    required this.classes,
    required this.exams,
    required this.attemptsByExam,
    required this.onRefresh,
  });

  final List<AnalyticsJson> classes, exams;
  final Map<int, List<AnalyticsJson>> attemptsByExam;
  final Future<void> Function() onRefresh;

  @override
  State<TeacherAnalyticsPanel> createState() => _TeacherAnalyticsPanelState();
}

class _TeacherAnalyticsPanelState extends State<TeacherAnalyticsPanel> {
  _Selection _selected = _all;
  bool _busy = false;
  String _subjectLabel(Map subject) {
    final code = '${subject['code'] ?? ''}'.trim();
    final name = '${subject['name'] ?? 'Subject'}'.trim();
    return code.isEmpty ? name : '$code · $name';
  }

  String _classLabel(AnalyticsJson c) => [
    '${c['section'] ?? 'Section'}',
    if ('${c['school_year'] ?? ''}'.isNotEmpty) '${c['school_year']}',
    if ('${c['semester'] ?? ''}'.isNotEmpty) '${c['semester']}',
  ].join(' · ');

  Set<int> _classIds(AnalyticsJson exam) {
    final ids = <int>{};
    final primary = analyticsId(exam['class_id']);
    if (primary != null) ids.add(primary);
    final assigned = exam['class_ids'];
    if (assigned is List) {
      ids.addAll(assigned.map(analyticsId).whereType<int>());
    }
    return ids;
  }

  _Scope _options(_Selection choice) {
    final (:subject, :section, :exam) = choice;
    final subjects = <int, String>{0: 'All subjects'};
    for (final c in widget.classes) {
      final subject = c['subject'];
      if (subject is Map) {
        final id = analyticsId(subject['id']);
        if (id != null) subjects[id] = _subjectLabel(subject);
      }
    }
    final subjectId = subjects.containsKey(subject) ? subject : 0;
    final sections = <int, String>{0: 'All sections'};
    for (final c in widget.classes) {
      final id = analyticsId(c['id']);
      final subject = c['subject'];
      if (id == null ||
          (subjectId != 0 &&
              (subject is! Map || analyticsId(subject['id']) != subjectId))) {
        continue;
      }
      sections[id] = subjectId == 0 && subject is Map
          ? '${subject['code'] ?? subject['name'] ?? 'Subject'} · ${_classLabel(c)}'
          : _classLabel(c);
    }
    final sectionId = subjectId == subject && sections.containsKey(section)
        ? section
        : 0;
    final selectedClasses = sections.keys
        .where((id) => id != 0 && (sectionId == 0 || sectionId == id))
        .toSet();
    final exams = <int, String>{0: 'All examinations'};
    for (final e in widget.exams) {
      final id = analyticsId(e['id']);
      if (id != null &&
          e['creation_mode'] != 'manual' &&
          _classIds(e).any(selectedClasses.contains)) {
        exams[id] = '${e['title'] ?? 'Untitled examination'}';
      }
    }
    final examId =
        sectionId == section && subjectId == subject && exams.containsKey(exam)
        ? exam
        : 0;

    return _Scope(
      (subject: subjectId, section: sectionId, exam: examId),
      subjects,
      sections,
      exams,
      selectedClasses,
    );
  }

  @override
  void didUpdateWidget(covariant TeacherAnalyticsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    _selected = _options(_selected).selection;
  }

  Future<void> _run(Future<void> Function() action, String error) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _export(
    BuildContext button,
    _Scope scope,
    TeacherAnalyticsSummary summary,
  ) async {
    const name = 'CheckMate-Smart-Analytics.xlsx';
    final bytes = teacherAnalyticsExcel(
      summary,
      subject: scope.subject,
      section: scope.section,
      examination: scope.exam,
    );
    final file = XFile.fromData(
      bytes,
      mimeType:
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      name: name,
    );
    if (kIsWeb) {
      await file.saveTo(name);
    } else if ([
      TargetPlatform.iOS,
      TargetPlatform.android,
    ].contains(defaultTargetPlatform)) {
      final box = button.findRenderObject()! as RenderBox;
      await SharePlus.instance.share(
        ShareParams(
          files: [file],
          fileNameOverrides: [name],
          subject: 'CheckMate Smart Analytics',
          sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
        ),
      );
    } else {
      final dest = await getSaveLocation(
        suggestedName: name,
        acceptedTypeGroups: [
          const XTypeGroup(
            label: 'Excel workbook',
            extensions: ['xlsx'],
            uniformTypeIdentifiers: ['org.openxmlformats.spreadsheetml.sheet'],
          ),
        ],
      );
      if (dest != null) await file.saveTo(dest.path);
    }
  }

  void _apply(_Selection selection) =>
      setState(() => _selected = _options(selection).selection);
  Future<void> _openFilters(_Scope current) async {
    var draft = current;
    final result = await showModalBottomSheet<_Selection>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: CmTheme.cardSurface(context),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: Text('Filters', style: _heading(ctx))),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                for (final field in _fields(
                  draft,
                  (v) => update(() => draft = _options(v)),
                )) ...[const SizedBox(height: 14), field],
                const SizedBox(height: 22),
                Row(
                  children: [
                    OutlinedButton(
                      onPressed: () => update(() => draft = _options(_all)),
                      child: const Text('Reset'),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        style: _button(ctx),
                        onPressed: () => Navigator.pop(ctx, draft.selection),
                        child: const Text('Apply filters'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (mounted && result != null) _apply(result);
  }

  List<Widget> _fields(_Scope scope, ValueChanged<_Selection> change) {
    final v = scope.selection;
    return [
      _Field(
        'Subject',
        Icons.menu_book_outlined,
        scope.subjects,
        v.subject,
        (n) => change((subject: n, section: 0, exam: 0)),
      ),
      _Field(
        'Section',
        Icons.people_outline,
        scope.sections,
        v.section,
        (n) => change((subject: v.subject, section: n, exam: 0)),
      ),
      _Field(
        'Examination',
        Icons.assignment_outlined,
        scope.exams,
        v.exam,
        (n) => change((subject: v.subject, section: v.section, exam: n)),
      ),
    ];
  }

  Widget _filters(_Scope scope, bool compact) {
    final fields = _fields(scope, _apply);
    if (!compact)
      return Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (int i = 0; i < 3; i++) ...[
            Expanded(flex: const [14, 8, 10][i], child: fields[i]),
            const SizedBox(width: 12),
          ],
          _Box(
            radius: 10,
            child: IconButton(
              tooltip: 'Reset filters',
              onPressed: () => _apply(_all),
              icon: const Icon(Icons.restart_alt, size: 21),
              constraints: const BoxConstraints.tightFor(width: 42, height: 42),
            ),
          ),
        ],
      );
    final short = scope.subject.split(' · ').first;
    return _Box(
      radius: 11,
      child: InkWell(
        onTap: () => _openFilters(scope),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: Row(
            children: [
              Icon(Icons.tune, size: 20, color: _accent(context)),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$short · ${scope.section}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      scope.exam,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _meta(context),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.keyboard_arrow_down, size: 20),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scope = _options(_selected);
    final summary = TeacherAnalyticsSummary.fromAttempts(
      examTitles: Map.fromEntries(
        scope.exams.entries.where(
          (e) =>
              e.key != 0 &&
              (scope.selection.exam == 0 || scope.selection.exam == e.key),
        ),
      ),
      classIds: scope.classIds,
      attemptsByExam: widget.attemptsByExam,
    );
    return LayoutBuilder(
      builder: (ctx, b) {
        final scale = MediaQuery.textScalerOf(ctx).scale(14) / 14;
        final compact = b.maxWidth < 720 * math.max(1, scale);
        final gap = SizedBox(height: compact ? 12 : 16);
        final title = Text(
          'Smart Analytics',
          style: TextStyle(
            fontSize: compact ? (b.maxWidth < 330 ? 20 : 22) : 28,
            letterSpacing: -.7,
            fontWeight: FontWeight.w700,
            color: CmTheme.primaryInk(ctx),
          ),
        );
        final tiny = b.maxWidth < 292 * scale;
        final help = IconButton(
          tooltip: 'About these results',
          icon: const Icon(Icons.info_outline, size: 19),
          onPressed: () => _about(ctx),
        );
        final actions = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Refresh analytics',
              icon: _busy
                  ? const SizedBox.square(
                      dimension: 17,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh, size: 21),
              onPressed: _busy
                  ? null
                  : () =>
                        _run(widget.onRefresh, 'Could not refresh analytics.'),
            ),
            if (!compact) const SizedBox(width: 8),
            Builder(
              builder: (button) {
                final export = summary.checked == 0 || _busy
                    ? null
                    : () => _run(
                        () => _export(button, scope, summary),
                        'Could not export the report. Please try again.',
                      );
                if (compact)
                  return _Box(
                    radius: 10,
                    child: IconButton(
                      tooltip: 'Export report',
                      onPressed: export,
                      icon: const Icon(Icons.file_download_outlined, size: 21),
                    ),
                  );
                return FilledButton.icon(
                  style: _button(ctx),
                  onPressed: export,
                  icon: const Icon(Icons.file_download_outlined, size: 19),
                  label: const Text('Export report'),
                );
              },
            ),
          ],
        );
        return DefaultTextStyle.merge(
          style: TextStyle(
            color: CmTheme.primaryInk(ctx),
            fontFamily: CmTheme.fontFamily,
            fontSize: 14,
            height: 1.32,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(child: title),
                        help,
                      ],
                    ),
                  ),
                  if (!tiny) actions,
                ],
              ),
              if (tiny) Align(alignment: Alignment.centerRight, child: actions),
              gap,
              _filters(scope, compact),
              gap,
              if (summary.checked == 0)
                const _Notice(
                  'No completed scanned examination results for this selection. Scan and verify answer sheets or try another filter. Manual score-only assessments are excluded.',
                )
              else ...[
                _Metrics(summary, compact),
                gap,
                _Charts(summary, compact),
                gap,
                if (summary.items.isNotEmpty) ...[
                  _Questions(
                    key: ValueKey(scope.selection),
                    summary: summary,
                    compact: compact,
                    multiple: scope.selection.exam == 0,
                  ),
                  gap,
                ],
                Text(
                  'Only completed scans with finalized scores are included. Manual assessments are excluded.',
                  style: _meta(ctx),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _Field extends StatelessWidget {
  const _Field(this.label, this.icon, this.options, this.value, this.change);
  final String label;
  final IconData icon;
  final Map<int, String> options;
  final int value;
  final ValueChanged<int> change;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        label,
        style: TextStyle(
          color: CmTheme.primaryInk(context),
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
      const SizedBox(height: 6),
      _Box(
        radius: 10,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              Icon(icon, size: 18, color: CmTheme.mutedInk(context)),
              const SizedBox(width: 9),
              Expanded(
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<int>(
                    isExpanded: true,
                    value: value,
                    menuMaxHeight: 380,
                    itemHeight: null,
                    borderRadius: BorderRadius.circular(11),
                    dropdownColor: CmTheme.cardSurface(context),
                    style: TextStyle(
                      color: CmTheme.primaryInk(context),
                      fontSize: 14,
                      fontFamily: CmTheme.fontFamily,
                    ),
                    icon: Icon(
                      Icons.keyboard_arrow_down,
                      size: 19,
                      color: CmTheme.mutedInk(context),
                    ),
                    selectedItemBuilder: (ctx) => [
                      for (final name in options.values)
                        Container(
                          alignment: Alignment.centerLeft,
                          constraints: const BoxConstraints(minHeight: 42),
                          child: Tooltip(
                            message: name,
                            child: Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                    ],
                    items: [
                      for (final e in options.entries)
                        DropdownMenuItem(
                          value: e.key,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Text(e.value),
                          ),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) change(v);
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

class _Box extends StatelessWidget {
  const _Box({required this.child, this.radius = 14});
  final Widget child;
  final double radius;
  @override
  Widget build(BuildContext context) => Material(
    color: CmTheme.cardSurface(context),
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      side: BorderSide(color: CmTheme.hairline(context)),
      borderRadius: BorderRadius.circular(radius),
    ),
    child: DefaultTextStyle.merge(
      style: TextStyle(
        color: CmTheme.primaryInk(context),
        fontSize: 14,
        fontFamily: CmTheme.fontFamily,
        height: 1.32,
      ),
      child: child,
    ),
  );
}

class _Notice extends StatelessWidget {
  const _Notice(this.message);
  final String message;
  @override
  Widget build(BuildContext context) => _Box(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Text(message, style: _meta(context, 14)),
    ),
  );
}

bool _dark(BuildContext c) => Theme.of(c).brightness == Brightness.dark;
Color _accent(BuildContext c) =>
    _dark(c) ? const Color(0xff9bb7ff) : const Color(0xff3459cf);
TextStyle _heading(BuildContext c, [double size = 17]) => TextStyle(
  fontSize: size,
  fontWeight: FontWeight.w700,
  color: CmTheme.primaryInk(c),
  letterSpacing: -.22,
);
TextStyle _meta(BuildContext c, [double size = 13]) =>
    TextStyle(color: CmTheme.mutedInk(c), fontSize: size);
ButtonStyle _button(BuildContext c) => FilledButton.styleFrom(
  backgroundColor: _dark(c) ? const Color(0xff4261cd) : CmTheme.navy,
  foregroundColor: Colors.white,
  minimumSize: const Size(0, 43),
  visualDensity: VisualDensity.standard,
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
);
void _about(BuildContext c) => showDialog<void>(
  context: c,
  builder: (ctx) => AlertDialog(
    backgroundColor: CmTheme.cardSurface(ctx),
    title: const Text('Reading the results'),
    scrollable: true,
    content: const Text(
      'For each exam, the latest completed attempt per student is considered. Scans awaiting verification and manual assessments are excluded.\n\nAverage score is the mean of the percentage scores. Bars count attempts in each score range.\n\nItem difficulty uses the share of correct answers.\nEasy · 80% or higher\nModerate · 40% to under 80%\nDifficult · Below 40%\n\nMissed responses include blanks. Expand a question to review the answer key and common mistakes.',
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(ctx),
        child: const Text('Close'),
      ),
    ],
  ),
);

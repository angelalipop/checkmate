import 'package:checkmate/theme/cm_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/api_service.dart';
import '../services/auth_storage.dart';
import '../services/my_subjects_api_service.dart';

/// Entry item passed into [showScorebookReviewModal] for each student in the
/// current review pass (either a single student or all `needs_review` students
/// for an assessment in the active section).
class ScorebookReviewItem {
  const ScorebookReviewItem({
    required this.student,
    required this.cell,
    required this.attemptId,
  });

  final Map<String, dynamic> student;
  final Map<String, dynamic> cell;
  final int attemptId;
}

/// Opens the Stage-2 **Verify Student Answers & Scanning Details** modal
/// directly from the Section Scorebook, with:
/// - `< Prev` / `Next >` stepper across all flagged sheets in the section
/// - Plain red `Double Shade` and `Can't Read Handwriting` notices only on flagged items
/// - Clickable `Needs Review` pill to confirm an item as `0 pts`
/// - Always-enabled `Record & Review Later` / `Confirm & Record Score` button
/// - Optional `Edit Total Score` shortcut for manual overrides / bonus points
///
/// Returns `true` if at least one student attempt was saved/updated.
Future<bool?> showScorebookReviewModal(
  BuildContext context, {
  required int classId,
  required String subjectDisplay,
  required String sectionName,
  required Map<String, dynamic> assessment,
  required List<ScorebookReviewItem> queue,
  int initialIndex = 0,
  Future<void> Function(
    Map<String, dynamic> student,
    Map<String, dynamic> cell,
  )?
  onEditTotalScore,
}) {
  if (queue.isEmpty) return Future<bool?>.value(false);

  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    barrierColor: CmTheme.scorebookDialogBackdrop,
    builder: (dialogContext) => Dialog(
      backgroundColor: CmTheme.cardSurface(dialogContext),
      surfaceTintColor: CmTheme.transparent,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(CmTheme.radiusCard),
      ),
      insetPadding: const EdgeInsets.all(CmTheme.space2xl),
      insetAnimationDuration: Duration.zero,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 860,
          maxHeight: MediaQuery.sizeOf(dialogContext).height * 0.90,
        ),
        child: _ScorebookReviewDialogBody(
          classId: classId,
          subjectDisplay: subjectDisplay,
          sectionName: sectionName,
          assessment: assessment,
          queue: List<ScorebookReviewItem>.of(queue),
          initialIndex: initialIndex.clamp(0, queue.length - 1),
          onEditTotalScore: onEditTotalScore,
        ),
      ),
    ),
  );
}

class _UpperCaseFormatter extends TextInputFormatter {
  const _UpperCaseFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final upper = newValue.text.toUpperCase();
    if (upper == newValue.text) return newValue;
    return newValue.copyWith(
      text: upper,
      selection: newValue.selection,
      composing: TextRange.empty,
    );
  }
}

class _EditableAnswer {
  _EditableAnswer({
    required this.questionId,
    required this.sectionId,
    required this.sectionName,
    required this.sectionType,
    required this.questionNumber,
    required this.points,
    required this.correctAnswer,
    required this.acceptableAnswers,
    required this.value,
    required this.confidence,
    required this.doubleShade,
    required this.lightShade,
    required this.cantRead,
    required this.needsReview,
  });

  final int questionId;
  final int sectionId;
  final String sectionName;
  final String sectionType;
  final int questionNumber;
  final double points;
  final String correctAnswer;
  final Set<String> acceptableAnswers;

  String value;
  double confidence;
  bool doubleShade;
  bool lightShade;
  bool cantRead;
  bool needsReview;
  bool confirmedZero = false;
  bool overridden = false;
}

class _ScorebookReviewDialogBody extends StatefulWidget {
  const _ScorebookReviewDialogBody({
    required this.classId,
    required this.subjectDisplay,
    required this.sectionName,
    required this.assessment,
    required this.queue,
    required this.initialIndex,
    this.onEditTotalScore,
  });

  final int classId;
  final String subjectDisplay;
  final String sectionName;
  final Map<String, dynamic> assessment;
  final List<ScorebookReviewItem> queue;
  final int initialIndex;
  final Future<void> Function(
    Map<String, dynamic> student,
    Map<String, dynamic> cell,
  )?
  onEditTotalScore;

  @override
  State<_ScorebookReviewDialogBody> createState() =>
      _ScorebookReviewDialogBodyState();
}

class _ScorebookReviewDialogBodyState
    extends State<_ScorebookReviewDialogBody> {
  late int _queueIndex;
  bool _loading = true;
  bool _saving = false;
  bool _anySaved = false;
  String? _error;

  // Cached per-question acceptable answers for Identification live scoring.
  final Map<int, Set<String>> _acceptableCache = {};
  List<_EditableAnswer> _answers = const [];
  final Map<int, TextEditingController> _idControllers = {};

  ScorebookReviewItem get _currentItem => widget.queue[_queueIndex];

  int get _examId => int.tryParse('${widget.assessment['id'] ?? ''}') ?? 0;

  @override
  void initState() {
    super.initState();
    _queueIndex = widget.initialIndex;
    _loadCurrentAttempt();
  }

  @override
  void dispose() {
    _disposeControllers();
    super.dispose();
  }

  void _disposeControllers() {
    for (final c in _idControllers.values) {
      c.dispose();
    }
    _idControllers.clear();
  }

  String _studentName(Map<String, dynamic> s) {
    final last = (s['last_name']?.toString() ?? '').trim().toUpperCase();
    final first = (s['first_name']?.toString() ?? '').trim().toUpperCase();
    if (last.isNotEmpty && first.isNotEmpty) return '$last, $first';
    return '$last $first'.trim();
  }

  String _normalizeType(Object? raw) {
    final t = raw?.toString().trim().toLowerCase() ?? '';
    return switch (t) {
      'multiple_choice' ||
      'multiple choice' ||
      'mc' ||
      'mcq' => 'multiple_choice',
      'true_false' || 'true or false' || 'true/false' || 'tf' => 'true_false',
      'identification' || 'identify' || 'id' => 'identification',
      _ => t,
    };
  }

  Future<void> _loadCurrentAttempt() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final token = await AuthStorage.getToken();
      if (token == null || token.isEmpty) {
        throw Exception('Your session has expired. Please log in again.');
      }

      final detail = await MySubjectsApi.getAttemptDetail(
        token,
        _currentItem.attemptId,
      );
      final rawAnswers = (detail['answers'] as List?) ?? const [];

      final parsed = <_EditableAnswer>[];
      for (final entry in rawAnswers.whereType<Map>()) {
        final qId = int.tryParse('${entry['question_id'] ?? ''}') ?? 0;
        final secId = int.tryParse('${entry['section_id'] ?? ''}') ?? 0;
        final secName = entry['section_name']?.toString() ?? 'Section';
        final secType = _normalizeType(entry['question_type']);
        final qNum = int.tryParse('${entry['question_number'] ?? ''}') ?? 0;
        final pts = double.tryParse('${entry['points'] ?? ''}') ?? 1.0;
        final correct = (entry['correct_answer']?.toString() ?? '').trim();
        final rawAns = (entry['raw_answer'] ?? entry['recognized_answer'] ?? '')
            .toString()
            .trim();
        final upperAns = rawAns.toUpperCase();
        final conf = double.tryParse('${entry['confidence'] ?? ''}') ?? 1.0;
        final verStatus =
            (entry['verification_status']?.toString() ?? 'verified')
                .trim()
                .toLowerCase();

        // Fetch acceptable answers once per identification question.
        Set<String> acceptables = const {};
        if (secType == 'identification' && qId > 0) {
          if (!_acceptableCache.containsKey(qId)) {
            try {
              final alts = await ApiService.getAcceptableAnswers(token, qId);
              _acceptableCache[qId] = {
                for (final a in alts)
                  (a['answer']?.toString() ?? '')
                      .trim()
                      .toUpperCase()
                      .replaceAll(RegExp(r'\s+'), ' '),
              }..remove('');
            } catch (_) {
              _acceptableCache[qId] = const {};
            }
          }
          acceptables = _acceptableCache[qId] ?? const {};
        }

        final isDoubleShade =
            secType != 'identification' &&
            (upperAns == 'MULTIPLE' || upperAns == 'AMBIGUOUS');
        final isCantRead =
            secType == 'identification' &&
            (upperAns == 'OCR PENDING' ||
                (verStatus == 'needs_review' &&
                    (upperAns.isEmpty || upperAns == 'UNANSWERED')));
        final needsReview = verStatus == 'needs_review';

        final cleanVal =
            (upperAns == 'UNANSWERED' ||
                upperAns == 'MULTIPLE' ||
                upperAns == 'AMBIGUOUS' ||
                upperAns == 'OCR PENDING')
            ? ''
            : rawAns;
        final isLightShade =
            secType != 'identification' &&
            !isDoubleShade &&
            needsReview &&
            cleanVal.isNotEmpty;

        parsed.add(
          _EditableAnswer(
            questionId: qId,
            sectionId: secId,
            sectionName: secName,
            sectionType: secType,
            questionNumber: qNum,
            points: pts,
            correctAnswer: correct,
            acceptableAnswers: acceptables,
            value: secType == 'identification'
                ? cleanVal.toUpperCase()
                : cleanVal,
            confidence: conf,
            doubleShade: isDoubleShade,
            lightShade: isLightShade,
            cantRead: isCantRead,
            needsReview: needsReview,
          ),
        );
      }

      if (!mounted) return;
      _disposeControllers();
      for (final a in parsed) {
        if (a.sectionType == 'identification') {
          _idControllers[a.questionId] = TextEditingController(text: a.value);
        }
      }

      setState(() {
        _answers = parsed;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  String _normalizeForCompare(String raw, String type) {
    final upper = raw.trim().toUpperCase();
    if (upper.isEmpty || upper == 'UNANSWERED') return '';
    if (type == 'true_false') {
      if (upper == 'T' || upper == 'TRUE') return 'T';
      if (upper == 'F' || upper == 'FALSE') return 'F';
    }
    return upper.replaceAll(RegExp(r'\s+'), ' ');
  }

  bool _isCorrect(_EditableAnswer a) {
    if (a.doubleShade || a.cantRead) return false;
    final student = _normalizeForCompare(a.value, a.sectionType);
    if (student.isEmpty) return false;
    final key = _normalizeForCompare(a.correctAnswer, a.sectionType);
    if (key.isNotEmpty && student == key) return true;
    if (a.sectionType == 'identification' &&
        a.acceptableAnswers.contains(student)) {
      return true;
    }
    return false;
  }

  double get _earnedPoints => _answers.fold<double>(
    0,
    (sum, a) => sum + (_isCorrect(a) ? a.points : 0),
  );

  double get _totalPoints =>
      _answers.fold<double>(0, (sum, a) => sum + a.points);

  int get _unresolvedCount => _answers.where((a) => a.needsReview).length;

  String _fmtNum(num v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);

  Future<void> _saveCurrentAttempt() async {
    if (_saving || _loading) return;
    setState(() => _saving = true);

    try {
      final token = await AuthStorage.getToken();
      if (token == null || token.isEmpty) {
        throw Exception('Your session has expired. Please log in again.');
      }

      final student = _currentItem.student;
      final studentId = int.tryParse('${student['id'] ?? ''}');
      final studentNumber = student['student_number']?.toString() ?? '';

      final payload = <Map<String, dynamic>>[
        for (final a in _answers)
          {
            'question_id': a.questionId,
            'section_id': a.sectionId,
            'question_number': a.questionNumber,
            'answer': a.doubleShade && a.needsReview
                ? 'Multiple'
                : a.cantRead && a.needsReview
                ? 'OCR Pending'
                : (a.value.trim().isEmpty
                      ? 'Unanswered'
                      : a.value.trim().toUpperCase()),
            'confidence': a.overridden || a.confirmedZero ? 1.0 : a.confidence,
            'verification_status': a.needsReview ? 'needs_review' : 'verified',
          },
      ];

      await MySubjectsApi.recordScannedAttempt(
        token,
        examId: _examId,
        studentId: studentId,
        classId: widget.classId,
        studentNumber: studentNumber,
        sectionName: widget.sectionName,
        answers: payload,
      );

      if (!mounted) return;
      _anySaved = true;
      final finalized = _unresolvedCount == 0;
      final name = _studentName(student);

      ScaffoldMessenger.of(context).showSnackBar(
        CmTheme.feedbackSnackBar(
          finalized
              ? 'Finalized $name (${_fmtNum(_earnedPoints)}/${_fmtNum(_totalPoints)}).'
              : 'Saved $name for final review.',
          color: finalized ? CmTheme.emeraldSuccess : CmTheme.amberWarning,
        ),
      );

      // If finalized and more flagged papers remain in the queue, advance automatically.
      if (finalized && widget.queue.length > 1) {
        setState(() {
          widget.queue.removeAt(_queueIndex);
          if (_queueIndex >= widget.queue.length) {
            _queueIndex = widget.queue.length - 1;
          }
          _saving = false;
        });
        await _loadCurrentAttempt();
      } else {
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        CmTheme.feedbackSnackBar(
          e.toString().replaceFirst('Exception: ', ''),
          color: CmTheme.redDanger,
        ),
      );
    }
  }

  void _stepQueue(int delta) {
    final next = _queueIndex + delta;
    if (next < 0 || next >= widget.queue.length || _saving) return;
    setState(() => _queueIndex = next);
    _loadCurrentAttempt();
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.assessment['title']?.toString() ?? 'Assessment';
    final student = _currentItem.student;
    final studentSummary =
        '${_studentName(student)} (${student['student_number'] ?? ''}) • ${widget.sectionName}';
    final unresolved = _unresolvedCount;
    final earned = _earnedPoints;
    final total = _totalPoints;
    final pct = total > 0 ? ((earned / total) * 100).round() : 0;

    // Group answers by section_id preserving order.
    final grouped = <int, List<_EditableAnswer>>{};
    for (final a in _answers) {
      grouped.putIfAbsent(a.sectionId, () => []).add(a);
    }

    return ColoredBox(
      color: CmTheme.pageBackground(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Container(
            padding: const EdgeInsets.fromLTRB(20, 14, 12, 14),
            decoration: BoxDecoration(
              color: CmTheme.cardSurface(context),
              border: Border(
                bottom: BorderSide(color: CmTheme.hairline(context)),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: CmTheme.fieldFill(context),
                        borderRadius: BorderRadius.circular(CmTheme.radiusTile),
                      ),
                      child: Icon(
                        Icons.fact_check_outlined,
                        color: CmTheme.primaryInk(context),
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Verify Student Answers & Scanning Details',
                            style: CmTheme.verificationTitleStyle(context),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '$title • ${widget.subjectDisplay}',
                            style: CmTheme.bodyMutedStyle(context),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: _saving
                          ? null
                          : () => Navigator.pop(context, _anySaved),
                      tooltip: 'Close',
                      icon: Icon(Icons.close, color: CmTheme.mutedInk(context)),
                    ),
                  ],
                ),
                if (!_loading && _error == null && unresolved > 0) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: CmTheme.verificationWarningFill(context),
                      borderRadius: BorderRadius.circular(CmTheme.radiusTile),
                      border: Border.all(
                        color: CmTheme.verificationWarningStroke(context),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.warning_amber_rounded,
                          size: 18,
                          color: CmTheme.verificationWarningInk(context),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '$unresolved item(s) flagged for review. Fix them now, click Needs Review to confirm 0 pts, or save for later.',
                            style: CmTheme.calloutTextStyle(context).copyWith(
                              color: CmTheme.verificationWarningInk(context),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),

          // Body
          Expanded(
            child: _loading
                ? Center(
                    child: CircularProgressIndicator(
                      color: CmTheme.primaryInk(context),
                    ),
                  )
                : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.error_outline,
                            size: 40,
                            color: CmTheme.redDanger,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            _error!,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: CmTheme.primaryInk(context),
                            ),
                          ),
                          const SizedBox(height: 12),
                          OutlinedButton(
                            onPressed: _loadCurrentAttempt,
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      // Student Details card
                      _card(
                        context,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                _iconBox(context, Icons.badge_outlined),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    'Student Details',
                                    style: CmTheme.cardTitleStyle(context),
                                  ),
                                ),
                                _statusPill(
                                  context,
                                  text: 'Matched to roster',
                                  icon: Icons.check_circle,
                                  fill: CmTheme.successSoftFill(context),
                                  ink: CmTheme.successPillInk(context),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: CmTheme.fieldFill(context),
                                borderRadius: BorderRadius.circular(
                                  CmTheme.radiusField,
                                ),
                                border: Border.all(
                                  color: CmTheme.hairline(context),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.person_search_outlined,
                                    size: 18,
                                    color: CmTheme.mutedInk(context),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      studentSummary,
                                      style: CmTheme.verificationFieldStyle(
                                        context,
                                      ),
                                    ),
                                  ),
                                  Icon(
                                    Icons.lock_outline,
                                    size: 16,
                                    color: CmTheme.mutedInk(context),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),

                      for (final secAnswers in grouped.values) ...[
                        const SizedBox(height: 12),
                        _buildSectionCard(context, secAnswers),
                      ],
                    ],
                  ),
          ),

          // Footer
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            decoration: BoxDecoration(
              color: CmTheme.cardSurface(context),
              border: Border(top: BorderSide(color: CmTheme.hairline(context))),
            ),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 10,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Live Verified Score',
                      style: CmTheme.trustLabelStyle(context),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${_fmtNum(earned)} / ${_fmtNum(total)}',
                          style: CmTheme.verificationScoreStyle(context),
                        ),
                        const SizedBox(width: 8),
                        _statusPill(
                          context,
                          text: '$pct%',
                          fill: CmTheme.successSoftFill(context),
                          ink: CmTheme.successPillInk(context),
                        ),
                      ],
                    ),
                    if (!_loading && unresolved > 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          'Will save as Needs Review',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: CmTheme.verificationWarningInk(context),
                          ),
                        ),
                      ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (widget.queue.length > 1) ...[
                      OutlinedButton(
                        onPressed: _queueIndex > 0 && !_saving
                            ? () => _stepQueue(-1)
                            : null,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: CmTheme.primaryInk(context),
                          side: BorderSide(color: CmTheme.hairline(context)),
                          minimumSize: const Size(0, 38),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: const Text('< Prev'),
                      ),
                      Text(
                        '${_queueIndex + 1} of ${widget.queue.length}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: CmTheme.mutedInk(context),
                        ),
                      ),
                      OutlinedButton(
                        onPressed:
                            _queueIndex < widget.queue.length - 1 && !_saving
                            ? () => _stepQueue(1)
                            : null,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: CmTheme.primaryInk(context),
                          side: BorderSide(color: CmTheme.hairline(context)),
                          minimumSize: const Size(0, 38),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        child: const Text('Next >'),
                      ),
                    ],
                    if (widget.onEditTotalScore != null)
                      OutlinedButton.icon(
                        onPressed: _saving
                            ? null
                            : () async {
                                final item = _currentItem;
                                Navigator.pop(context, _anySaved);
                                await widget.onEditTotalScore!(
                                  item.student,
                                  item.cell,
                                );
                              },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: CmTheme.primaryInk(context),
                          side: BorderSide(color: CmTheme.hairline(context)),
                          minimumSize: const Size(0, 42),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: const Icon(Icons.edit_outlined, size: 16),
                        label: const Text('Edit Score'),
                      ),
                    TextButton(
                      onPressed: _saving
                          ? null
                          : () => Navigator.pop(context, _anySaved),
                      child: const Text('Cancel'),
                    ),
                    FilledButton.icon(
                      onPressed: _loading || _error != null || _saving
                          ? null
                          : _saveCurrentAttempt,
                      style: CmTheme.scannerPrimaryButtonStyle(context)
                          .copyWith(
                            minimumSize: const WidgetStatePropertyAll(
                              Size(0, 44),
                            ),
                            padding: const WidgetStatePropertyAll(
                              EdgeInsets.symmetric(horizontal: 18),
                            ),
                          ),
                      icon: _saving
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: CmTheme.surfaceWhite,
                              ),
                            )
                          : const Icon(Icons.check_circle_outline, size: 18),
                      label: Text(
                        unresolved > 0
                            ? 'Record & Review Later'
                            : 'Confirm & Record Score',
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionCard(
    BuildContext context,
    List<_EditableAnswer> secAnswers,
  ) {
    final first = secAnswers.first;
    final isMc = first.sectionType == 'multiple_choice';
    final isTf = first.sectionType == 'true_false';
    final options = isMc
        ? const ['A', 'B', 'C', 'D']
        : (isTf ? const ['T', 'F'] : const <String>[]);

    final icon = isMc
        ? Icons.radio_button_checked
        : (isTf ? Icons.check_circle_outline : Icons.edit_note);
    final subtitle = isMc
        ? 'Multiple Choice • Bubbles A–D'
        : (isTf
              ? 'True or False • Bubbles T / F'
              : 'Identification • CAPITAL LETTERS');

    return _card(
      context,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _iconBox(context, icon),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      first.sectionName,
                      style: CmTheme.cardTitleStyle(context),
                    ),
                    Text(subtitle, style: CmTheme.partDetailStyle(context)),
                  ],
                ),
              ),
              _statusPill(context, text: '${secAnswers.length} items'),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Divider(height: 1, color: CmTheme.hairline(context)),
          ),
          for (final a in secAnswers)
            options.isEmpty
                ? _buildIdentificationRow(context, a)
                : _buildBubbleRow(context, a, options, isTf: isTf),
        ],
      ),
    );
  }

  Widget _buildBubbleRow(
    BuildContext context,
    _EditableAnswer a,
    List<String> options, {
    required bool isTf,
  }) {
    final keyNorm = _normalizeForCompare(a.correctAnswer, a.sectionType);
    final selNorm = _normalizeForCompare(a.value, a.sectionType);
    final keyDisplay = isTf
        ? (keyNorm == 'T'
              ? 'TRUE'
              : (keyNorm == 'F' ? 'FALSE' : a.correctAnswer))
        : a.correctAnswer.toUpperCase();

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: CmTheme.pageBackground(context),
        borderRadius: BorderRadius.circular(CmTheme.radiusTile),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 8,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 34,
                child: Text(
                  'Q${a.questionNumber}',
                  style: CmTheme.partTitleStyle(context),
                ),
              ),
              if (keyDisplay.isNotEmpty)
                Text(
                  'Answer Key: $keyDisplay',
                  style: CmTheme.bodyMutedStyle(context),
                ),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final opt in options)
                _bubbleButton(
                  context,
                  label: opt,
                  selected: !a.doubleShade && selNorm == opt,
                  isKey: keyNorm == opt,
                  hasKey: keyNorm.isNotEmpty,
                  onTap: () => setState(() {
                    if (!a.doubleShade && selNorm == opt) {
                      a.value = '';
                      a.doubleShade = false;
                      a.lightShade = false;
                      a.needsReview = false;
                      a.confirmedZero = false;
                      a.overridden = true;
                    } else {
                      a.value = opt;
                      a.doubleShade = false;
                      a.lightShade = false;
                      a.needsReview = false;
                      a.confirmedZero = false;
                      a.overridden = true;
                    }
                  }),
                ),
              // Plain red notice (NOT a button) shown ONLY on Double Shade or Light Shade items.
              if (a.doubleShade || a.lightShade)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.error_outline,
                      size: 15,
                      color: CmTheme.dangerColor(context),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      a.doubleShade ? 'Double Shade' : 'Light Shade',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: CmTheme.dangerColor(context),
                      ),
                    ),
                  ],
                ),
            ],
          ),
          _itemStatusBadge(context, a),
        ],
      ),
    );
  }

  Widget _buildIdentificationRow(BuildContext context, _EditableAnswer a) {
    final controller = _idControllers[a.questionId];
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: CmTheme.pageBackground(context),
        borderRadius: BorderRadius.circular(CmTheme.radiusTile),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Q${a.questionNumber}',
                style: CmTheme.partTitleStyle(context),
              ),
              if (a.cantRead) ...[
                const SizedBox(width: 10),
                Icon(
                  Icons.error_outline,
                  size: 15,
                  color: CmTheme.dangerColor(context),
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    "Can't Read Handwriting",
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: CmTheme.dangerColor(context),
                    ),
                  ),
                ),
              ],
              const Spacer(),
              _itemStatusBadge(context, a),
            ],
          ),
          const SizedBox(height: 8),
          TextFormField(
            controller: controller,
            inputFormatters: const [_UpperCaseFormatter()],
            style: CmTheme.verificationFieldStyle(context),
            decoration: InputDecoration(
              hintText: 'TYPE ANSWER IN CAPITAL LETTERS',
              hintStyle: CmTheme.bodyMutedStyle(context),
              isDense: true,
              filled: true,
              fillColor: CmTheme.cardSurface(context),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 12,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: CmTheme.hairline(context)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: CmTheme.hairline(context)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                  color: CmTheme.brandColor(context),
                  width: 1.5,
                ),
              ),
            ),
            onChanged: (v) => setState(() {
              a.value = v.trim().toUpperCase();
              a.cantRead = false;
              a.needsReview = false;
              a.confirmedZero = false;
              a.overridden = true;
            }),
          ),
          if (a.correctAnswer.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Answer Key: ${a.correctAnswer.toUpperCase()}',
              style: CmTheme.bodyMutedStyle(context),
            ),
          ],
        ],
      ),
    );
  }

  Widget _itemStatusBadge(BuildContext context, _EditableAnswer a) {
    if (a.needsReview) {
      return InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: () => setState(() {
          if (a.lightShade) {
            // Confirm the lightly-shaded bubble as the student's actual answer.
            a.lightShade = false;
            a.needsReview = false;
            a.confirmedZero = false;
            a.overridden = true;
          } else {
            // Confirm Double Shade or Can't Read Handwriting as 0 pts.
            a.needsReview = false;
            a.confirmedZero = true;
            a.overridden = true;
          }
        }),
        child: Tooltip(
          message: a.lightShade
              ? 'Click to confirm "${a.value}" (or tap the bubble to unmark)'
              : 'Click to confirm as 0 pts',
          child: _statusPill(
            context,
            text: 'Needs Review',
            icon: Icons.warning_amber_rounded,
            fill: CmTheme.verificationWarningFill(context),
            ink: CmTheme.verificationWarningInk(context),
            border: CmTheme.verificationWarningStroke(context),
          ),
        ),
      );
    }
    if (a.confirmedZero) {
      return _statusPill(
        context,
        text: 'Confirmed · 0 pts',
        icon: Icons.check_circle_outline,
      );
    }
    if (a.value.trim().isEmpty) {
      return _statusPill(context, text: 'Unanswered');
    }
    final pct = (a.confidence * 100).round().clamp(0, 99);
    return _statusPill(
      context,
      text: a.overridden ? 'Verified' : '$pct% Confident',
      icon: Icons.check_circle,
      fill: CmTheme.successSoftFill(context),
      ink: CmTheme.successPillInk(context),
    );
  }

  Widget _bubbleButton(
    BuildContext context, {
    required String label,
    required bool selected,
    required bool isKey,
    required bool hasKey,
    required VoidCallback onTap,
  }) {
    final surface = CmTheme.cardSurface(context);
    final neutral = CmTheme.primaryInk(context);
    final (fill, stroke, ink, weight) = switch ((selected, isKey, hasKey)) {
      (true, true, _) => (
        CmTheme.emeraldSuccess,
        CmTheme.emeraldSuccess,
        CmTheme.verificationCorrectFillInk,
        1.5,
      ),
      (true, false, true) => (
        CmTheme.redDanger,
        CmTheme.redDanger,
        CmTheme.verificationIncorrectFillInk,
        1.5,
      ),
      (false, true, _) => (
        surface,
        CmTheme.emeraldSuccess,
        CmTheme.verificationKeyInk(context),
        3.0,
      ),
      (true, false, false) => (
        CmTheme.fieldFill(context),
        neutral,
        neutral,
        2.5,
      ),
      _ => (surface, CmTheme.hairline(context), neutral, 1.2),
    };

    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        backgroundColor: fill,
        foregroundColor: ink,
        minimumSize: Size.zero,
        fixedSize: const Size.square(34),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
        shape: const CircleBorder(),
        side: BorderSide(color: stroke, width: weight),
      ),
      child: Text(
        label,
        style: CmTheme.verificationBubbleLetterStyle.copyWith(color: ink),
      ),
    );
  }

  Widget _card(BuildContext context, {required Widget child}) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: CmTheme.cardSurface(context),
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: CmTheme.hairline(context)),
    ),
    child: child,
  );

  Widget _iconBox(BuildContext context, IconData icon) => Container(
    width: 34,
    height: 34,
    decoration: BoxDecoration(
      color: CmTheme.fieldFill(context),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Icon(icon, size: 18, color: CmTheme.primaryInk(context)),
  );

  Widget _statusPill(
    BuildContext context, {
    required String text,
    IconData? icon,
    Color? fill,
    Color? ink,
    Color? border,
  }) {
    final fg = ink ?? CmTheme.mutedInk(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: fill ?? CmTheme.fieldFill(context),
        borderRadius: BorderRadius.circular(999),
        border: border == null ? null : Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: fg),
            const SizedBox(width: 4),
          ],
          Text(text, style: CmTheme.metaChipStyle(context).copyWith(color: fg)),
        ],
      ),
    );
  }
}

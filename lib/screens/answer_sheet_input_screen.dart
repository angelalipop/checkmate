import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:checkmate/theme/cm_theme.dart';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../services/answer_sheet_pdf_service.dart';
import '../services/api_service.dart';
import '../services/auth_storage.dart';
import 'answer_sheet_upload_screen.dart';
import 'teacher_dashboard.dart' show TeacherPage, TeacherShell;

typedef _JsonMap = Map<String, dynamic>;

// =============================================================
// CheckMate Brand Palette & Tokens (Scanner Entry)
// =============================================================

class AnswerSheetInputScreen extends StatefulWidget {
  const AnswerSheetInputScreen({super.key, this.initialExamId});

  final int? initialExamId;

  @override
  State<AnswerSheetInputScreen> createState() => _AnswerSheetInputScreenState();
}

class _AnswerSheetInputScreenState extends State<AnswerSheetInputScreen> {
  bool _isLoading = false;
  bool _isLoadingSections = false;
  bool _isDownloadingSheet = false;
  bool _scannerBusy = false;

  bool get _selectionLocked =>
      _isLoading || _isLoadingSections || _isDownloadingSheet || _scannerBusy;

  String? _setupError;
  List<_JsonMap> _assignedSections = [];
  _JsonMap? _selectedSubject;
  _JsonMap? _selectedSection;
  _JsonMap? _selectedExam;
  List<_JsonMap> _selectedExamSections = [];
  List<_JsonMap> _selectedExamStudents = [];

  @override
  void initState() {
    super.initState();
    _loadExams();
  }

  // =========================
  // LOAD SUBJECTS, SECTIONS & EXAMS
  // =========================

  Future<void> _loadExams() async {
    final examId = widget.initialExamId;
    if (examId == null || _isLoading) return;

    setState(() {
      _isLoading = true;
      _setupError = null;
    });

    try {
      final token = await AuthStorage.getToken();
      if (token == null || token.isEmpty) {
        throw Exception('Session expired. Please log in again.');
      }

      final exam = await ApiService.getExamById(token, examId);
      if (int.tryParse('${exam['id']}') != examId ||
          exam['status'] != 'published' ||
          exam['creation_mode'] == 'manual') {
        throw Exception('Select a published assessment with an answer sheet.');
      }

      final linkedClass = exam['class'];
      final primaryClassId = int.tryParse(
        '${exam['class_id'] ?? (linkedClass is Map ? linkedClass['id'] : '')}',
      );
      final rawClassIds = exam['class_ids'];
      final assignedClassIds = {
        ?primaryClassId,
        if (rawClassIds is List)
          ...rawClassIds.map((id) => int.tryParse('$id')).whereType<int>(),
      };
      final classes = await ApiService.getClasses(token);
      final sections = <_JsonMap>[
        for (final entry in classes)
          if (assignedClassIds.contains(int.tryParse('${entry['id']}')))
            {
              'class_id': int.parse('${entry['id']}'),
              'name': entry['section']?.toString().trim() ?? '',
              'class': entry,
            },
      ]..sort((a, b) => '${a['name']}'.compareTo('${b['name']}'));
      if (sections.isEmpty) {
        throw Exception(
          'No assigned sections are available for this assessment.',
        );
      }

      if (!mounted) return;
      setState(() {
        _assignedSections = sections;
        _selectedSubject = linkedClass is Map && linkedClass['subject'] is Map
            ? _JsonMap.from(linkedClass['subject'] as Map)
            : null;
        _selectedExam = exam;
        _selectedSection = sections.length == 1 ? sections.single : null;
        _isLoading = false;
      });
      if (_selectedSection != null) await _loadExamSections();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _setupError = error.toString().replaceFirst('Exception: ', '');
        _isLoading = false;
      });
    }
  }

  // =========================
  // LOAD SELECTED EXAM DATA (SECTIONS, QUESTIONS, ACCEPTABLE ANSWERS, STUDENTS)
  // =========================

  Future<void> _loadExamSections() async {
    final exam = _selectedExam;
    final section = _selectedSection;
    final examId = widget.initialExamId;
    final classId = section?['class_id'] as int?;
    if (exam == null ||
        examId == null ||
        classId == null ||
        _isLoadingSections) {
      return;
    }

    setState(() {
      _isLoadingSections = true;
      _selectedExamSections = [];
      _selectedExamStudents = [];
    });

    try {
      final token = await AuthStorage.getToken();
      if (token == null || token.isEmpty) {
        throw Exception('Session expired. Please log in again.');
      }

      final sectionName = section!['name'] as String;
      final fullExam = {
        ...exam,
        'class': section['class'],
        'class_id': classId,
        'class_ids': [classId],
        'selected_section': sectionName,
      };

      final sections = await ApiService.getExamSections(token, examId);
      sections.sort((a, b) {
        final oa = int.tryParse('${a['section_order'] ?? 0}') ?? 0;
        final ob = int.tryParse('${b['section_order'] ?? 0}') ?? 0;
        if (oa != ob) return oa.compareTo(ob);
        final ia = int.tryParse('${a['id'] ?? 0}') ?? 0;
        final ib = int.tryParse('${b['id'] ?? 0}') ?? 0;
        return ia.compareTo(ib);
      });

      final List<_JsonMap> preparedSections = [];

      for (final section in sections) {
        final int? sectionId = int.tryParse('${section['id']}');
        if (sectionId == null) continue;

        final questions = await ApiService.getQuestions(token, sectionId);
        questions.sort((a, b) {
          final qa = int.tryParse('${a['question_number'] ?? 0}') ?? 0;
          final qb = int.tryParse('${b['question_number'] ?? 0}') ?? 0;
          if (qa != qb) return qa.compareTo(qb);
          final ia = int.tryParse('${a['id'] ?? 0}') ?? 0;
          final ib = int.tryParse('${b['id'] ?? 0}') ?? 0;
          return ia.compareTo(ib);
        });

        final normalizedType = _normalizeQuestionType(
          section['question_type'] ?? section['type'],
        );

        // Fetch acceptable answers for identification questions so client-side
        // live scoring matches backend grading.
        final enrichedQuestions = <_JsonMap>[];
        for (final q in questions) {
          final copy = _JsonMap.from(q);
          if (normalizedType == 'identification') {
            final qId = int.tryParse('${q['id']}');
            if (qId != null && copy['acceptable_answers'] == null) {
              try {
                final alts = await ApiService.getAcceptableAnswers(token, qId);
                copy['acceptable_answers'] = alts;
              } catch (_) {
                copy['acceptable_answers'] = const <_JsonMap>[];
              }
            }
          }
          enrichedQuestions.add(copy);
        }

        final preparedSection = _JsonMap.from(section);
        preparedSection['questions'] = enrichedQuestions;
        preparedSection['question_count'] = enrichedQuestions.length;
        preparedSection['question_type'] = normalizedType;
        preparedSection['display_name'] = _getSectionName(section);

        preparedSections.add(preparedSection);
      }

      final students = await ApiService.getStudents(token, classId: classId);
      if (!mounted) return;

      setState(() {
        _selectedExam = {...fullExam, 'students': students};
        _selectedExamSections = preparedSections;
        _selectedExamStudents = students;
        _selectedSection = {...section, 'students': students.length};
        _isLoadingSections = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoadingSections = false;
        _selectedExamSections = [];
      });
      ScaffoldMessenger.of(context).showSnackBar(
        CmTheme.feedbackSnackBar(
          'Failed to load exam sections: $e',
          color: CmTheme.redDanger,
          duration: const Duration(seconds: 5),
        ),
      );
    }
  }

  String _normalizeQuestionType(dynamic value) {
    final type = value?.toString().trim().toLowerCase() ?? '';
    switch (type) {
      case 'multiple_choice':
      case 'multiple choice':
      case 'mc':
      case 'mcq':
        return 'multiple_choice';
      case 'true_false':
      case 'true or false':
      case 'true/false':
      case 'true_false_question':
      case 'tf':
        return 'true_false';
      case 'identification':
      case 'identify':
      case 'id':
        return 'identification';
      default:
        return type;
    }
  }

  String _getSectionName(_JsonMap section) {
    final name = section['name'] ?? section['title'] ?? section['section_name'];
    if (name != null && name.toString().trim().isNotEmpty) {
      return name.toString();
    }
    return 'Section';
  }

  String _subjectDisplayLabel(_JsonMap? subject, [_JsonMap? exam]) {
    final code =
        (subject?['code'] ??
                exam?['subject_code'] ??
                (exam?['class'] is Map &&
                        (exam!['class'] as Map)['subject'] is Map
                    ? ((exam['class'] as Map)['subject'] as Map)['code']
                    : null))
            ?.toString()
            .trim() ??
        '';
    final name =
        (subject?['name'] ??
                exam?['subject_name'] ??
                (exam?['class'] is Map &&
                        (exam!['class'] as Map)['subject'] is Map
                    ? ((exam['class'] as Map)['subject'] as Map)['name']
                    : null))
            ?.toString()
            .trim() ??
        '';
    final parts = [code, name].where((e) => e.isNotEmpty).toList();
    return parts.join(' - ');
  }

  String _selectedSectionLabel([_JsonMap? exam]) {
    final fromSelected = (_selectedSection?['name']?.toString() ?? '').trim();
    if (fromSelected.isNotEmpty) return fromSelected;

    final fromExamSelected = (exam?['selected_section']?.toString() ?? '')
        .trim();
    if (fromExamSelected.isNotEmpty) return fromExamSelected;

    final cls = exam?['class'];
    if (cls is Map) {
      final sec = (cls['section']?.toString() ?? '').trim();
      if (sec.isNotEmpty) return sec;
    }
    return '';
  }

  int _selectedSectionStudentCount() {
    if (_selectedExamStudents.isNotEmpty) {
      return _selectedExamStudents.length;
    }
    return int.tryParse('${_selectedSection?['students'] ?? 0}') ?? 0;
  }

  void _routeToMySubjects() {
    if (!mounted) return;
    final shell = context.findAncestorWidgetOfExactType<TeacherShell>();
    if (shell != null) {
      shell.onSelect(TeacherPage.subjects);
    }
  }

  // NEW — Consistent back navigation for pushed routes or TeacherShell embedding
  void _handleBack() {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
      return;
    }
    final shell = context.findAncestorWidgetOfExactType<TeacherShell>();
    if (shell != null) {
      shell.onSelect(TeacherPage.exams);
    }
  }

  // =========================
  // INLINE SCANNER
  // =========================

  Widget _buildScannerWorkflow({
    required bool canUseCamera,
    required bool useWideStatusLayout,
  }) {
    final exam = _selectedExam;
    final examId = widget.initialExamId;
    final hasSelection =
        examId != null && exam != null && _selectedSection != null;
    final canScan =
        hasSelection && !_isLoadingSections && _selectedExamSections.isNotEmpty;
    final retry = hasSelection && !_selectionLocked ? _loadExamSections : null;
    final List<_JsonMap> scannerSections = _selectedExamSections.map((section) {
      return {
        'id': section['id'],
        'name': _getSectionName(section),
        'section_name': _getSectionName(section),
        'display_name': _getSectionName(section),
        'default_points': section['default_points'],
        'question_type': _normalizeQuestionType(section['question_type']),
        'question_count': section['question_count'] ?? 0,
        'questions': section['questions'] ?? [],
      };
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (canScan)
          AnswerSheetUploadScreen.inline(
            key: ValueKey((_selectedSection?['class_id'], examId)),
            examId: examId,
            exam: exam,
            sections: scannerSections,
            students: _selectedExamStudents,
            cameraAvailable: canUseCamera,
            useWideStatusLayout: useWideStatusLayout,
            enabled: !_isDownloadingSheet,
            entryBuilder: (start, upload) => Padding(
              padding: const EdgeInsets.only(top: CmTheme.spaceLg),
              child: _buildScannerButtons(canUseCamera, start, upload),
            ),
            scannerCardBuilder: (status) =>
                _buildCaptureMethodCard(canUseCamera, status: status),
            onBusyChanged: (busy) => setState(() => _scannerBusy = busy),
            onViewInMySubjects: _routeToMySubjects,
          )
        else ...[
          _buildCaptureMethodCard(canUseCamera),
          const SizedBox(height: CmTheme.spaceLg),
          _buildScannerButtons(canUseCamera, retry, retry),
        ],
        const SizedBox(height: CmTheme.spaceMd),
        _buildDownloadButton(),
      ],
    );
  }

  // =========================
  // BUILD
  // =========================

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.sizeOf(context);
    final bool isMobileOrTablet = screenSize.width < 1024;
    final platform = defaultTargetPlatform;
    final bool canUseCamera =
        isMobileOrTablet &&
        (platform == TargetPlatform.android || platform == TargetPlatform.iOS);
    final bool showSetupCallout =
        widget.initialExamId == null || _isLoading || _setupError != null;
    final bool showLoadedStructure =
        !_isLoading &&
        !_isLoadingSections &&
        _selectedExam != null &&
        _selectedExamSections.isNotEmpty;

    return Scaffold(
      backgroundColor: CmTheme.pageBackground(context),
      appBar: AppBar(
        toolbarHeight: CmTheme.scannerAppBarHeight,
        automaticallyImplyLeading: false,
        backgroundColor: CmTheme.cardSurface(context),
        foregroundColor: CmTheme.primaryInk(context),
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: CmTheme.transparent,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          onPressed: _handleBack,
        ),
        titleSpacing: CmTheme.spaceXs,
        title: Text(
          'Answer Sheet Scanner',
          style: CmTheme.appBarTitleStyle(context),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: CmTheme.hairline(context)),
        ),
      ),
      body: RefreshIndicator(
        color: CmTheme.brandColor(context),
        onRefresh: () async {
          if (widget.initialExamId != null &&
              !_selectionLocked &&
              _selectedExam == null) {
            await _loadExams();
          }
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(
            horizontal: CmTheme.spaceLg,
            vertical: CmTheme.spaceXl,
          ),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: CmTheme.scannerPageMaxWidth,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Card 1 — Scan & Score setup (hero card)
                    _buildHeroSetupCard(
                      canUseCamera: canUseCamera,
                      showSetupCallout: showSetupCallout,
                    ),

                    const SizedBox(height: CmTheme.spaceLg),

                    // Loading state while fetching exam structure & roster
                    if (_isLoadingSections) ...[
                      _buildLoadingStructureCard(),
                      const SizedBox(height: CmTheme.spaceLg),
                    ],

                    // Card 2 — Assessment Structure & Roster (only when loaded)
                    if (showLoadedStructure) ...[
                      _buildExamStructureCard(),
                      const SizedBox(height: CmTheme.spaceLg),
                    ],

                    // Card 3 — Feature info + Bottom Actions
                    _buildScannerWorkflow(
                      canUseCamera: canUseCamera,
                      useWideStatusLayout: !isMobileOrTablet,
                    ),

                    const SizedBox(height: CmTheme.spaceLg),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // NEW — Card 1: Hero card with gradient band, locked fields, and dashed callout
  Widget _buildHeroSetupCard({
    required bool canUseCamera,
    required bool showSetupCallout,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: CmTheme.cardSurface(context),
        borderRadius: BorderRadius.circular(CmTheme.radiusCard),
        border: Border.all(color: CmTheme.hairline(context)),
        boxShadow: CmTheme.cardShadowFor(context),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Gradient header band
          Container(
            padding: const EdgeInsets.all(CmTheme.spaceXl),
            decoration: BoxDecoration(
              gradient: CmTheme.headerGradientFor(context),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: CmTheme.heroBadgeFill,
                    borderRadius: BorderRadius.circular(CmTheme.radiusTile),
                    border: Border.all(color: CmTheme.heroBadgeBorder),
                  ),
                  child: const Icon(
                    Icons.document_scanner_outlined,
                    size: 22,
                    color: CmTheme.surfaceWhite,
                  ),
                ),
                const SizedBox(height: CmTheme.spaceMd),
                Text(
                  'Scan & Score Answer Sheets',
                  style: CmTheme.heroHeadingStyle(context),
                ),
                const SizedBox(height: CmTheme.spaceXs),
                Text(
                  canUseCamera
                      ? 'Align the answer sheet corners in your camera frame, verify answers, and record scores directly to My Subjects.'
                      : 'Upload a JPG or PNG answer sheet scan, verify detected answers, and record scores directly to My Subjects.',
                  style: CmTheme.heroSubtitleStyle(context),
                ),
              ],
            ),
          ),

          // Setup fields & optional empty/loading/error callout
          Padding(
            padding: const EdgeInsets.all(CmTheme.spaceXl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildExamSelector(),
                if (showSetupCallout) ...[
                  const SizedBox(height: CmTheme.spaceLg),
                  _buildScanAccessMessage(),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  // NEW — Dashed callout for Empty, Loading (initial exam), and Error states
  Widget _buildScanAccessMessage() {
    final shell = context.findAncestorWidgetOfExactType<TeacherShell>();
    final bool isError = _setupError != null && !_isLoading;
    final bool isInitialLoading = _isLoading;

    final Color fillColor = isError
        ? CmTheme.dangerSoftFill(context)
        : CmTheme.brandSoftFill(context);
    final Color strokeColor = isError
        ? CmTheme.dangerStroke(context)
        : CmTheme.brandStroke(context);

    final VoidCallback? buttonAction = isInitialLoading
        ? null
        : isError
        ? _loadExams
        : (shell == null ? null : () => shell.onSelect(TeacherPage.exams));

    return CustomPaint(
      painter: _DashedRoundedBorderPainter(
        color: strokeColor,
        radius: CmTheme.radiusField,
      ),
      child: Container(
        padding: const EdgeInsets.all(CmTheme.spaceLg),
        decoration: BoxDecoration(
          color: fillColor,
          borderRadius: BorderRadius.circular(CmTheme.radiusField),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (isError) ...[
              Icon(
                Icons.error_outline,
                size: 20,
                color: CmTheme.dangerColor(context),
              ),
              const SizedBox(height: CmTheme.spaceSm),
            ],
            Text(
              isError
                  ? _setupError!
                  : 'Open a published assessment in Exams and tap Scan Now.',
              textAlign: TextAlign.center,
              style: CmTheme.calloutTextStyle(context, isError: isError),
            ),
            const SizedBox(height: CmTheme.spaceMd),
            OutlinedButton.icon(
              onPressed: buttonAction,
              style: CmTheme.scannerCalloutButtonStyle(
                context,
                isError: isError,
              ),
              icon: isInitialLoading
                  ? SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: CmTheme.brandColor(context),
                      ),
                    )
                  : Icon(
                      isError ? Icons.refresh : Icons.assignment_outlined,
                      size: 18,
                    ),
              label: Text(
                isInitialLoading
                    ? 'Loading exam structure…'
                    : isError
                    ? 'Retry'
                    : 'Go to Exams',
              ),
            ),
          ],
        ),
      ),
    );
  }

  // NEW — Brief loading card while sections, answer keys & roster are fetched
  Widget _buildLoadingStructureCard() {
    return Container(
      padding: const EdgeInsets.all(CmTheme.spaceXl),
      decoration: BoxDecoration(
        color: CmTheme.cardSurface(context),
        borderRadius: BorderRadius.circular(CmTheme.radiusCard),
        border: Border.all(color: CmTheme.hairline(context)),
        boxShadow: CmTheme.cardShadowFor(context),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2.2,
              color: CmTheme.brandColor(context),
            ),
          ),
          const SizedBox(width: CmTheme.spaceMd),
          Expanded(
            child: Text(
              'Loading exam structure…',
              style: CmTheme.statusLoadingStyle(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildExamSelector() {
    final subject = _subjectDisplayLabel(_selectedSubject, _selectedExam);
    final examTitle = _selectedExam?['title']?.toString() ?? '';
    final sectionLabel = _selectedSectionLabel(_selectedExam);
    final bool canPickSection =
        !_selectionLocked &&
        _selectedSection == null &&
        _assignedSections.length >= 2;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildLockedField(
          label: 'Subject',
          value: subject,
          icon: Icons.menu_book_outlined,
        ),
        const SizedBox(height: CmTheme.spaceMd),
        if (canPickSection)
          _buildSelectableSectionField()
        else
          _buildLockedField(
            label: 'Section',
            value: sectionLabel,
            icon: Icons.groups_outlined,
          ),
        const SizedBox(height: CmTheme.spaceMd),
        _buildLockedField(
          label: 'Assessment',
          value: examTitle,
          icon: Icons.assignment_outlined,
        ),
      ],
    );
  }

  // NEW — Read-only locked setup field with icon tile, uppercase label, ellipsis value, padlock
  Widget _buildLockedField({
    required String label,
    required String value,
    required IconData icon,
  }) {
    final bool isEmpty = value.trim().isEmpty;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: CmTheme.spaceMd,
        vertical: CmTheme.spaceMd,
      ),
      decoration: BoxDecoration(
        color: CmTheme.fieldFill(context),
        borderRadius: BorderRadius.circular(CmTheme.radiusField),
        border: Border.all(color: CmTheme.hairline(context)),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: isEmpty
                  ? CmTheme.cardSurface(context)
                  : CmTheme.brandSoftFill(context),
              borderRadius: BorderRadius.circular(CmTheme.radiusTile),
              border: Border.all(
                color: isEmpty
                    ? CmTheme.hairline(context)
                    : CmTheme.brandStroke(context),
              ),
            ),
            child: Icon(
              icon,
              size: 18,
              color: isEmpty
                  ? CmTheme.mutedInk(context)
                  : CmTheme.brandColor(context),
            ),
          ),
          const SizedBox(width: CmTheme.spaceMd),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label.toUpperCase(),
                  style: CmTheme.fieldLabelStyle(context),
                ),
                const SizedBox(height: CmTheme.spaceXxs),
                Text(
                  isEmpty ? '—' : value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: CmTheme.fieldValueStyle(context, isEmpty: isEmpty),
                ),
              ],
            ),
          ),
          const SizedBox(width: CmTheme.spaceSm),
          Icon(Icons.lock_outline, size: 18, color: CmTheme.mutedInk(context)),
        ],
      ),
    );
  }

  // NEW — Preserves multi-section selection logic when an exam has >= 2 assigned sections
  Widget _buildSelectableSectionField() {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: CmTheme.spaceMd,
        vertical: CmTheme.spaceSm,
      ),
      decoration: BoxDecoration(
        color: CmTheme.fieldFill(context),
        borderRadius: BorderRadius.circular(CmTheme.radiusField),
        border: Border.all(color: CmTheme.brandStroke(context)),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: CmTheme.brandSoftFill(context),
              borderRadius: BorderRadius.circular(CmTheme.radiusTile),
              border: Border.all(color: CmTheme.brandStroke(context)),
            ),
            child: Icon(
              Icons.groups_outlined,
              size: 18,
              color: CmTheme.brandColor(context),
            ),
          ),
          const SizedBox(width: CmTheme.spaceMd),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('SECTION', style: CmTheme.fieldLabelStyle(context)),
                DropdownButtonHideUnderline(
                  child: DropdownButton<int>(
                    value: _selectedSection?['class_id'] as int?,
                    isExpanded: true,
                    isDense: true,
                    dropdownColor: CmTheme.cardSurface(context),
                    icon: Icon(
                      Icons.arrow_drop_down,
                      color: CmTheme.brandColor(context),
                    ),
                    hint: Text(
                      'Select an assigned section',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: CmTheme.fieldValueStyle(context, isEmpty: true),
                    ),
                    items: [
                      for (final section in _assignedSections)
                        DropdownMenuItem<int>(
                          value: section['class_id'] as int,
                          child: Text(
                            section['name'] as String,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: CmTheme.fieldValueStyle(context),
                          ),
                        ),
                    ],
                    onChanged: (classId) async {
                      if (classId == null) return;
                      final section = _assignedSections.firstWhere(
                        (section) => section['class_id'] == classId,
                      );
                      setState(() => _selectedSection = section);
                      await _loadExamSections();
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Card 2 — Assessment Structure & Roster (only when loaded)
  Widget _buildExamStructureCard() {
    final exam = _selectedExam!;
    final subjectLabel = _subjectDisplayLabel(_selectedSubject, exam);
    final selectedSectionName = _selectedSectionLabel(exam);
    final studentCount = _selectedSectionStudentCount();
    final totalItems = _selectedExamSections.fold<int>(
      0,
      (sum, s) => sum + (int.tryParse('${s['question_count'] ?? 0}') ?? 0),
    );

    return Container(
      padding: const EdgeInsets.all(CmTheme.spaceXl),
      decoration: BoxDecoration(
        color: CmTheme.cardSurface(context),
        borderRadius: BorderRadius.circular(CmTheme.radiusCard),
        border: Border.all(color: CmTheme.hairline(context)),
        boxShadow: CmTheme.cardShadowFor(context),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Assessment Structure & Roster',
                  style: CmTheme.cardTitleStyle(context),
                ),
              ),
              const SizedBox(width: CmTheme.spaceSm),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: CmTheme.spaceMd,
                  vertical: CmTheme.spaceXs,
                ),
                decoration: BoxDecoration(
                  color: CmTheme.successSoftFill(context),
                  borderRadius: BorderRadius.circular(CmTheme.radiusPill),
                  border: Border.all(color: CmTheme.successStroke(context)),
                ),
                child: Text(
                  '$totalItems ${totalItems == 1 ? 'item' : 'items'}',
                  style: CmTheme.itemsPillStyle(context),
                ),
              ),
            ],
          ),
          const SizedBox(height: CmTheme.spaceMd),
          Wrap(
            spacing: CmTheme.spaceSm,
            runSpacing: CmTheme.spaceSm,
            children: [
              if (subjectLabel.isNotEmpty)
                _metaChip(Icons.menu_book_outlined, 'Subject: $subjectLabel'),
              if (selectedSectionName.isNotEmpty)
                _metaChip(
                  Icons.groups_outlined,
                  'Section: $selectedSectionName',
                ),
              _metaChip(
                Icons.groups_outlined,
                'No. of Students: $studentCount',
              ),
            ],
          ),
          const SizedBox(height: CmTheme.spaceLg),
          Divider(height: 1, thickness: 1, color: CmTheme.hairline(context)),
          for (int i = 0; i < _selectedExamSections.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                thickness: 1,
                color: CmTheme.hairline(context),
              ),
            _buildExamPartRow(_selectedExamSections[i]),
          ],
        ],
      ),
    );
  }

  Widget _buildExamPartRow(_JsonMap section) {
    final type = _normalizeQuestionType(section['question_type']);
    final count = section['question_count']?.toString() ?? '0';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: CmTheme.spaceMd),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: CmTheme.brandSoftFill(context),
              borderRadius: BorderRadius.circular(CmTheme.radiusTile),
            ),
            child: Icon(
              _sectionIcon(type),
              size: 18,
              color: CmTheme.brandColor(context),
            ),
          ),
          const SizedBox(width: CmTheme.spaceMd),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _getSectionName(section),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: CmTheme.partTitleStyle(context),
                ),
                const SizedBox(height: CmTheme.spaceXxs),
                Text(
                  _typeDescription(type),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: CmTheme.partDetailStyle(context),
                ),
              ],
            ),
          ),
          const SizedBox(width: CmTheme.spaceSm),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: CmTheme.spaceMd,
              vertical: CmTheme.spaceXs,
            ),
            decoration: BoxDecoration(
              color: CmTheme.cardSurface(context),
              borderRadius: BorderRadius.circular(CmTheme.radiusPill),
              border: Border.all(color: CmTheme.hairline(context)),
            ),
            child: Text('$count Qs', style: CmTheme.partBadgeStyle(context)),
          ),
        ],
      ),
    );
  }

  Widget _metaChip(IconData icon, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: CmTheme.spaceMd,
        vertical: 6,
      ),
      decoration: BoxDecoration(
        color: CmTheme.fieldFill(context),
        borderRadius: BorderRadius.circular(CmTheme.radiusPill),
        border: Border.all(color: CmTheme.hairline(context)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: CmTheme.mutedInk(context)),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: CmTheme.metaChipStyle(context),
            ),
          ),
        ],
      ),
    );
  }

  // Card 3 — Feature info
  Widget _buildCaptureMethodCard(bool canUseCamera, {Widget? status}) {
    final hasStatus = status != null;
    final heading = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: hasStatus ? 36 : 42,
          height: hasStatus ? 36 : 42,
          decoration: BoxDecoration(
            color: CmTheme.brandSoftFill(context),
            borderRadius: BorderRadius.circular(CmTheme.radiusTile),
          ),
          child: Icon(
            canUseCamera
                ? Icons.photo_camera_outlined
                : Icons.upload_file_outlined,
            size: hasStatus ? 18 : 21,
            color: CmTheme.brandColor(context),
          ),
        ),
        const SizedBox(width: CmTheme.spaceMd),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                canUseCamera
                    ? 'Mobile & Tablet Camera Capture (< 1024px)'
                    : 'Answer Sheet Image Upload & OMR Scanner',
                style: CmTheme.cardTitleStyle(context),
              ),
              if (!hasStatus) ...[
                const SizedBox(height: CmTheme.spaceXs),
                Text(
                  canUseCamera
                      ? 'Opens the full-screen viewfinder with corner alignment guides, 1x/2x zoom review, and gallery picker fallback.'
                      : 'Supports JPG and PNG answer sheet scans with automatic 4-corner marker registration and bubble detection.',
                  style: CmTheme.bodyMutedStyle(context),
                ),
                const SizedBox(height: CmTheme.spaceMd),
                Wrap(
                  spacing: CmTheme.spaceLg,
                  runSpacing: CmTheme.spaceSm,
                  children: [
                    _trustItem('Corner registration'),
                    _trustItem('Auto bubble detection'),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );

    return Container(
      padding: const EdgeInsets.all(CmTheme.spaceXl),
      decoration: BoxDecoration(
        color: CmTheme.cardSurface(context),
        borderRadius: BorderRadius.circular(CmTheme.radiusCard),
        border: Border.all(color: CmTheme.hairline(context)),
        boxShadow: CmTheme.cardShadowFor(context),
      ),
      child: status == null
          ? heading
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                heading,
                const SizedBox(height: CmTheme.spaceMd),
                Divider(
                  height: 1,
                  thickness: 1,
                  color: CmTheme.hairline(context),
                ),
                const SizedBox(height: CmTheme.spaceMd),
                status,
              ],
            ),
    );
  }

  Widget _trustItem(String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.check_circle_outline,
          size: 15,
          color: CmTheme.successColor(context),
        ),
        const SizedBox(width: 6),
        Text(label, style: CmTheme.trustLabelStyle(context)),
      ],
    );
  }

  Widget _buildScannerButtons(
    bool canUseCamera,
    VoidCallback? onStart,
    VoidCallback? onUpload,
  ) {
    final VoidCallback? effectiveStart = _selectionLocked ? null : onStart;
    final VoidCallback? effectiveUpload = _selectionLocked ? null : onUpload;
    final bool showPrimarySpinner = _isLoadingSections || _scannerBusy;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton.icon(
          onPressed: effectiveStart,
          style: CmTheme.scannerPrimaryButtonStyle(context),
          icon: showPrimarySpinner
              ? SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: effectiveStart == null
                        ? CmTheme.disabledForeground(context)
                        : CmTheme.surfaceWhite,
                  ),
                )
              : Icon(
                  canUseCamera
                      ? Icons.camera_alt_outlined
                      : Icons.document_scanner_outlined,
                  size: 20,
                ),
          label: Text(
            _isLoadingSections
                ? 'Loading exam structure…'
                : canUseCamera
                ? 'Open Camera Scanner'
                : 'Continue to Answer Sheet Scanner',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (canUseCamera) ...[
          const SizedBox(height: CmTheme.spaceMd),
          OutlinedButton.icon(
            onPressed: effectiveUpload,
            style: CmTheme.scannerSecondaryButtonStyle(context),
            icon: const Icon(Icons.upload_file_outlined, size: 20),
            label: const Text(
              'Upload Answer Sheet Image Instead',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildDownloadButton() {
    final bool canDownload =
        !_selectionLocked &&
        _selectedSection != null &&
        _selectedExamSections.isNotEmpty;

    return OutlinedButton.icon(
      onPressed: canDownload ? _downloadAnswerSheet : null,
      style: CmTheme.scannerSecondaryButtonStyle(context),
      icon: _isDownloadingSheet
          ? SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: CmTheme.disabledForeground(context),
              ),
            )
          : const Icon(Icons.download_outlined, size: 20),
      label: Text(
        _isDownloadingSheet
            ? 'Preparing 2xA5 Answer Sheets PDF...'
            : 'Download Answer Sheet PDF',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  String _typeDescription(String type) {
    switch (type) {
      case 'multiple_choice':
        return 'Multiple Choice | Bubbles A-D';
      case 'true_false':
        return 'True or False | Bubbles T / F';
      case 'identification':
        return 'Identification | CAPITAL LETTERS OCR / Manual';
      default:
        return type;
    }
  }

  // =========================
  // DOWNLOAD ANSWER SHEET
  // =========================

  Future<void> _downloadAnswerSheet() async {
    if (_selectionLocked ||
        _selectedSection == null ||
        _selectedExamSections.isEmpty) {
      return;
    }

    final examId = int.tryParse(_selectedExam!['id'].toString());
    if (examId == null) return;

    setState(() => _isDownloadingSheet = true);

    try {
      final token = await AuthStorage.getToken();

      if (token == null || token.isEmpty) {
        throw Exception('Your session has expired. Please log in again.');
      }

      final exam = _JsonMap.from(_selectedExam!);
      final sections = await ApiService.getExamSections(token, examId);

      final questions = <int, List<_JsonMap>>{};
      for (final section in sections) {
        final sectionId = int.tryParse(section['id']?.toString() ?? '');
        if (sectionId == null) continue;
        questions[sectionId] = await ApiService.getQuestions(token, sectionId);
      }

      final int? selectedClassId = int.tryParse(
        '${_selectedSection?['class_id'] ?? ''}',
      );
      final students = _selectedExamStudents.isNotEmpty
          ? _selectedExamStudents
          : (selectedClassId != null
                ? await ApiService.getStudents(token, classId: selectedClassId)
                : await ApiService.getExamStudents(token, exam));

      final pdfBytes = await AnswerSheetPdfService.generate(
        exam: exam,
        sections: sections,
        questions: questions,
        students: students,
      );

      final title = (exam['title']?.toString() ?? 'exam')
          .trim()
          .replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')
          .replaceAll(RegExp(r'^_+|_+$'), '');

      await Printing.sharePdf(
        bytes: pdfBytes,
        filename: 'answer_sheet_${title.isEmpty ? 'exam' : title}.pdf',
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        CmTheme.feedbackSnackBar(
          e.toString().replaceFirst('Exception: ', ''),
          color: CmTheme.redDanger,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isDownloadingSheet = false);
      }
    }
  }

  IconData _sectionIcon(String type) {
    switch (type) {
      case 'multiple_choice':
        return Icons.radio_button_checked;
      case 'true_false':
        return Icons.check_circle_outline;
      case 'identification':
        return Icons.edit_outlined;
      default:
        return Icons.help_outline;
    }
  }
}

// NEW — Dashed rounded-rectangle border painter for the setup/error callout box
class _DashedRoundedBorderPainter extends CustomPainter {
  const _DashedRoundedBorderPainter({
    required this.color,
    required this.radius,
    this.strokeWidth = 1.25,
    this.dashLength = 6,
    this.gapLength = 4,
  });

  final Color color;
  final double radius;
  final double strokeWidth;
  final double dashLength;
  final double gapLength;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke;

    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        strokeWidth / 2,
        strokeWidth / 2,
        size.width - strokeWidth,
        size.height - strokeWidth,
      ),
      Radius.circular(radius),
    );

    final path = Path()..addRRect(rrect);
    final dashedPath = Path();

    for (final metric in path.computeMetrics()) {
      double distance = 0;
      while (distance < metric.length) {
        final double next = (distance + dashLength).clamp(0, metric.length);
        dashedPath.addPath(metric.extractPath(distance, next), Offset.zero);
        distance += dashLength + gapLength;
      }
    }

    canvas.drawPath(dashedPath, paint);
  }

  @override
  bool shouldRepaint(covariant _DashedRoundedBorderPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.radius != radius ||
        oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.dashLength != dashLength ||
        oldDelegate.gapLength != gapLength;
  }
}

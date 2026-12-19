import 'dart:math' as math;

import 'package:file_selector/file_selector.dart';
import 'package:image_picker/image_picker.dart' as image_picker;
import 'package:checkmate/theme/cm_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:zxing2/qrcode.dart';
import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform, visibleForTesting;

import 'package:checkmate/services/answer_sheet_processor.dart';

import '../services/answer_sheet_layout.dart';
import '../services/api_service.dart';
import '../services/auth_storage.dart';
import '../services/my_subjects_api_service.dart';
import '../services/omr_processor.dart';
import '../services/opencv_omr_service.dart';
import '../services/scoring_service.dart';
import 'answer_sheet_camera_screen.dart';
import 'teacher_dashboard.dart' show TeacherPage, TeacherShell;

typedef JsonMap = Map<String, dynamic>;

// =============================================================
// Brand Palette & Visual Tokens
// =============================================================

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

typedef AnswerSheetScannerEntryBuilder = Widget Function(
  VoidCallback? start,
  VoidCallback? upload,
);

typedef AnswerSheetScannerCardBuilder = Widget Function(Widget? status);

enum _ScanPhase {
  ready,
  uploadReady,
  preparing,
  aligning,
  detecting,
  verifying,
  verificationCancelled,
  saving,
  recorded,
  processingFailed,
  recordingFailed,
}

class _VerificationDraft {
  const _VerificationDraft({
    required this.edits,
    required this.overriddenKeys,
    required this.confirmedZeroKeys,
    required this.selectedStudentId,
    required this.studentName,
    required this.studentNumber,
    required this.section,
  });

  final Map<String, String> edits;
  final Set<String> overriddenKeys;
  final Set<String> confirmedZeroKeys;
  final int? selectedStudentId;
  final String studentName;
  final String studentNumber;
  final String section;
}

class AnswerSheetUploadScreen extends StatefulWidget {
  final dynamic examId;
  final JsonMap? exam;
  final Uint8List? initialImageBytes;
  final String? initialFileName;
  final bool autoProcessOnStart;
  final List<JsonMap> sections;
  final List<JsonMap> students;
  final VoidCallback? onViewInMySubjects;
  final AnswerSheetScannerEntryBuilder? entryBuilder;
  final AnswerSheetScannerCardBuilder? scannerCardBuilder;
  final ValueChanged<bool>? onBusyChanged;
  final bool cameraAvailable;
  final bool useWideStatusLayout;
  final bool enabled;

  const AnswerSheetUploadScreen({
    super.key,
    this.examId,
    this.exam,
    this.initialImageBytes,
    this.initialFileName,
    this.autoProcessOnStart = false,
    this.sections = const [],
    this.students = const [],
    this.onViewInMySubjects,
  }) : entryBuilder = null,
       scannerCardBuilder = null,
       onBusyChanged = null,
       cameraAvailable = false,
       useWideStatusLayout = false,
       enabled = true;

  const AnswerSheetUploadScreen.inline({
    super.key,
    required this.examId,
    required this.exam,
    required this.sections,
    required this.students,
    required AnswerSheetScannerEntryBuilder this.entryBuilder,
    required AnswerSheetScannerCardBuilder this.scannerCardBuilder,
    required this.onBusyChanged,
    required this.cameraAvailable,
    required this.useWideStatusLayout,
    required this.enabled,
    required this.onViewInMySubjects,
  }) : initialImageBytes = null,
       initialFileName = null,
       autoProcessOnStart = true;

  bool get isInline => entryBuilder != null;

  @visibleForTesting
  static Future<void> openVerificationForTesting(
    State<AnswerSheetUploadScreen> state,
    OMRProcessingResult result,
  ) => (state as _AnswerSheetUploadScreenState)._verifyDetectedAnswers(result);

  @override
  State<AnswerSheetUploadScreen> createState() =>
      _AnswerSheetUploadScreenState();
}

class _AnswerSheetUploadScreenState extends State<AnswerSheetUploadScreen> {
  Uint8List? _imageBytes;
  Uint8List? _processedImageBytes;
  String? _fileName;

  int? _sourceImageWidth;
  int? _sourceImageHeight;

  _ScanPhase _phase = _ScanPhase.ready;
  bool _isRunningAction = false;
  Future<void> Function()? _nextScanAction;
  bool _cameFromCamera = false;
  String? _scanError;
  bool _isErrorDialogShowing = false;
  _VerificationDraft? _verificationDraft;

  bool get _isProcessing => switch (_phase) {
    _ScanPhase.preparing || _ScanPhase.aligning || _ScanPhase.detecting => true,
    _ => false,
  };
  bool get _isSavingScore => _phase == _ScanPhase.saving;
  bool get _canStartAction => !_isRunningAction && widget.enabled;

  List<RegistrationPoint>? _detectedMarkers;

  OMRProcessingResult? _omrResult;
  String? _identificationOcrNotice;
  ScoringResult? _scoringResult;
  bool _answersVerified = false;

  JsonMap? _exam;
  List<JsonMap> _allExams = [];
  List<JsonMap> _students = [];
  JsonMap? _qrMatchedStudent;
  JsonMap? _lastRecordedStudent;
  bool _lastUpdatedExisting = false;
  bool _lastNeedsReview = false;

  @override
  void initState() {
    super.initState();
    _exam = widget.exam != null ? JsonMap.from(widget.exam!) : null;
    _students = widget.students.map((s) => JsonMap.from(s)).toList();
    _imageBytes = widget.initialImageBytes;
    _fileName =
        widget.initialFileName ??
        (widget.initialImageBytes != null ? 'Camera capture.jpg' : null);
    _cameFromCamera = widget.autoProcessOnStart && _imageBytes != null;
    if (_imageBytes != null) {
      _decodeSourceDimensions(_imageBytes!);
    }

    if (!widget.isInline) {
      if (_cameFromCamera) {
        _runScannerAction(_processImage);
      } else {
        _ensureExamAndStudentsLoaded();
      }
    }
  }

  Future<void> _runScannerAction(Future<void> Function() action) async {
    if (!_canStartAction) return;

    setState(() => _isRunningAction = true);
    widget.onBusyChanged?.call(true);

    try {
      Future<void> Function()? currentAction = action;
      while (mounted && currentAction != null) {
        await currentAction();
        currentAction = _nextScanAction;
        _nextScanAction = null;
      }
    } finally {
      _nextScanAction = null;
      if (mounted) {
        setState(() => _isRunningAction = false);
        widget.onBusyChanged?.call(false);
      }
    }
  }

  void _showInlineCard() {
    if (!widget.isInline) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Scrollable.ensureVisible(
          context,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
      }
    });
  }

  void _closeDialog<T>(BuildContext dialogContext, T result) {
    if (ModalRoute.of(dialogContext)?.isCurrent == true) {
      Navigator.of(dialogContext).pop(result);
    }
  }

  void _decodeSourceDimensions(Uint8List bytes) {
    try {
      final decoded = img.decodeImage(bytes);
      if (decoded != null) {
        _sourceImageWidth = decoded.width;
        _sourceImageHeight = decoded.height;
      }
    } catch (_) {
      _sourceImageWidth = null;
      _sourceImageHeight = null;
    }
  }

  Future<void> _ensureExamAndStudentsLoaded() async {
    final int? eid = int.tryParse('${widget.examId ?? _exam?['id'] ?? ''}');
    if (eid == null) return;

    try {
      final token = await AuthStorage.getToken();
      if (token == null || token.isEmpty) return;

      List<JsonMap> allExams = _allExams;
      if (allExams.isEmpty) {
        try {
          allExams = await ApiService.getExams(token);
        } catch (_) {
          allExams = [];
        }
      }

      JsonMap? loadedExam = _exam;
      if (loadedExam == null || loadedExam['title'] == null) {
        try {
          loadedExam = await ApiService.getExamById(token, eid);
        } catch (_) {
          for (final item in allExams) {
            if (int.tryParse('${item['id']}') == eid) {
              loadedExam = item;
              break;
            }
          }
        }
      }

      List<JsonMap> loadedStudents = _students;
      if (loadedStudents.isEmpty && loadedExam != null) {
        loadedStudents = await ApiService.getExamStudents(token, loadedExam);
      }

      if (!mounted) return;
      setState(() {
        if (allExams.isNotEmpty) _allExams = allExams;
        if (loadedExam != null) _exam = loadedExam;
        if (loadedStudents.isNotEmpty) _students = loadedStudents;
      });
    } catch (_) {
      // Non-fatal: manual student fields remain available.
    }
  }

  // ------------------------------------------------------------
  // PICK IMAGE
  // ------------------------------------------------------------

  Future<void> _pickImage() async {
    try {
      final Uint8List bytes;
      final String pickedFileName;

      final bool isMobile =
          !kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS);

      if (isMobile) {
        // Ask for confirmation before opening the photo picker.
        final bool? confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Choose an Answer Sheet'),
            content: const Text(
              'CheckMate will open your photo gallery. '
              'Only the image you select will be accessed.',
            ),
            actions: [
              TextButton(
                onPressed: () => _closeDialog(dialogContext, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => _closeDialog(dialogContext, true),
                child: const Text('Continue'),
              ),
            ],
          ),
        );

        if (confirmed != true || !mounted) return;

        final picker = image_picker.ImagePicker();

        final selectedImage = await picker.pickImage(
          source: image_picker.ImageSource.gallery,
        );

        if (selectedImage == null) return;

        bytes = await selectedImage.readAsBytes();
        pickedFileName = selectedImage.name;
      } else {
        // Web and desktop fallback.
        const XTypeGroup imageTypeGroup = XTypeGroup(
          label: 'Images',
          extensions: ['jpg', 'jpeg', 'png'],
          uniformTypeIdentifiers: ['public.jpeg', 'public.png'],
        );

        final XFile? file = await openFile(
          acceptedTypeGroups: [imageTypeGroup],
        );

        if (file == null) return;

        bytes = await file.readAsBytes();
        pickedFileName = file.name;
      }

      if (!mounted) return;

      await _processSelectedImage(bytes, pickedFileName);
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        CmTheme.feedbackSnackBar(
          'Unable to select image: $e',
          color: CmTheme.redDanger,
        ),
      );
    }
  }

  Future<void> _processSelectedImage(
    Uint8List bytes,
    String? fileName, {
    bool cameFromCamera = false,
  }) async {
    _imageBytes = bytes;
    _fileName = fileName;
    _cameFromCamera = cameFromCamera;
    _decodeSourceDimensions(bytes);
    await _processImage();
  }

  Future<void> _openCameraCapture() async {
    final int? eid = int.tryParse('${widget.examId ?? _exam?['id'] ?? ''}');
    if (eid == null) return;

    Widget camera() => AnswerSheetCameraScreen(
      examId: eid,
      exam: _exam,
      sections: widget.sections,
      students: _students,
      onViewInMySubjects: widget.onViewInMySubjects,
      returnCapture: widget.isInline,
    );

    final navigator = Navigator.of(context);
    if (!widget.isInline) {
      await navigator.push(MaterialPageRoute<void>(builder: (_) => camera()));
      return;
    }

    final capture = await navigator.push<AnswerSheetCameraCapture>(
      MaterialPageRoute(builder: (_) => camera()),
    );
    if (!mounted || capture == null) return;
    await _processSelectedImage(
      capture.bytes,
      capture.fileName,
      cameFromCamera: true,
    );
  }

  Future<void> _showProcessingErrorDialog({
    required String title,
    required String message,
  }) async {
    if (!mounted || _isErrorDialogShowing) return;

    _isErrorDialogShowing = true;

    String? action;
    try {
      action = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          title: Row(
            children: [
              const Icon(Icons.error_outline, color: CmTheme.redDanger),
              const SizedBox(width: 10),
              Expanded(child: Text(title)),
            ],
          ),
          content: Text(
            '$message\n\n'
            'Make sure the entire answer sheet is visible, '
            'including all four corner markers and the QR code.',
          ),
          actions: [
            TextButton(
              onPressed: () => _closeDialog(dialogContext, 'back'),
              child: const Text('Go Back'),
            ),
            FilledButton(
              onPressed: () => _closeDialog(
                dialogContext,
                _cameFromCamera ? 'retake' : 'choose_another',
              ),
              child: Text(_cameFromCamera ? 'Retake' : 'Choose Another Image'),
            ),
          ],
        ),
      );
    } finally {
      _isErrorDialogShowing = false;
    }
    if (!mounted) return;

    switch (action) {
      case 'retake':
        if (widget.isInline) {
          await _openCameraCapture();
        } else {
          Navigator.of(context).pop('retake');
        }
      case 'choose_another':
        await _pickImage();
      case 'back':
        if (widget.isInline) {
          _chooseAnother(next: _readyForNextSheet);
        } else if (Navigator.of(context).canPop()) {
          Navigator.of(context).pop('back');
        }
    }
  }

  // ------------------------------------------------------------
  // PROCESS ANSWER SHEET & DETECT CORNER REGISTRATION MARKERS
  // ------------------------------------------------------------

  Future<void> _processImage() async {
    if (_imageBytes == null) return;

    setState(() {
      _phase = _ScanPhase.preparing;
      _scanError = null;
      _verificationDraft = null;
      _processedImageBytes = null;
      _detectedMarkers = null;
      _omrResult = null;
      _identificationOcrNotice = null;
      _scoringResult = null;
      _answersVerified = false;
      _qrMatchedStudent = null;
    });
    _showInlineCard();

    try {
      await _ensureExamAndStudentsLoaded();
      if (!mounted) return;

      setState(() => _phase = _ScanPhase.aligning);
      if (widget.isInline) {
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted) return;
      }
      final alignmentTimer = Stopwatch()..start();

      final result = await AnswerSheetProcessor.processAnswerSheet(
        _imageBytes!,
      );

      debugPrint(
        '[CheckMate][Performance] Image alignment: '
        '${alignmentTimer.elapsedMilliseconds} ms',
      );

      if (!mounted) return;

      // Enforce strict 1-to-1 Answer Sheet <-> Assessment verification right
      // after perspective alignment so answer sheets from any other exam/quiz
      // are immediately rejected.
      _verifyAnswerSheetMatchesAssessment(result.correctedImageBytes);

      setState(() {
        _processedImageBytes = result.correctedImageBytes;
        _detectedMarkers = result.markers;
        _phase = _ScanPhase.ready;
      });
      if (widget.autoProcessOnStart && mounted) {
        await _runOMR();
      }
    } catch (e) {
      if (!mounted) return;

      final errorMessage = e.toString().replaceFirst('Exception: ', '');

      setState(() {
        _phase = _ScanPhase.processingFailed;
        _scanError = errorMessage;
      });

      await _showProcessingErrorDialog(
        title: 'Unable to Process Answer Sheet',
        message: errorMessage,
      );
    }
  }

  // ------------------------------------------------------------
  // RUN OMR + OCR + OPEN VERIFICATION MODAL
  // ------------------------------------------------------------

  Future<void> _runOMR() async {
    final alignedImageBytes = _processedImageBytes;
    if (alignedImageBytes == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        CmTheme.feedbackSnackBar(
          'Please process the answer sheet first.',
          color: CmTheme.amberWarning,
        ),
      );
      return;
    }

    if (widget.sections.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        CmTheme.feedbackSnackBar(
          'No exam sections were provided.',
          color: CmTheme.amberWarning,
        ),
      );
      return;
    }

    setState(() {
      _phase = _ScanPhase.detecting;
      _scanError = null;
    });

    try {
      final omrTimer = Stopwatch()..start();

      final OpenCVOMRResult openCVResult = await OpenCVOMRService.process(
        alignedImageBytes,
        sections: widget.sections,
      );

      debugPrint(
        '[CheckMate][Performance] OpenCV: '
        '${omrTimer.elapsedMilliseconds} ms',
      );

      if (!mounted || !identical(_processedImageBytes, alignedImageBytes)) {
        return;
      }

      final detected = _convertOpenCVResult(openCVResult);
      final ocrTimer = Stopwatch()..start();

      final (result, ocrNotice) = await _readIdentificationAnswers(
        alignedImageBytes,
        detected,
      );

      debugPrint(
        '[CheckMate][Performance] Identification OCR: '
        '${ocrTimer.elapsedMilliseconds} ms',
      );

      if (!mounted || !identical(_processedImageBytes, alignedImageBytes)) {
        return;
      }
      setState(() {
        _omrResult = result;
        _identificationOcrNotice = ocrNotice;
        _scoringResult = null;
        _answersVerified = false;
        _phase = _ScanPhase.verifying;
      });

      if (!mounted) return;

      await _verifyDetectedAnswers(result);
    } catch (e) {
      if (!mounted) return;

      final errorMessage = e.toString().replaceFirst('Exception: ', '');

      setState(() {
        _phase = _ScanPhase.processingFailed;
        _scanError = errorMessage;
      });

      await _showProcessingErrorDialog(
        title: 'Unable to Read Answer Sheet',
        message: errorMessage,
      );
    }
  }

  Future<(OMRProcessingResult, String?)> _readIdentificationAnswers(
    Uint8List alignedImageBytes,
    OMRProcessingResult detected,
  ) async {
    final sections = detected.sections;
    if (!sections.any((section) => section.sectionType == 'identification')) {
      return (detected, null);
    }

    // Match the PDF's single-sheet pagination budget. Later sheets restart
    // at firstSectionY, so their answer boxes need a known page index.
    const sectionHeightBudget =
        AnswerSheetLayout.sheetHeight -
        2 * AnswerSheetLayout.sheetPadding -
        18 -
        97;
    final sectionHeight = sections.fold<double>(
      0,
      (height, section) =>
          height +
          AnswerSheetLayout.calculateSectionHeight(
            type: section.sectionType,
            questionCount: section.questionCount,
          ),
    );
    if (sectionHeight > sectionHeightBudget ||
        sections.length != widget.sections.length) {
      return (
        detected,
        'Enter Identification answers manually for this sheet layout.',
      );
    }

    const fallback =
        'Identification OCR is unavailable. '
        'Enter answers now or review later in My Subjects → Scorebook.';
    try {
      final token = await AuthStorage.getToken();
      final image = img.decodeImage(alignedImageBytes);
      if (token == null || token.isEmpty || image == null) {
        return (detected, fallback);
      }

      final scaleX = image.width / AnswerSheetLayout.sheetWidth;
      final scaleY = image.height / AnswerSheetLayout.sheetHeight;
      // Stay inside the printed border and outside the question number.
      const inset = 1.5;
      final left =
          ((AnswerSheetLayout.sheetPadding +
                      AnswerSheetLayout.questionNumberWidth +
                      inset) *
                  scaleX)
              .ceil();
      final right =
          ((AnswerSheetLayout.sheetWidth -
                      AnswerSheetLayout.sheetPadding -
                      inset) *
                  scaleX)
              .floor();
      final boxes = <(int, int, int, int)>[];
      var sectionY = AnswerSheetLayout.firstSectionY;

      for (var i = 0; i < sections.length; i++) {
        final section = sections[i];
        if (section.questionCount == 0) continue;

        if (section.sectionType == 'identification') {
          var rowY =
              sectionY +
              AnswerSheetLayout.sectionTitleHeight +
              AnswerSheetLayout.sectionTitleGap;
          for (final answer in section.answers) {
            final top = ((rowY + inset) * scaleY).ceil();
            final bottom =
                ((rowY + AnswerSheetLayout.identificationBoxHeight - inset) *
                        scaleY)
                    .floor();
            boxes.add((i, answer.questionNumber, top, bottom));
            rowY +=
                AnswerSheetLayout.identificationBoxHeight +
                AnswerSheetLayout.identificationRowSpacing;
          }
        }

        sectionY += AnswerSheetLayout.calculateSectionHeight(
          type: section.sectionType,
          questionCount: section.questionCount,
        );
      }

      final recognized = <(int, int), String>{};
      final stopwatch = Stopwatch()..start();
      const timeBudget = Duration(seconds: 35);
      var nextBox = 0;
      var failed = 0;

      Future<void> readBoxes() async {
        while (nextBox < boxes.length &&
            mounted &&
            identical(_processedImageBytes, alignedImageBytes)) {
          if (stopwatch.elapsed >= timeBudget) return;

          final (sectionIndex, number, top, bottom) = boxes[nextBox++];

          try {
            final crop = img.copyCrop(
              image,
              x: left,
              y: top,
              width: right - left,
              height: bottom - top,
            );

            // First attempt: original crop.
            final originalBytes = img.encodePng(crop);

            var remaining = timeBudget - stopwatch.elapsed;

            if (remaining <= Duration.zero) {
              failed++;
              return;
            }

            var text = await ApiService.recognizeIdentification(
              token: token,
              imageBytes: originalBytes,
              timeout: remaining,
            );
            debugPrint('[CheckMate][OCR] Q$number attempt 1: "$text"');

            // Second attempt: enhanced crop, only if the first
            // attempt returned no recognizable text.
            if (text.trim().isEmpty) {
              if (stopwatch.elapsed >= timeBudget) {
                failed++;
                continue;
              }

              final enlargedCrop = img.copyResize(
                crop,
                width: crop.width * 2,
                height: crop.height * 2,
                interpolation: img.Interpolation.cubic,
              );

              final enhancedCrop = img.grayscale(enlargedCrop);

              final enhancedBytes = img.encodePng(enhancedCrop);

              remaining = timeBudget - stopwatch.elapsed;

              if (remaining <= Duration.zero) {
                failed++;
                continue;
              }

              text = await ApiService.recognizeIdentification(
                token: token,
                imageBytes: enhancedBytes,
                timeout: remaining,
              );
            }

            if (text.trim().isNotEmpty) {
              recognized[(sectionIndex, number)] = text.trim().toUpperCase();
            } else {
              failed++;
            }
          } catch (e) {
            debugPrint('[CheckMate][OCR] Q$number error: $e');
            failed++;
          }
        }
      }

      // Limit parallel requests and keep a slow OCR service from blocking
      // manual verification indefinitely.
      await Future.wait(
        List.generate(math.min(boxes.length, 4), (_) => readBoxes()),
      );
      final missed = failed + boxes.length - nextBox;
      final notice = missed == 0
          ? null
          : 'OCR could not process $missed Identification '
                'field(s). Enter missing answers now or review later in My Subjects → Scorebook.';

      return (
        OMRProcessingResult(
          debugImageBytes: detected.debugImageBytes,
          sections: [
            for (var i = 0; i < sections.length; i++)
              if (sections[i].sectionType != 'identification')
                sections[i]
              else
                OMRSectionResult(
                  sectionName: sections[i].sectionName,
                  sectionType: sections[i].sectionType,
                  questionCount: sections[i].questionCount,
                  answers: [
                    for (final answer in sections[i].answers)
                      OMRAnswer(
                        questionNumber: answer.questionNumber,
                        answer:
                            recognized[(i, answer.questionNumber)] ??
                            answer.answer,
                        confidence: answer.confidence,
                      ),
                  ],
                ),
          ],
        ),
        notice,
      );
    } catch (_) {
      return (detected, fallback);
    }
  }

  // ------------------------------------------------------------
  // CONVERT OPENCV MEASUREMENTS TO APP OMR RESULTS
  // ------------------------------------------------------------

  OMRProcessingResult _convertOpenCVResult(OpenCVOMRResult openCVResult) {
    const double markedThreshold = 0.55;

    final List<OMRSectionResult> convertedSections = [];
    int openCVSectionIndex = 0;

    for (final JsonMap sourceSection in widget.sections) {
      final String sectionType = _normalizeQuestionType(
        sourceSection['question_type'] ?? sourceSection['type'],
      );
      final String sectionName =
          sourceSection['display_name']?.toString() ??
          sourceSection['section_name']?.toString() ??
          sourceSection['name']?.toString() ??
          'Section';
      final List<dynamic> questions = sourceSection['questions'] is List
          ? List<dynamic>.from(sourceSection['questions'] as List)
          : <dynamic>[];
      final int questionCount = questions.isNotEmpty
          ? questions.length
          : int.tryParse(sourceSection['question_count']?.toString() ?? '0') ??
                0;

      if (sectionType == 'identification') {
        if (openCVSectionIndex < openCVResult.sections.length &&
            openCVResult.sections[openCVSectionIndex].sectionType ==
                'identification') {
          openCVSectionIndex++;
        }
        convertedSections.add(
          OMRSectionResult(
            sectionName: sectionName,
            sectionType: sectionType,
            questionCount: questionCount,
            answers: List<OMRAnswer>.generate(questionCount, (int index) {
              final question = index < questions.length
                  ? questions[index]
                  : null;
              final number = question is Map
                  ? int.tryParse('${question['question_number']}')
                  : null;
              return OMRAnswer(
                questionNumber: number ?? index + 1,
                answer: 'OCR Pending',
                confidence: 0,
              );
            }),
          ),
        );
        continue;
      }

      if (sectionType != 'multiple_choice' && sectionType != 'true_false') {
        continue;
      }

      if (openCVSectionIndex >= openCVResult.sections.length) {
        convertedSections.add(
          OMRSectionResult(
            sectionName: sectionName,
            sectionType: sectionType,
            questionCount: questionCount,
            answers: List<OMRAnswer>.generate(
              questionCount,
              (int index) => OMRAnswer(
                questionNumber: index + 1,
                answer: 'Unanswered',
                confidence: 0,
              ),
            ),
          ),
        );
        continue;
      }

      final OpenCVSectionMeasurement measuredSection =
          openCVResult.sections[openCVSectionIndex];
      if (measuredSection.sectionType != sectionType) {
        throw StateError(
          'OMR section mismatch at "$sectionName": '
          'expected $sectionType but received ${measuredSection.sectionType}.',
        );
      }
      openCVSectionIndex++;
      final List<OMRAnswer> answers = [];

      for (final OpenCVQuestionMeasurement question
          in measuredSection.questions) {
        final List<OpenCVBubbleMeasurement> bubbles =
            List<OpenCVBubbleMeasurement>.from(question.bubbles)
              ..sort((a, b) => b.fillRatio.compareTo(a.fillRatio));

        if (bubbles.isEmpty) {
          answers.add(
            OMRAnswer(
              questionNumber: question.questionNumber,
              answer: 'Unanswered',
              confidence: 0,
            ),
          );
          continue;
        }

        final OpenCVBubbleMeasurement strongest = bubbles.first;
        final OpenCVBubbleMeasurement? second = bubbles.length > 1
            ? bubbles[1]
            : null;

        // Low / lightly shaded mark (0.46 - 0.54):
        // - If only one bubble is lightly shaded, keep its letter marked so it
        //   scores against the answer key (correct if it matches, wrong if not)
        //   while staying flagged as Light Shade (Needs Review).
        // - If two bubbles are both lightly shaded, treat as Double Shade.
        if (strongest.fillRatio >= 0.46 &&
            strongest.fillRatio < markedThreshold) {
          final bothLightlyMarked = second != null && second.fillRatio >= 0.46;
          answers.add(
            OMRAnswer(
              questionNumber: question.questionNumber,
              answer: bothLightlyMarked ? 'Multiple' : strongest.label,
              confidence: strongest.fillRatio.clamp(0.46, 0.78),
            ),
          );
          continue;
        }
        if (strongest.fillRatio < markedThreshold) {
          answers.add(
            OMRAnswer(
              questionNumber: question.questionNumber,
              answer: 'Unanswered',
              confidence: 0,
            ),
          );
          continue;
        }

        if (second != null && second.fillRatio >= markedThreshold) {
          answers.add(
            OMRAnswer(
              questionNumber: question.questionNumber,
              answer: 'Multiple',
              confidence: strongest.fillRatio,
            ),
          );
          continue;
        }

        final double gap = second != null
            ? (strongest.fillRatio - second.fillRatio)
            : 1.0;
        if (second != null && gap < 0.12) {
          answers.add(
            OMRAnswer(
              questionNumber: question.questionNumber,
              answer: strongest.label,
              confidence: math.min(strongest.fillRatio, 0.75),
            ),
          );
          continue;
        }

        // Convert fillRatio + separation gap into a realistic 80%–99% confidence
        // score for clear single-bubble marks.
        final double normalizedConfidence =
            (0.80 +
                    ((strongest.fillRatio - markedThreshold) * 0.35) +
                    (gap * 0.25))
                .clamp(0.82, 0.99);

        answers.add(
          OMRAnswer(
            questionNumber: question.questionNumber,
            answer: strongest.label,
            confidence: normalizedConfidence,
          ),
        );
      }

      convertedSections.add(
        OMRSectionResult(
          sectionName: sectionName,
          sectionType: sectionType,
          questionCount: questionCount,
          answers: answers,
        ),
      );
    }

    return OMRProcessingResult(
      sections: convertedSections,
      debugImageBytes: openCVResult.debugImageBytes,
    );
  }

  String _normalizeQuestionType(dynamic value) {
    final String type = value?.toString().trim().toLowerCase() ?? '';
    switch (type) {
      case 'multiple choice':
      case 'mc':
      case 'mcq':
      case 'multiple_choice':
        return 'multiple_choice';
      case 'true or false':
      case 'true/false':
      case 'tf':
      case 'true_false':
        return 'true_false';
      case 'identification':
      case 'identify':
      case 'id':
        return 'identification';
      default:
        return type;
    }
  }

  // ------------------------------------------------------------
  // STUDENT METADATA HELPERS
  // ------------------------------------------------------------

  String _formatStudentFullName(JsonMap student) {
    final last = (student['last_name']?.toString() ?? '').trim().toUpperCase();
    final first = (student['first_name']?.toString() ?? '')
        .trim()
        .toUpperCase();
    if (last.isNotEmpty && first.isNotEmpty) return '$last, $first';
    if (last.isNotEmpty) return last;
    if (first.isNotEmpty) return first;
    return (student['name']?.toString() ?? '').trim().toUpperCase();
  }

  String _studentSectionName(JsonMap student) {
    final direct = (student['section']?.toString() ?? '').trim();
    if (direct.isNotEmpty) return direct;
    final cls = student['class'];
    if (cls is Map) {
      return (cls['section']?.toString() ?? '').trim();
    }
    return _defaultExamSection();
  }

  String _defaultExamSection() {
    final ex = _exam;
    if (ex == null) return '';
    final selected = ex['selected_section']?.toString().trim() ?? '';
    if (selected.isNotEmpty) return selected;
    if (ex['sections'] is List && (ex['sections'] as List).isNotEmpty) {
      return (ex['sections'] as List).first.toString().trim();
    }
    final cls = ex['class'];
    if (cls is Map) {
      return (cls['section']?.toString() ?? '').trim();
    }
    return (ex['section']?.toString() ?? '').trim();
  }

  List<String> _availableSections() {
    final ex = _exam;
    final selected = ex?['selected_section']?.toString().trim() ?? '';
    if (selected.isNotEmpty) return [selected];
    final set = <String>{};
    if (ex != null) {
      if (ex['sections'] is List) {
        for (final s in ex['sections'] as List) {
          final clean = s?.toString().trim() ?? '';
          if (clean.isNotEmpty) set.add(clean);
        }
      }
      final cls = ex['class'];
      if (cls is Map) {
        final sec = cls['section']?.toString().trim() ?? '';
        if (sec.isNotEmpty) set.add(sec);
      }
    }
    for (final st in _students) {
      final sec = _studentSectionName(st);
      if (sec.isNotEmpty) set.add(sec);
    }
    return set.toList()..sort();
  }

  String _lookupExamLabel(int targetId) {
    for (final item in _allExams) {
      if (int.tryParse('${item['id']}') == targetId) {
        final t = (item['title']?.toString() ?? '').trim();
        final subj = (item['subject_code']?.toString() ?? '').trim();
        if (t.isNotEmpty && subj.isNotEmpty) return '$t ($subj)';
        if (t.isNotEmpty) return t;
      }
    }
    return 'Assessment #$targetId';
  }

  /// Enforces a strict 1-to-1 match between the scanned answer sheet and the
  /// selected assessment ([widget.examId]).
  void _verifyAnswerSheetMatchesAssessment(
    Uint8List alignedImageBytes, {
    String? ocrText,
  }) {
    final int? expectedExamId = int.tryParse(
      '${widget.examId ?? _exam?['id'] ?? ''}',
    );
    if (expectedExamId == null) return;

    final expectedTitle = _examTitle();
    _qrMatchedStudent = null;

    // 1. Check OCR text and file name for explicit exam IDs.
    final combinedText = <String>[?_fileName, ?ocrText].join(' ');

    final checkmateIdMatches = RegExp(
      r'CHECKMATE[-_\s]*EXAM[-_\s]*(\d+)',
      caseSensitive: false,
    ).allMatches(combinedText);

    for (final m in checkmateIdMatches) {
      final foundId = int.tryParse(m.group(1) ?? '');
      if (foundId != null && foundId != expectedExamId) {
        final otherLabel = _lookupExamLabel(foundId);
        throw Exception(
          'Invalid Answer Sheet: This answer sheet belongs to "$otherLabel" '
          '(Exam ID: $foundId), not "$expectedTitle" '
          '(Exam ID: $expectedExamId). '
          'Only the 1-to-1 answer sheet for "$expectedTitle" is accepted.',
        );
      }
    }

    final examIdMatches = RegExp(
      r'Exam\s*ID\s*[:#-]?\s*(\d+)',
      caseSensitive: false,
    ).allMatches(combinedText);

    for (final m in examIdMatches) {
      final foundId = int.tryParse(m.group(1) ?? '');
      if (foundId != null && foundId != expectedExamId) {
        final otherLabel = _lookupExamLabel(foundId);
        throw Exception(
          'Invalid Answer Sheet: This answer sheet belongs to "$otherLabel" '
          '(Exam ID: $foundId), not "$expectedTitle" '
          '(Exam ID: $expectedExamId). '
          'Only the 1-to-1 answer sheet for "$expectedTitle" is accepted.',
        );
      }
    }

    // 2. Check whether the uploaded filename names another assessment.
    final rawFileName = (_fileName ?? '').trim();

    if (rawFileName.isNotEmpty &&
        rawFileName.toLowerCase() != 'camera capture.jpg' &&
        rawFileName.toLowerCase() != 'gallery.jpg') {
      final normFile = rawFileName
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
          .trim();

      final normExpected = expectedTitle
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
          .trim();

      if (normExpected.length >= 4 && !normFile.contains(normExpected)) {
        for (final other in _allExams) {
          final oid = int.tryParse('${other['id']}');
          if (oid == null || oid == expectedExamId) continue;

          final otherTitle = (other['title']?.toString() ?? '').trim();
          final normOther = otherTitle
              .toLowerCase()
              .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
              .trim();

          if (normOther.length >= 5 && normFile.contains(normOther)) {
            throw Exception(
              'Invalid Answer Sheet: The file "$rawFileName" is for '
              '"$otherTitle", not "$expectedTitle". '
              'Only the 1-to-1 answer sheet for "$expectedTitle" is accepted.',
            );
          }
        }
      }
    }

    // 3. Decode the actual QR code from the aligned answer sheet.
    final decodedImage = img.decodeImage(alignedImageBytes);
    if (decodedImage != null) {
      debugPrint(
        '[CheckMate] Corrected image size: '
        '${decodedImage.width} x ${decodedImage.height}',
      );

      final qrX = (decodedImage.width * 0.80).round();
      final qrY = (decodedImage.height * 0.015).round();
      final qrW = (decodedImage.width * 0.18).round();
      final qrH = (decodedImage.height * 0.12).round();

      debugPrint(
        '[CheckMate] Approximate QR crop: '
        'x=$qrX, y=$qrY, width=$qrW, height=$qrH',
      );
    }
    if (decodedImage == null) {
      throw Exception(
        'Invalid Answer Sheet: The uploaded image could not be decoded. '
        'Please upload or capture the answer sheet again.',
      );
    }

    String? qrPayload;

    try {
      final rgbaImage = decodedImage.convert(numChannels: 4);

      final pixelBytes = rgbaImage.getBytes(order: img.ChannelOrder.abgr);

      final source = RGBLuminanceSource(
        rgbaImage.width,
        rgbaImage.height,
        pixelBytes.buffer.asInt32List(),
      );

      final hints = DecodeHints()..put(DecodeHintType.tryHarder);

      // Attempt 1: Hybrid binarization
      try {
        final bitmap = BinaryBitmap(HybridBinarizer(source));

        final result = QRCodeReader().decode(bitmap, hints: hints);

        qrPayload = result.text.trim();
      } catch (e) {
        debugPrint('[CheckMate] Hybrid decode failed: $e');
      }

      // Attempt 2: Global histogram binarization
      if (qrPayload == null || qrPayload.isEmpty) {
        try {
          final bitmap = BinaryBitmap(GlobalHistogramBinarizer(source));

          final result = QRCodeReader().decode(bitmap, hints: hints);

          qrPayload = result.text.trim();
        } catch (e) {
          debugPrint('[CheckMate] Global decode failed: $e');
        }
      }

      debugPrint('[CheckMate] Final QR result: $qrPayload');
    } catch (e) {
      debugPrint('[CheckMate] QR processing error: $e');
    }

    // 4. Require a valid CheckMate QR payload.
    if (qrPayload == null || qrPayload.isEmpty) {
      throw Exception(
        'Invalid Answer Sheet: The CheckMate QR code could not be read. '
        'Please make sure the top-right QR code is visible, clear, and '
        'not cropped.',
      );
    }

    final qrMatch = RegExp(
      r'^CHECKMATE-EXAM-(\d+)-SHEET-(\d+)(?:-C(\d+)-S(\d+))?$',
      caseSensitive: false,
    ).firstMatch(qrPayload);

    if (qrMatch == null) {
      throw Exception(
        'Invalid Answer Sheet: The QR code is not a recognized CheckMate '
        'answer sheet.',
      );
    }

    final scannedExamId = int.tryParse(qrMatch.group(1) ?? '');
    final scannedSheetNumber = int.tryParse(qrMatch.group(2) ?? '');

    if (scannedExamId == null ||
        scannedSheetNumber == null ||
        scannedSheetNumber < 1) {
      throw Exception(
        'Invalid Answer Sheet: The QR code contains invalid exam or sheet '
        'information.',
      );
    }

    // 5. Enforce the exact assessment match.
    if (scannedExamId != expectedExamId) {
      final otherLabel = _lookupExamLabel(scannedExamId);

      throw Exception(
        'Invalid Answer Sheet: This answer sheet belongs to "$otherLabel" '
        '(Exam ID: $scannedExamId), not "$expectedTitle" '
        '(Exam ID: $expectedExamId). '
        'Only the 1-to-1 answer sheet for "$expectedTitle" can be used.',
      );
    }

    // Legacy sheets carry no enrollment ID. The teacher verifies the roster choice.
    if (qrMatch.group(3) == null) return;

    final scannedClassId = int.tryParse(qrMatch.group(3)!);
    final scannedStudentId = int.tryParse(qrMatch.group(4)!);
    if (scannedClassId == null ||
        scannedClassId < 1 ||
        scannedStudentId == null ||
        scannedStudentId < 1) {
      throw Exception(
        'The answer sheet QR code has invalid enrollment details.',
      );
    }

    final expectedClassId = int.tryParse('${_exam?['class_id'] ?? ''}');
    if (expectedClassId != null && scannedClassId != expectedClassId) {
      throw Exception(
        'This answer sheet belongs to a different section. '
        'The scanner is set to ${_defaultExamSection()}.',
      );
    }

    final student = _students.where((entry) {
      final studentClass = entry['class'];
      final classId = int.tryParse(
        '${entry['class_id'] ?? (studentClass is Map ? studentClass['id'] : '')}',
      );
      return classId == scannedClassId &&
          int.tryParse('${entry['id']}') == scannedStudentId;
    }).firstOrNull;
    if (student == null) {
      throw Exception(
        'The student on this sheet is no longer in the selected roster.',
      );
    }
    _qrMatchedStudent = student;
  }

  JsonMap? _matchEnrolledStudent({
    int? selectedId,
    required String studentNumber,
    required String studentName,
    required String sectionName,
  }) {
    if (_students.isEmpty) return null;

    if (selectedId != null) {
      for (final st in _students) {
        if (int.tryParse('${st['id']}') == selectedId) {
          return st;
        }
      }
    }

    final cleanNum = studentNumber.trim().toLowerCase();
    final cleanSec = sectionName.trim().toLowerCase();

    if (cleanNum.isNotEmpty) {
      for (final st in _students) {
        final snum = (st['student_number']?.toString() ?? '')
            .trim()
            .toLowerCase();
        final ssec = _studentSectionName(st).toLowerCase();
        if (snum == cleanNum && (cleanSec.isEmpty || ssec == cleanSec)) {
          return st;
        }
      }
      for (final st in _students) {
        final snum = (st['student_number']?.toString() ?? '')
            .trim()
            .toLowerCase();
        if (snum == cleanNum) return st;
      }
    }

    final cleanName = studentName.trim().toUpperCase().replaceAll(
      RegExp(r'\s+'),
      ' ',
    );
    if (cleanName.isNotEmpty) {
      for (final st in _students) {
        final formatted = _formatStudentFullName(st);
        final ssec = _studentSectionName(st).toLowerCase();
        if (formatted == cleanName && (cleanSec.isEmpty || ssec == cleanSec)) {
          return st;
        }
      }
      for (final st in _students) {
        if (_formatStudentFullName(st) == cleanName) return st;
      }
    }

    return null;
  }

  String _examTitle() => _exam?['title']?.toString().trim().isNotEmpty == true
      ? _exam!['title'].toString().trim()
      : 'Examination';

  String _examSubjectCode() {
    final cls = _exam?['class'];
    final subj = cls is Map ? cls['subject'] : _exam?['subject'];
    if (subj is Map) {
      return subj['code']?.toString().trim() ?? '';
    }
    return _exam?['subject_code']?.toString().trim() ?? '';
  }

  String _examSubjectName() {
    final cls = _exam?['class'];
    final subj = cls is Map ? cls['subject'] : _exam?['subject'];
    if (subj is Map) {
      return subj['name']?.toString().trim() ?? '';
    }
    return _exam?['subject_name']?.toString().trim() ?? '';
  }

  String _examSubjectDisplay() {
    final code = _examSubjectCode();
    final name = _examSubjectName();
    return [code, name].where((e) => e.isNotEmpty).join(' • ');
  }

  // ------------------------------------------------------------
  // STEP 4: VERIFY STUDENT ANSWERS & SCANNING DETAILS MODAL
  // ------------------------------------------------------------

  Future<void> _verifyDetectedAnswers(OMRProcessingResult rawResult) async {
    setState(() => _phase = _ScanPhase.verifying);
    await _ensureExamAndStudentsLoaded();
    if (!mounted) return;

    final draft = _verificationDraft;
    final edits = Map<String, String>.of(
      draft?.edits ?? const <String, String>{},
    );
    final overriddenKeys = Set<String>.of(
      draft?.overriddenKeys ?? const <String>{},
    );
    final confirmedZeroKeys = Set<String>.of(
      draft?.confirmedZeroKeys ?? const <String>{},
    );

    for (
      var sectionIndex = 0;
      sectionIndex < rawResult.sections.length;
      sectionIndex++
    ) {
      final section = rawResult.sections[sectionIndex];
      for (final answer in section.answers) {
        final key = '$sectionIndex:${answer.questionNumber}';
        if (edits.containsKey(key)) continue;
        if (section.sectionType == 'identification') {
          edits[key] =
              (answer.answer == 'OCR Pending' || answer.answer == 'Unanswered')
              ? ''
              : answer.answer.toUpperCase();
        } else {
          edits[key] = answer.answer;
        }
      }
    }

    final availableSections = _availableSections();
    final autoMatched = _qrMatchedStudent;
    final sectionLocked =
        (_exam?['selected_section']?.toString().trim() ?? '').isNotEmpty;
    int? selectedStudentId =
        draft?.selectedStudentId ??
        (autoMatched != null ? int.tryParse('${autoMatched['id']}') : null);

    String selectedSection =
        draft?.section ??
        (autoMatched != null
            ? _studentSectionName(autoMatched)
            : (availableSections.isNotEmpty
                  ? availableSections.first
                  : _defaultExamSection()));

    final nameController = TextEditingController(
      text:
          draft?.studentName ??
          (autoMatched != null ? _formatStudentFullName(autoMatched) : ''),
    );
    final numberController = TextEditingController(
      text:
          draft?.studentNumber ??
          autoMatched?['student_number']?.toString() ??
          '',
    );
    final sectionController = TextEditingController(text: selectedSection);

    final idControllers = <String, TextEditingController>{};
    for (
      var sectionIndex = 0;
      sectionIndex < rawResult.sections.length;
      sectionIndex++
    ) {
      final section = rawResult.sections[sectionIndex];
      if (section.sectionType == 'identification') {
        for (final answer in section.answers) {
          final key = '$sectionIndex:${answer.questionNumber}';
          idControllers[key] = TextEditingController(text: edits[key] ?? '');
        }
      }
    }

    OMRProcessingResult buildCurrentOmr() {
      return OMRProcessingResult(
        debugImageBytes: rawResult.debugImageBytes,
        sections: [
          for (var i = 0; i < rawResult.sections.length; i++)
            OMRSectionResult(
              sectionName: rawResult.sections[i].sectionName,
              sectionType: rawResult.sections[i].sectionType,
              questionCount: rawResult.sections[i].questionCount,
              answers: [
                for (final a in rawResult.sections[i].answers)
                  OMRAnswer(
                    questionNumber: a.questionNumber,
                    answer: () {
                      final key = '$i:${a.questionNumber}';
                      final raw = (edits[key] ?? a.answer).trim();
                      if (rawResult.sections[i].sectionType ==
                          'identification') {
                        if (raw.isEmpty) {
                          return (!overriddenKeys.contains(key) &&
                                  a.answer == 'OCR Pending')
                              ? 'OCR Pending'
                              : 'Unanswered';
                        }
                        return raw.toUpperCase();
                      }
                      if (raw.isEmpty) return 'Unanswered';
                      if ((raw == 'Multiple' || raw == 'Ambiguous') &&
                          overriddenKeys.contains(key)) {
                        return 'Unanswered';
                      }
                      return raw;
                    }(),
                    confidence:
                        overriddenKeys.contains('$i:${a.questionNumber}')
                        ? 1.0
                        : a.confidence,
                  ),
              ],
            ),
        ],
      );
    }

    final bool isMobileSheet = MediaQuery.sizeOf(context).width < 640;

    Widget buildModalBody(
      BuildContext modalContext,
      StateSetter refresh,
      BoxConstraints viewport, {
      required bool keyboardOpen,
    }) {
      final ocrNotice = _identificationOcrNotice;

      // Only unconfirmed Double Shade (Multiple / Ambiguous / low-confidence
      // marked bubble) and Can't Read Handwriting (failed OCR) count as
      // unresolved. Blank / No Shade items score 0 pts and are NOT flagged.
      final unresolvedKeys = <String>{};
      for (var sIdx = 0; sIdx < rawResult.sections.length; sIdx++) {
        final section = rawResult.sections[sIdx];
        for (final answer in section.answers) {
          final key = '$sIdx:${answer.questionNumber}';
          if (overriddenKeys.contains(key)) continue;
          final value = (edits[key] ?? answer.answer).trim();
          final isDoubleShadeOrLowConf =
              section.sectionType != 'identification' &&
              (value == 'Ambiguous' ||
                  value == 'Multiple' ||
                  (value.isNotEmpty &&
                      value != 'Unanswered' &&
                      answer.confidence > 0 &&
                      answer.confidence < 0.80));
          final isCantRead =
              section.sectionType == 'identification' &&
              answer.answer == 'OCR Pending' &&
              value.isEmpty;
          if (isDoubleShadeOrLowConf || isCantRead) {
            unresolvedKeys.add(key);
          }
        }
      }
      final unresolvedCount = unresolvedKeys.length;

      final matchedStudent = _matchEnrolledStudent(
        selectedId: selectedStudentId,
        studentNumber: numberController.text,
        studentName: nameController.text,
        sectionName: sectionController.text,
      );

      final bool nameConfident =
          matchedStudent != null && nameController.text.trim().isNotEmpty;
      final bool numberConfident =
          matchedStudent != null && numberController.text.trim().isNotEmpty;
      final bool sectionConfident =
          sectionController.text.trim().isNotEmpty &&
          (matchedStudent != null ||
              availableSections.contains(sectionController.text.trim()));

      final liveOmr = buildCurrentOmr();
      final liveScore = ScoringService.score(
        omrResult: liveOmr,
        sections: widget.sections,
      );

      final int totalItems = widget.sections.fold<int>(
        0,
        (sum, s) => sum + (int.tryParse('${s['question_count'] ?? 0}') ?? 0),
      );

      final sectionFilteredStudents = _students.where((st) {
        final sec = sectionController.text.trim().toLowerCase();
        if (sec.isEmpty) return true;
        return _studentSectionName(st).toLowerCase() == sec;
      }).toList();
      final rawDropdownStudents = sectionFilteredStudents.isNotEmpty
          ? sectionFilteredStudents
          : _students;
      final dropdownStudents = <JsonMap>[];
      final seenStudentIds = <int>{};
      for (final st in rawDropdownStudents) {
        final sid = int.tryParse('${st['id']}');
        if (sid != null && sid > 0 && seenStudentIds.add(sid)) {
          dropdownStudents.add(st);
        }
      }

      final scrollHeader =
          isMobileSheet ||
          MediaQuery.sizeOf(modalContext).height < 720 ||
          viewport.maxHeight < 540 ||
          keyboardOpen ||
          MediaQuery.textScalerOf(modalContext).scale(19) > 26 ||
          rawResult.sections.length > 8;
      final inset = viewport.maxWidth < 560 ? CmTheme.spaceMd : CmTheme.spaceXl;
      final header = _buildVerificationHeader(
        modalContext,
        totalItems: totalItems,
        totalPoints: liveScore.totalPoints,
        sections: rawResult.sections,
        ocrNotice: ocrNotice,
        unresolvedCount: unresolvedCount,
        scrollHeader: scrollHeader,
        onClose: () => _closeDialog(modalContext, false),
      );

      return ColoredBox(
        color: CmTheme.pageBackground(modalContext),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!scrollHeader)
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: viewport.maxHeight * 0.42,
                ),
                child: SingleChildScrollView(primary: false, child: header),
              )
            else
              const SizedBox.shrink(),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  inset,
                  CmTheme.spaceMd,
                  inset,
                  CmTheme.spaceLg,
                ),
                children: [
                  if (scrollHeader)
                    Padding(
                      padding: const EdgeInsets.only(bottom: CmTheme.spaceMd),
                      child: header,
                    )
                  else
                    const SizedBox.shrink(),
                  _verificationCard(
                    modalContext,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: double.infinity,
                          child: Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: CmTheme.spaceSm,
                            runSpacing: CmTheme.spaceSm,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _verificationIcon(
                                    modalContext,
                                    Icons.badge_outlined,
                                  ),
                                  const SizedBox(width: CmTheme.spaceSm),
                                  Flexible(
                                    child: Text(
                                      'Student Details',
                                      style: CmTheme.cardTitleStyle(
                                        modalContext,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              _buildConfidencePill(
                                modalContext,
                                isConfident: matchedStudent != null,
                                confidentText: autoMatched != null
                                    ? 'Matched to roster'
                                    : 'Matched in Section',
                                warningText: _students.isEmpty
                                    ? 'No Roster Loaded'
                                    : 'Select / Verify Student',
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: CmTheme.spaceMd),

                        if (autoMatched != null)
                          Builder(
                            builder: (context) {
                              final matchedName =
                                  nameController.text.trim().isNotEmpty
                                  ? nameController.text.trim()
                                  : _formatStudentFullName(autoMatched);
                              final matchedNumber =
                                  numberController.text.trim().isNotEmpty
                                  ? numberController.text.trim()
                                  : (autoMatched['student_number']
                                                ?.toString() ??
                                            '')
                                        .trim();
                              final matchedSection =
                                  sectionController.text.trim().isNotEmpty
                                  ? sectionController.text.trim()
                                  : _studentSectionName(autoMatched);
                              final summary = [
                                if (matchedName.isNotEmpty)
                                  matchedNumber.isNotEmpty
                                      ? '$matchedName ($matchedNumber)'
                                      : matchedName,
                                if (matchedSection.isNotEmpty) matchedSection,
                              ].join(' • ');

                              return Container(
                                constraints: const BoxConstraints(
                                  minHeight: kMinInteractiveDimension,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: CmTheme.spaceMd,
                                  vertical: CmTheme.spaceSm,
                                ),
                                decoration: BoxDecoration(
                                  color: CmTheme.fieldFill(modalContext),
                                  borderRadius: BorderRadius.circular(
                                    CmTheme.radiusField,
                                  ),
                                  border: Border.all(
                                    color: CmTheme.hairline(modalContext),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.person_search_outlined,
                                      size: 18,
                                      color: CmTheme.mutedInk(modalContext),
                                    ),
                                    const SizedBox(width: CmTheme.spaceMd),
                                    Expanded(
                                      child: Text(
                                        summary,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: CmTheme.verificationFieldStyle(
                                          modalContext,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: CmTheme.spaceSm),
                                    Icon(
                                      Icons.lock_outline,
                                      size: 16,
                                      color: CmTheme.mutedInk(modalContext),
                                    ),
                                  ],
                                ),
                              );
                            },
                          )
                        else ...[
                          // Quick Select from Enrolled Section Roster
                          if (dropdownStudents.isNotEmpty) ...[
                            Text(
                              'Select Enrolled Student (Quick Fill)',
                              style: CmTheme.partTitleStyle(modalContext),
                            ),
                            const SizedBox(height: CmTheme.spaceXs),
                            DropdownButtonFormField<int>(
                              key: ValueKey(
                                'student-roster-dd-${seenStudentIds.contains(selectedStudentId) ? selectedStudentId : 0}-${dropdownStudents.length}',
                              ),
                              initialValue:
                                  seenStudentIds.contains(selectedStudentId)
                                  ? selectedStudentId
                                  : null,
                              isExpanded: true,
                              isDense: true,
                              itemHeight: null,
                              dropdownColor: CmTheme.cardSurface(modalContext),
                              iconEnabledColor: CmTheme.mutedInk(modalContext),
                              iconDisabledColor: CmTheme.mutedInk(modalContext),
                              decoration: _verificationInputDecoration(
                                modalContext,
                                hint: 'Choose student from section roster (LAST NAME, FIRST NAME)',
                                prefixIcon: Icons.person_search_outlined,
                              ),
                              selectedItemBuilder: (context) =>
                                  dropdownStudents.map((st) {
                                    final name = _formatStudentFullName(st);
                                    final snum =
                                        st['student_number']?.toString() ?? '';
                                    final sec = _studentSectionName(st);
                                    return Align(
                                      alignment: Alignment.centerLeft,
                                      child: Text(
                                        '$name ($snum)${sec.isNotEmpty ? ' • $sec' : ''}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: CmTheme.verificationFieldStyle(
                                          modalContext,
                                        ),
                                      ),
                                    );
                                  }).toList(),
                              items: dropdownStudents.map((st) {
                                final sid = int.tryParse('${st['id']}') ?? 0;
                                final name = _formatStudentFullName(st);
                                final snum =
                                    st['student_number']?.toString() ?? '';
                                final sec = _studentSectionName(st);
                                return DropdownMenuItem<int>(
                                  value: sid,
                                  child: Text(
                                    '$name ($snum)${sec.isNotEmpty ? ' • $sec' : ''}',
                                    style: CmTheme.verificationFieldStyle(
                                      modalContext,
                                    ),
                                  ),
                                );
                              }).toList(),
                              onChanged: (int? sid) {
                                if (sid == null) return;
                                final found = _students.firstWhere(
                                  (s) => int.tryParse('${s['id']}') == sid,
                                  orElse: () => <String, dynamic>{},
                                );
                                if (found.isEmpty) return;
                                refresh(() {
                                  selectedStudentId = sid;
                                  nameController.text = _formatStudentFullName(
                                    found,
                                  );
                                  numberController.text =
                                      found['student_number']?.toString() ?? '';
                                  final sec = _studentSectionName(found);
                                  if (sec.isNotEmpty) {
                                    selectedSection = sec;
                                    sectionController.text = sec;
                                  }
                                });
                              },
                            ),
                            const SizedBox(height: CmTheme.spaceLg),
                          ],

                          // Student Name + Confidence Badge
                          _buildFieldLabelWithConfidence(
                            modalContext,
                            label: 'Student Name (LAST NAME, FIRST NAME)',
                            isConfident: nameConfident,
                            confidentText: '95% Confident',
                            warningText: 'Review Needed',
                          ),
                          const SizedBox(height: CmTheme.spaceXs),
                          TextFormField(
                            maxLines: 1,
                            controller: nameController,
                            cursorColor: CmTheme.brandColor(modalContext),
                            inputFormatters: const [_UpperCaseFormatter()],
                            style: CmTheme.verificationFieldStyle(modalContext),
                            decoration: _verificationInputDecoration(
                              modalContext,
                              hint: 'SURNAME, FIRST NAME',
                              prefixIcon: Icons.person_outline,
                            ),
                            onChanged: (v) {
                              refresh(() {
                                final matched = _matchEnrolledStudent(
                                  selectedId: null,
                                  studentNumber: numberController.text,
                                  studentName: v,
                                  sectionName: sectionController.text,
                                );
                                selectedStudentId = matched != null
                                    ? int.tryParse('${matched['id']}')
                                    : null;
                                if (matched != null &&
                                    numberController.text.trim().isEmpty) {
                                  numberController.text =
                                      matched['student_number']?.toString() ??
                                      '';
                                }
                              });
                            },
                          ),

                          const SizedBox(height: CmTheme.spaceLg),

                          // Student Number + Section Row
                          LayoutBuilder(
                            builder: (context, box) {
                              final labelScale =
                                  MediaQuery.textScalerOf(context).scale(14) /
                                  14;
                              final wide =
                                  box.maxWidth >= 520 * math.max(1, labelScale);
                              final numberField = Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _buildFieldLabelWithConfidence(
                                    modalContext,
                                    label: 'Student Number / ID',
                                    isConfident: numberConfident,
                                    confidentText: '98% Confident',
                                    warningText: 'Review Needed',
                                  ),
                                  const SizedBox(height: CmTheme.spaceXs),
                                  TextFormField(
                                    controller: numberController,
                                    cursorColor: CmTheme.brandColor(
                                      modalContext,
                                    ),
                                    style: CmTheme.verificationFieldStyle(
                                      modalContext,
                                    ),
                                    decoration: _verificationInputDecoration(
                                      modalContext,
                                      hint: 'e.g. 02000416484',
                                      prefixIcon: Icons.numbers_outlined,
                                    ),
                                    onChanged: (v) {
                                      refresh(() {
                                        final matched = _matchEnrolledStudent(
                                          selectedId: null,
                                          studentNumber: v,
                                          studentName: nameController.text,
                                          sectionName: sectionController.text,
                                        );
                                        if (matched != null) {
                                          selectedStudentId = int.tryParse(
                                            '${matched['id']}',
                                          );
                                          nameController.text =
                                              _formatStudentFullName(matched);
                                          final sec = _studentSectionName(
                                            matched,
                                          );
                                          if (sec.isNotEmpty) {
                                            selectedSection = sec;
                                            sectionController.text = sec;
                                          }
                                        } else {
                                          selectedStudentId = null;
                                        }
                                      });
                                    },
                                  ),
                                ],
                              );

                              final sectionField = Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _buildFieldLabelWithConfidence(
                                    modalContext,
                                    label: 'Section',
                                    isConfident: sectionConfident,
                                    confidentText: '99% Confident',
                                    warningText: 'Review Needed',
                                  ),
                                  const SizedBox(height: CmTheme.spaceXs),
                                  if (availableSections.length > 1)
                                    DropdownButtonFormField<String>(
                                      key: ValueKey(
                                        'section-dd-${availableSections.contains(selectedSection) ? selectedSection : availableSections.first}',
                                      ),
                                      initialValue:
                                          availableSections.contains(
                                            selectedSection,
                                          )
                                          ? selectedSection
                                          : availableSections.first,
                                      isExpanded: true,
                                      isDense: true,
                                      itemHeight: null,
                                      dropdownColor: CmTheme.cardSurface(
                                        modalContext,
                                      ),
                                      iconEnabledColor: CmTheme.mutedInk(
                                        modalContext,
                                      ),
                                      iconDisabledColor: CmTheme.mutedInk(
                                        modalContext,
                                      ),
                                      decoration: _verificationInputDecoration(
                                        modalContext,
                                        hint: 'Select section',
                                        prefixIcon: Icons.groups_outlined,
                                      ),
                                      items: availableSections
                                          .map(
                                            (sec) => DropdownMenuItem<String>(
                                              value: sec,
                                              child: Text(
                                                sec,
                                                style:
                                                    CmTheme.verificationFieldStyle(
                                                      modalContext,
                                                    ),
                                              ),
                                            ),
                                          )
                                          .toList(),
                                      onChanged: (val) {
                                        if (val == null) return;
                                        refresh(() {
                                          selectedSection = val;
                                          sectionController.text = val;
                                        });
                                      },
                                    )
                                  else
                                    TextFormField(
                                      readOnly: sectionLocked,
                                      controller: sectionController,
                                      cursorColor: CmTheme.brandColor(
                                        modalContext,
                                      ),
                                      inputFormatters: const [
                                        _UpperCaseFormatter(),
                                      ],
                                      style: CmTheme.verificationFieldStyle(
                                        modalContext,
                                      ),
                                      decoration: _verificationInputDecoration(
                                        modalContext,
                                        readOnly: sectionLocked,
                                        hint: 'e.g. BSIT31A',
                                        prefixIcon: Icons.groups_outlined,
                                      ),
                                      onChanged: (v) {
                                        refresh(() {
                                          selectedSection = v.trim();
                                        });
                                      },
                                    ),
                                ],
                              );

                              if (wide) {
                                return Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(child: numberField),
                                    const SizedBox(width: CmTheme.spaceMd),
                                    Expanded(child: sectionField),
                                  ],
                                );
                              }
                              return Column(
                                children: [
                                  numberField,
                                  const SizedBox(height: CmTheme.spaceLg),
                                  sectionField,
                                ],
                              );
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
                  for (
                    var sectionIndex = 0;
                    sectionIndex < rawResult.sections.length;
                    sectionIndex++
                  ) ...[
                    const SizedBox(height: CmTheme.spaceMd),
                    _buildSectionVerificationCard(
                      modalContext,
                      sectionIndex: sectionIndex,
                      section: rawResult.sections[sectionIndex],
                      sourceSection: sectionIndex < widget.sections.length
                          ? widget.sections[sectionIndex]
                          : const <String, dynamic>{},
                      edits: edits,
                      overriddenKeys: overriddenKeys,
                      confirmedZeroKeys: confirmedZeroKeys,
                      idControllers: idControllers,
                      refresh: refresh,
                    ),
                  ],
                ],
              ),
            ),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: viewport.maxHeight * 0.56),
              child: SingleChildScrollView(
                primary: false,
                reverse: true,
                child: _buildVerificationFooter(
                  modalContext,
                  score: liveScore,
                  unresolvedCount: unresolvedCount,
                  onCancel: () => _closeDialog(modalContext, false),
                  // Always enabled once student is matched — never blocks fast
                  // scanning when Double Shade or Can't Read items exist.
                  onConfirm:
                      ((_students.isNotEmpty || sectionLocked) &&
                          matchedStudent == null)
                      ? null
                      : () => _closeDialog(modalContext, true),
                ),
              ),
            ),
          ],
        ),
      );
    }

    Future<bool?>? reviewDismissed;
    Widget reviewContents(BuildContext routeContext) {
      reviewDismissed = ModalRoute.of<bool>(routeContext)?.completed;
      final keyboardOpen = MediaQuery.viewInsetsOf(routeContext).bottom > 0;
      return StatefulBuilder(
        builder: (modalContext, refresh) => LayoutBuilder(
          builder: (context, viewport) => buildModalBody(
            modalContext,
            refresh,
            viewport,
            keyboardOpen: keyboardOpen,
          ),
        ),
      );
    }

    final bool? confirmed = isMobileSheet
        ? await showModalBottomSheet<bool>(
            context: context,
            isScrollControlled: true,
            isDismissible: false,
            enableDrag: false,
            backgroundColor: CmTheme.transparent,
            useSafeArea: true,
            builder: (sheetContext) => Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
              ),
              child: FractionallySizedBox(
                heightFactor: 0.94,
                child: Material(
                  color: CmTheme.cardSurface(sheetContext),
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(CmTheme.radiusCard),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: reviewContents(sheetContext),
                ),
              ),
            ),
          )
        : await showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (dialogContext) => Dialog(
              backgroundColor: CmTheme.cardSurface(dialogContext),
              surfaceTintColor: CmTheme.transparent,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(CmTheme.radiusCard),
              ),
              insetPadding: const EdgeInsets.all(CmTheme.space2xl),
              // Apply keyboard insets before text fields scroll the caret into view.
              insetAnimationDuration: Duration.zero,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: 860,
                  maxHeight: MediaQuery.sizeOf(dialogContext).height * 0.88,
                ),
                child: reviewContents(dialogContext),
              ),
            ),
          );

    // The route still paints during its exit animation.
    await reviewDismissed;

    final finalName = nameController.text.trim().toUpperCase();
    final finalNumber = numberController.text.trim();
    final finalSection = sectionController.text.trim();
    final matchedStudent = _matchEnrolledStudent(
      selectedId: selectedStudentId,
      studentNumber: finalNumber,
      studentName: finalName,
      sectionName: finalSection,
    );

    nameController.dispose();
    numberController.dispose();
    sectionController.dispose();
    for (final c in idControllers.values) {
      c.dispose();
    }

    if (!mounted) return;
    if (widget.isInline) {
      _verificationDraft = _VerificationDraft(
        edits: edits,
        overriddenKeys: overriddenKeys,
        confirmedZeroKeys: confirmedZeroKeys,
        selectedStudentId: selectedStudentId,
        studentName: finalName,
        studentNumber: finalNumber,
        section: finalSection,
      );
    }
    if (confirmed != true) {
      setState(() => _phase = _ScanPhase.verificationCancelled);
      _showInlineCard();
      return;
    }

    final verified = buildCurrentOmr();
    final score = ScoringService.score(
      omrResult: verified,
      sections: widget.sections,
    );

    setState(() {
      if (!widget.isInline) _omrResult = verified;
      _scoringResult = score;
      _answersVerified = true;
    });

    await _recordVerifiedScoreAndPrompt(
      verifiedOmr: verified,
      score: score,
      matchedStudent: matchedStudent,
      studentName: matchedStudent != null
          ? _formatStudentFullName(matchedStudent)
          : finalName,
      studentNumber: matchedStudent != null
          ? (matchedStudent['student_number']?.toString() ?? finalNumber)
          : finalNumber,
      sectionName: matchedStudent != null
          ? _studentSectionName(matchedStudent)
          : finalSection,
    );
  }

  // ------------------------------------------------------------
  // STEP 5: SAVE TO POSTGRESQL SCOREBOOK & SHOW POST-SCORING MODAL
  // ------------------------------------------------------------

  Future<void> _recordVerifiedScoreAndPrompt({
    required OMRProcessingResult verifiedOmr,
    required ScoringResult score,
    required JsonMap? matchedStudent,
    required String studentName,
    required String studentNumber,
    required String sectionName,
  }) async {
    final int? examId = int.tryParse('${widget.examId ?? _exam?['id'] ?? ''}');
    if (examId == null) return;

    setState(() => _phase = _ScanPhase.saving);

    bool updatedExisting = false;
    int? recordedAttemptId;
    int? resolvedStudentId = matchedStudent != null
        ? int.tryParse('${matchedStudent['id']}')
        : null;
    int? resolvedClassId = matchedStudent != null
        ? int.tryParse(
            '${matchedStudent['class_id'] ?? (matchedStudent['class'] is Map ? (matchedStudent['class'] as Map)['id'] : '')}',
          )
        : int.tryParse('${_exam?['class_id'] ?? ''}');

    // Build flat answers payload for POST /attempts, preserving per-item
    // verification_status ('needs_review' vs 'verified').
    var hasNeedsReview = false;
    final answersPayload = <JsonMap>[];
    for (var sIdx = 0; sIdx < score.sections.length; sIdx++) {
      final sec = score.sections[sIdx];
      final omrSec = sIdx < verifiedOmr.sections.length
          ? verifiedOmr.sections[sIdx]
          : null;
      for (var aIdx = 0; aIdx < sec.answers.length; aIdx++) {
        final ans = sec.answers[aIdx];
        final omrAns = (omrSec != null && aIdx < omrSec.answers.length)
            ? omrSec.answers[aIdx]
            : null;
        final rawAns = (omrAns?.answer ?? ans.studentAnswer).trim();
        final isUnresolved =
            rawAns == 'Multiple' ||
            rawAns == 'Ambiguous' ||
            rawAns == 'OCR Pending' ||
            (rawAns.isNotEmpty &&
                rawAns != 'Unanswered' &&
                ans.confidence > 0 &&
                ans.confidence < 0.80);
        if (isUnresolved) hasNeedsReview = true;
        answersPayload.add({
          if (ans.questionId != null) 'question_id': ans.questionId,
          if (sec.sectionId != null) 'section_id': sec.sectionId,
          'section_index': sIdx,
          'question_number': ans.questionNumber,
          'answer': rawAns,
          'confidence': ans.confidence,
          'verification_status': isUnresolved ? 'needs_review' : 'verified',
        });
      }
    }

    try {
      final token = await AuthStorage.getToken();
      if (token == null || token.isEmpty) {
        throw Exception('Your session has expired. Please log in again.');
      }

      final response = await MySubjectsApi.recordScannedAttempt(
        token,
        examId: examId,
        studentId: resolvedStudentId,
        classId: resolvedClassId,
        studentNumber: studentNumber,
        sectionName: sectionName,
        answers: answersPayload,
      );

      updatedExisting = response['updated_existing'] == true;
      final attemptMap = response['attempt'];
      if (attemptMap is Map) {
        if (attemptMap['needs_review'] == true) {
          hasNeedsReview = true;
        }
        recordedAttemptId = int.tryParse(
          '${attemptMap['attempt_id'] ?? attemptMap['id'] ?? ''}',
        );
        resolvedStudentId =
            int.tryParse(
              '${attemptMap['student_id'] ?? resolvedStudentId ?? ''}',
            ) ??
            resolvedStudentId;
        resolvedClassId =
            int.tryParse(
              '${attemptMap['class_id'] ?? resolvedClassId ?? ''}',
            ) ??
            resolvedClassId;
      }
    } catch (e) {
      if (!mounted) return;
      final message = e.toString().replaceFirst('Exception: ', '');
      setState(() {
        _phase = _ScanPhase.recordingFailed;
        _scanError = message;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        CmTheme.feedbackSnackBar(
          'Failed to save score to scorebook: $message',
          color: CmTheme.redDanger,
          duration: const Duration(seconds: 6),
        ),
      );
      return;
    }

    if (!mounted) return;
    setState(() {
      _phase = _ScanPhase.recorded;
      _lastUpdatedExisting = updatedExisting;
      _lastNeedsReview = hasNeedsReview;
      _lastRecordedStudent = {
        'id': resolvedStudentId,
        'class_id': resolvedClassId,
        'name': studentName,
        'student_number': studentNumber,
        'section': sectionName,
      };
    });

    final String? nextAction = await _showPostScoringDialog(
      score: score,
      updatedExisting: updatedExisting,
      needsReview: hasNeedsReview,
      studentName: studentName.isEmpty ? 'ENROLLED STUDENT' : studentName,
      studentNumber: studentNumber.isEmpty ? '—' : studentNumber,
      sectionName: sectionName.isEmpty ? _defaultExamSection() : sectionName,
    );

    if (!mounted) return;
    if (widget.isInline) {
      final fromCamera = _cameFromCamera;
      _chooseAnother(next: _readyForNextSheet);

      if (nextAction == 'scan_next') {
        _nextScanAction = fromCamera ? _openCameraCapture : _pickImage;
        return;
      }
    }

    if (nextAction == 'view_subjects') {
      if (resolvedClassId != null && resolvedStudentId != null) {
        mySubjectsScorebookTarget.value = MySubjectsScorebookTarget(
          classId: resolvedClassId,
          examId: examId,
          studentId: resolvedStudentId,
          studentNumber: studentNumber,
          studentName: studentName,
          sectionName: sectionName,
          attemptId: recordedAttemptId,
        );
      }
      if (widget.isInline) {
        widget.onViewInMySubjects?.call();
      } else if (widget.onViewInMySubjects != null) {
        Navigator.of(context).pop('view_subjects');
        widget.onViewInMySubjects!.call();
      } else {
        final shell = context.findAncestorWidgetOfExactType<TeacherShell>();
        if (shell != null) {
          shell.onSelect(TeacherPage.subjects);
        } else {
          Navigator.of(context).pop('view_subjects');
        }
      }
    } else if (!widget.isInline && nextAction == 'scan_next') {
      if (widget.initialImageBytes != null) {
        // Came from AnswerSheetCameraScreen -> return 'scan_next' so camera relaunches.
        Navigator.of(context).pop('scan_next');
      } else {
        _chooseAnother();
        await _pickImage();
      }
    }
  }

  Future<String?> _showPostScoringDialog({
    required ScoringResult score,
    required bool updatedExisting,
    required bool needsReview,
    required String studentName,
    required String studentNumber,
    required String sectionName,
  }) {
    final subjectDisplay = _examSubjectDisplay();

    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return Dialog(
          backgroundColor: CmTheme.activeSurface,
          surfaceTintColor: CmTheme.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 24,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Top Status Badge (Emerald when finalized, Amber when Needs Review)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: needsReview
                          ? CmTheme.amberWarning.withValues(alpha: 0.16)
                          : CmTheme.emeraldSuccess.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          needsReview
                              ? Icons.warning_amber_rounded
                              : Icons.check_circle,
                          size: 16,
                          color: needsReview
                              ? CmTheme.amberWarning
                              : CmTheme.activeInk,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            needsReview
                                ? (updatedExisting
                                      ? 'Score updated (Needs Review)'
                                      : 'Saved to Scorebook (Needs Review)')
                                : (updatedExisting
                                      ? 'Score updated in Scorebook'
                                      : 'Saved to Scorebook'),
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: CmTheme.activeInk,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Header
                  Text(
                    'Score Recorded',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: CmTheme.activeInk,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subjectDisplay.isNotEmpty
                        ? '${_examTitle()} • $subjectDisplay'
                        : _examTitle(),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: CmTheme.activeMuted,
                    ),
                  ),
                  const SizedBox(height: 22),

                  // Circular Animated Score Ring
                  TweenAnimationBuilder<double>(
                    tween: Tween<double>(
                      begin: 0,
                      end: (score.percentage / 100.0).clamp(0.0, 1.0),
                    ),
                    duration: const Duration(milliseconds: 850),
                    curve: Curves.easeOutCubic,
                    builder: (context, progress, _) {
                      return SizedBox(
                        width: 152,
                        height: 152,
                        child: CustomPaint(
                          painter: _ScoreRingPainter(
                            progress: progress,
                            trackColor: CmTheme.activeLine,
                            progressColor: CmTheme.activeInk,
                          ),
                          child: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '${_formatNum(score.earnedPoints)}/${_formatNum(score.totalPoints)}',
                                  style: TextStyle(
                                    fontSize: 26,
                                    fontWeight: FontWeight.w800,
                                    color: CmTheme.activeInk,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${(progress * 100).round()}%',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: CmTheme.activeInk,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 22),

                  // Student Info Summary Card
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: CmTheme.activePage,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: CmTheme.activeLine),
                    ),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 20,
                          backgroundColor: CmTheme.navy.withValues(alpha: 0.1),
                          child: Text(
                            studentName.isNotEmpty ? studentName[0] : 'S',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: CmTheme.activeInk,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                studentName,
                                style: TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w700,
                                  color: CmTheme.activeInk,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'ID: $studentNumber • Section: $sectionName',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                  color: CmTheme.activeMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Part-by-Part Score Breakdown
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: CmTheme.activeSurface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: CmTheme.activeLine),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Part-by-Part Score Breakdown',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: CmTheme.activeMuted,
                          ),
                        ),
                        const SizedBox(height: 10),
                        for (var i = 0; i < score.sections.length; i++) ...[
                          if (i > 0)
                            Padding(
                              padding: EdgeInsets.symmetric(vertical: 6),
                              child: Divider(
                                height: 1,
                                color: CmTheme.activeLine,
                              ),
                            ),
                          Row(
                            children: [
                              Icon(
                                _sectionIcon(score.sections[i].sectionType),
                                size: 17,
                                color: CmTheme.activeInk,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  score.sections[i].sectionName,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: CmTheme.activeInk,
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: CmTheme.emeraldSuccess.withValues(
                                    alpha: 0.12,
                                  ),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '${_formatNum(score.sections[i].earnedPoints)} / ${_formatNum(score.sections[i].totalPoints)}',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: CmTheme.activeInk,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),

                  // Action Buttons:
                  // 1. View in My Subjects (Primary Deep Navy CTA)
                  // 2. Scan Next Sheet (Navy Outline button)
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () =>
                          _closeDialog(dialogContext, 'view_subjects'),
                      style: FilledButton.styleFrom(
                        backgroundColor: CmTheme.navy,
                        foregroundColor: CmTheme.surfaceWhite,
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      icon: const Icon(Icons.menu_book_outlined, size: 19),
                      label: const Text(
                        'View in My Subjects',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14.5,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () => _closeDialog(dialogContext, 'scan_next'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: CmTheme.activeInk,
                        side: BorderSide(color: CmTheme.activeInk, width: 1.3),
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      icon: const Icon(
                        Icons.document_scanner_outlined,
                        size: 19,
                      ),
                      label: const Text(
                        'Scan Next Sheet',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14.5,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // ------------------------------------------------------------
  // VERIFICATION DIALOG PRESENTATION
  // ------------------------------------------------------------

  Widget _buildVerificationHeader(
    BuildContext context, {
    required int totalItems,
    required num totalPoints,
    required List<OMRSectionResult> sections,
    required String? ocrNotice,
    required int unresolvedCount,
    required bool scrollHeader,
    required VoidCallback onClose,
  }) {
    final subject = _examSubjectDisplay();
    return Container(
      padding: EdgeInsets.fromLTRB(
        scrollHeader ? CmTheme.spaceLg : CmTheme.space2xl,
        CmTheme.spaceLg,
        CmTheme.spaceMd,
        CmTheme.spaceLg,
      ),
      decoration: BoxDecoration(
        color: CmTheme.cardSurface(context),
        borderRadius: scrollHeader
            ? BorderRadius.circular(CmTheme.radiusCard)
            : null,
        border: scrollHeader
            ? Border.all(color: CmTheme.hairline(context))
            : Border(bottom: BorderSide(color: CmTheme.hairline(context))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _verificationIcon(context, Icons.fact_check_outlined, size: 42),
              const SizedBox(width: CmTheme.spaceMd),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        'Verify Student Answers & Scanning Details',
                        style: CmTheme.verificationTitleStyle(context),
                      ),
                    ),
                    const SizedBox(height: CmTheme.spaceXs),
                    Text(_examTitle(), style: CmTheme.bodyMutedStyle(context)),
                  ],
                ),
              ),
              const SizedBox(width: CmTheme.spaceXs),
              IconButton(
                onPressed: onClose,
                tooltip: 'Close',
                icon: Icon(Icons.close, color: CmTheme.mutedInk(context)),
              ),
            ],
          ),
          const SizedBox(height: CmTheme.spaceMd),
          Wrap(
            spacing: CmTheme.spaceSm,
            runSpacing: CmTheme.spaceXs,
            children: [
              if (subject.isNotEmpty)
                _verificationBadge(
                  context,
                  subject,
                  icon: Icons.menu_book_outlined,
                  outlined: true,
                ),
              _verificationBadge(
                context,
                '$totalItems Items • ${_formatNum(totalPoints)} pts',
                icon: Icons.quiz_outlined,
                outlined: true,
              ),
              for (final section in sections)
                _verificationBadge(
                  context,
                  '${section.sectionName} (${section.questionCount})',
                  icon: _sectionIcon(section.sectionType),
                  outlined: true,
                ),
            ],
          ),
          if (ocrNotice != null) ...[
            const SizedBox(height: CmTheme.spaceMd),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.info_outline,
                  size: 17,
                  color: CmTheme.mutedInk(context),
                ),
                const SizedBox(width: CmTheme.spaceSm),
                Expanded(
                  child: Text(
                    ocrNotice,
                    style: CmTheme.bodyMutedStyle(context),
                  ),
                ),
              ],
            ),
          ],
          if (unresolvedCount > 0) ...[
            const SizedBox(height: CmTheme.spaceMd),
            Semantics(
              liveRegion: true,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: CmTheme.spaceMd,
                  vertical: CmTheme.spaceSm,
                ),
                decoration: BoxDecoration(
                  color: CmTheme.verificationWarningFill(context),
                  borderRadius: BorderRadius.circular(CmTheme.radiusTile),
                  border: Border.all(
                    color: CmTheme.verificationWarningStroke(context),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      size: 18,
                      color: CmTheme.verificationWarningInk(context),
                    ),
                    const SizedBox(width: CmTheme.spaceSm),
                    Expanded(
                      child: Text(
                        '$unresolvedCount item(s) flagged for review. You can confirm or edit them now, or record and review later in My Subjects → Scorebook.',
                        style: CmTheme.calloutTextStyle(context).copyWith(
                          color: CmTheme.verificationWarningInk(context),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildVerificationFooter(
    BuildContext context, {
    required ScoringResult score,
    required int unresolvedCount,
    required VoidCallback onCancel,
    required VoidCallback? onConfirm,
  }) {
    final scoreSummary = Semantics(
      liveRegion: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Live Verified Score', style: CmTheme.trustLabelStyle(context)),
          const SizedBox(height: CmTheme.spaceXxs),
          Wrap(
            spacing: CmTheme.spaceSm,
            runSpacing: CmTheme.spaceXs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '${_formatNum(score.earnedPoints)} / ${_formatNum(score.totalPoints)}',
                style: CmTheme.verificationScoreStyle(context),
              ),
              _verificationBadge(
                context,
                '${score.percentage.round()}%',
                fill: CmTheme.successSoftFill(context),
                ink: CmTheme.successPillInk(context),
              ),
            ],
          ),
          if (unresolvedCount > 0)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                'Will save as Needs Review (editable in Scorebook)',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: CmTheme.verificationWarningInk(context),
                ),
              ),
            ),
        ],
      ),
    );
    final actions = OverflowBar(
      alignment: MainAxisAlignment.end,
      overflowAlignment: OverflowBarAlignment.end,
      spacing: CmTheme.spaceSm,
      overflowSpacing: CmTheme.spaceXs,
      children: [
        TextButton(
          onPressed: onCancel,
          style: TextButton.styleFrom(
            foregroundColor: CmTheme.mutedInk(context),
            textStyle: CmTheme.calloutButtonTextStyle(context),
            minimumSize: const Size(0, kMinInteractiveDimension),
            padding: const EdgeInsets.symmetric(horizontal: CmTheme.spaceMd),
          ),
          child: const Text('Cancel', textAlign: TextAlign.center),
        ),
        FilledButton(
          onPressed: onConfirm,
          style: CmTheme.scannerPrimaryButtonStyle(context).copyWith(
            minimumSize: const WidgetStatePropertyAll(
              Size(0, kMinInteractiveDimension),
            ),
            padding: const WidgetStatePropertyAll(
              EdgeInsets.symmetric(
                horizontal: CmTheme.spaceLg,
                vertical: CmTheme.spaceSm,
              ),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.check_circle_outline, size: 18),
              const SizedBox(width: CmTheme.spaceSm),
              Flexible(
                child: Text(
                  unresolvedCount > 0
                      ? 'Record & Review Later'
                      : 'Confirm & Record Score',
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        ),
      ],
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: CmTheme.cardSurface(context),
        border: Border(top: BorderSide(color: CmTheme.hairline(context))),
      ),
      child: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
            final compact = constraints.maxWidth < 560 * math.max(1, scale);
            return Padding(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? CmTheme.spaceMd : CmTheme.space2xl,
                vertical: CmTheme.spaceSm,
              ),
              child: compact
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        scoreSummary,
                        const SizedBox(height: CmTheme.spaceXs),
                        actions,
                      ],
                    )
                  : Row(
                      children: [
                        Expanded(child: scoreSummary),
                        const SizedBox(width: CmTheme.spaceLg),
                        Flexible(flex: 2, child: actions),
                      ],
                    ),
            );
          },
        ),
      ),
    );
  }

  Widget _verificationCard(BuildContext context, {required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(CmTheme.spaceLg),
      decoration: BoxDecoration(
        color: CmTheme.cardSurface(context),
        borderRadius: BorderRadius.circular(CmTheme.radiusCard),
        border: Border.all(color: CmTheme.hairline(context)),
        boxShadow: CmTheme.cardShadowFor(context),
      ),
      child: child,
    );
  }

  Widget _verificationIcon(
    BuildContext context,
    IconData icon, {
    double size = 34,
  }) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: CmTheme.fieldFill(context),
        borderRadius: BorderRadius.circular(CmTheme.radiusTile),
      ),
      child: Icon(icon, color: CmTheme.primaryInk(context), size: size * 0.53),
    );
  }

  Widget _buildSectionVerificationCard(
    BuildContext context, {
    required int sectionIndex,
    required OMRSectionResult section,
    required JsonMap sourceSection,
    required Map<String, String> edits,
    required Set<String> overriddenKeys,
    required Set<String> confirmedZeroKeys,
    required Map<String, TextEditingController> idControllers,
    required StateSetter refresh,
  }) {
    final isMc = section.sectionType == 'multiple_choice';
    final isTf = section.sectionType == 'true_false';
    final List<String> options = isMc
        ? const ['A', 'B', 'C', 'D']
        : (isTf ? const ['T', 'F'] : const []);

    final rawQuestions = sourceSection['questions'];
    final sourceQuestions = [
      if (rawQuestions is List)
        for (final q in rawQuestions)
          if (q is Map) JsonMap.from(q),
    ];

    final hasAnyAnswerKey = sourceQuestions.any(
      (q) => (q['correct_answer']?.toString() ?? '').trim().isNotEmpty,
    );

    JsonMap? findQuestion(int qNum) {
      for (final q in sourceQuestions) {
        if (int.tryParse('${q['question_number']}') == qNum) return q;
      }
      return null;
    }

    String? bubbleValue(String value) {
      final normalized = value.trim().toUpperCase();
      if (isTf) {
        return switch (normalized) {
          'T' || 'TRUE' => 'T',
          'F' || 'FALSE' => 'F',
          _ => null,
        };
      }
      return options.contains(normalized) ? normalized : null;
    }

    Widget buildAnswerRow(OMRAnswer answer) {
      final key = '$sectionIndex:${answer.questionNumber}';
      final currentVal = (edits[key] ?? answer.answer).trim();
      final wasOverridden = overriddenKeys.contains(key);
      final isConfirmedZero = confirmedZeroKeys.contains(key);
      final qMeta = findQuestion(answer.questionNumber);
      final expectedKey = (qMeta?['correct_answer']?.toString() ?? '').trim();

      final hasBubbles = options.isNotEmpty;
      final isDoubleShade =
          hasBubbles &&
          !wasOverridden &&
          (currentVal == 'Multiple' || currentVal == 'Ambiguous');
      final isLightShade =
          hasBubbles &&
          !wasOverridden &&
          !isDoubleShade &&
          currentVal.isNotEmpty &&
          currentVal != 'Unanswered' &&
          answer.confidence > 0 &&
          answer.confidence < 0.80;
      final isCantRead =
          !hasBubbles &&
          !wasOverridden &&
          answer.answer == 'OCR Pending' &&
          currentVal.isEmpty;

      final bool isLowConfidence = isDoubleShade || isLightShade || isCantRead;

      final bool isHighConfidence =
          (wasOverridden &&
              !isConfirmedZero &&
              currentVal.isNotEmpty &&
              currentVal != 'Unanswered') ||
          (!isLowConfidence &&
              currentVal.isNotEmpty &&
              currentVal != 'Unanswered' &&
              answer.confidence >= 0.80);

      final int confPct = wasOverridden
          ? 100
          : (answer.confidence * 100).round().clamp(0, 99);

      final isOcrSuggestion =
          !hasBubbles &&
          !wasOverridden &&
          !isLowConfidence &&
          answer.confidence == 0 &&
          currentVal.isNotEmpty &&
          currentVal != 'Unanswered';

      final Widget confidencePill;
      if (isLowConfidence) {
        confidencePill = InkWell(
          borderRadius: BorderRadius.circular(CmTheme.radiusPill),
          onTap: () => refresh(() {
            if (isLightShade) {
              // Confirm the lightly-shaded bubble as the student's actual answer.
              overriddenKeys.add(key);
              confirmedZeroKeys.remove(key);
            } else {
              // Confirm Double Shade or Can't Read Handwriting as 0 pts.
              if (hasBubbles) edits[key] = 'Unanswered';
              overriddenKeys.add(key);
              confirmedZeroKeys.add(key);
            }
          }),
          child: Tooltip(
            message: isLightShade
                ? 'Click to confirm "$currentVal" (or tap the bubble to unmark)'
                : 'Click to confirm as 0 pts',
            child: _buildConfidencePill(
              context,
              isConfident: false,
              confidentText: 'Verified',
              warningText: 'Needs Review',
            ),
          ),
        );
      } else if (isConfirmedZero) {
        confidencePill = _verificationBadge(
          context,
          'Confirmed · 0 pts',
          icon: Icons.check_circle_outline,
        );
      } else {
        confidencePill = _buildItemConfidencePill(
          context,
          isHighConfidence: isHighConfidence,
          isLowConfidence: false,
          wasOverridden: wasOverridden,
          confPct: confPct,
          currentVal: isOcrSuggestion ? 'OCR · Detected' : currentVal,
        );
      }

      final selectedOption = bubbleValue(currentVal);
      final keyOption = bubbleValue(expectedKey);
      final questionLabel = Text(
        'Q${answer.questionNumber}',
        style: CmTheme.partTitleStyle(context),
      );
      final keyLabel = expectedKey.isEmpty
          ? null
          : Text(
              'Answer Key: ${expectedKey.toUpperCase()}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: CmTheme.bodyMutedStyle(context),
            );

      // Identification rows: stacked text input + plain red notice only if Can't Read Handwriting
      if (!hasBubbles) {
        return Container(
          margin: const EdgeInsets.only(bottom: CmTheme.spaceSm),
          padding: const EdgeInsets.symmetric(
            horizontal: CmTheme.spaceMd,
            vertical: CmTheme.spaceSm,
          ),
          decoration: BoxDecoration(
            color: CmTheme.pageBackground(context),
            borderRadius: BorderRadius.circular(CmTheme.radiusTile),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  questionLabel,
                  if (isCantRead) ...[
                    const SizedBox(width: 8),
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
                  const SizedBox(width: CmTheme.spaceSm),
                  confidencePill,
                ],
              ),
              const SizedBox(height: CmTheme.spaceSm),
              TextFormField(
                controller: idControllers[key],
                inputFormatters: const [_UpperCaseFormatter()],
                cursorColor: CmTheme.brandColor(context),
                style: CmTheme.verificationFieldStyle(context),
                decoration: _verificationInputDecoration(
                  context,
                  hint: 'TYPE ANSWER IN CAPITAL LETTERS',
                ),
                onChanged: (value) {
                  refresh(() {
                    edits[key] = value.trim().toUpperCase();
                    overriddenKeys.add(key);
                    confirmedZeroKeys.remove(key);
                  });
                },
              ),
              if (keyLabel != null) ...[
                const SizedBox(height: CmTheme.spaceXs),
                keyLabel,
              ],
            ],
          ),
        );
      }

      // Multiple Choice & True/False: single-line row on desktop/tablet, 2-line fallback on narrow mobile
      return Container(
        margin: const EdgeInsets.only(bottom: CmTheme.spaceXs),
        padding: const EdgeInsets.symmetric(
          horizontal: CmTheme.spaceMd,
          vertical: CmTheme.spaceSm,
        ),
        decoration: BoxDecoration(
          color: CmTheme.pageBackground(context),
          borderRadius: BorderRadius.circular(CmTheme.radiusTile),
        ),
        child: LayoutBuilder(
          builder: (context, rowConstraints) {
            final useSingleLine = rowConstraints.maxWidth >= 500;

            final leftMeta = Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(width: 34, child: questionLabel),
                if (keyLabel != null) Flexible(child: keyLabel),
              ],
            );

            final bubbles = Wrap(
              spacing: CmTheme.spaceSm,
              runSpacing: CmTheme.spaceXs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final opt in options)
                  _BubbleOptionButton(
                    label: opt,
                    selected: selectedOption == opt,
                    isCorrectKey: keyOption == opt,
                    hasAnswerKey: keyOption != null,
                    onTap: () {
                      refresh(() {
                        if (edits[key] == opt) {
                          edits[key] = 'Unanswered';
                        } else {
                          edits[key] = opt;
                        }
                        overriddenKeys.add(key);
                        confirmedZeroKeys.remove(key);
                      });
                    },
                  ),
                // Plain red notice (NOT a button) shown ONLY on Double Shade or Light Shade items.
                if (isDoubleShade || isLightShade) ...[
                  const SizedBox(width: 4),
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
                        isDoubleShade ? 'Double Shade' : 'Light Shade',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: CmTheme.dangerColor(context),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            );

            if (useSingleLine) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SizedBox(width: hasAnyAnswerKey ? 156 : 44, child: leftMeta),
                  const SizedBox(width: CmTheme.spaceMd),
                  Expanded(child: bubbles),
                  const SizedBox(width: CmTheme.spaceSm),
                  confidencePill,
                ],
              );
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: leftMeta),
                    const SizedBox(width: CmTheme.spaceSm),
                    confidencePill,
                  ],
                ),
                const SizedBox(height: CmTheme.spaceSm),
                bubbles,
              ],
            );
          },
        ),
      );
    }

    final answers = section.answers.toList();
    if (isMc || isTf) {
      answers.sort((a, b) => a.questionNumber.compareTo(b.questionNumber));
    }

    return _verificationCard(
      context,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              spacing: CmTheme.spaceMd,
              runSpacing: CmTheme.spaceSm,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _verificationIcon(
                      context,
                      _sectionIcon(section.sectionType),
                    ),
                    const SizedBox(width: CmTheme.spaceSm),
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            section.sectionName,
                            style: CmTheme.cardTitleStyle(context),
                          ),
                          Text(
                            _displaySectionType(section.sectionType),
                            style: CmTheme.partDetailStyle(context),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                _verificationBadge(context, '${section.questionCount} items'),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: CmTheme.spaceMd),
            child: Divider(height: 1, color: CmTheme.hairline(context)),
          ),
          if (answers.isNotEmpty)
            LayoutBuilder(
              builder: (context, constraints) {
                const gap = CmTheme.spaceMd;
                // Keep each bubble column wide enough for a single-line row.
                const minColumnWidth = 520.0;
                final columnCount = options.isEmpty || answers.length <= 6
                    ? 1
                    : ((constraints.maxWidth + gap) / (minColumnWidth + gap))
                          .floor()
                          .clamp(1, 2);
                final rowsPerColumn = answers.length ~/ columnCount;
                final extraRows = answers.length % columnCount;

                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var column = 0; column < columnCount; column++) ...[
                      if (column > 0) const SizedBox(width: gap),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final answer
                                in answers
                                    .skip(
                                      column * rowsPerColumn +
                                          math.min(column, extraRows),
                                    )
                                    .take(
                                      rowsPerColumn +
                                          (column < extraRows ? 1 : 0),
                                    ))
                              buildAnswerRow(answer),
                          ],
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildItemConfidencePill(
    BuildContext context, {
    required bool isHighConfidence,
    required bool isLowConfidence,
    required bool wasOverridden,
    required int confPct,
    required String currentVal,
  }) {
    if (isLowConfidence || isHighConfidence) {
      return _buildConfidencePill(
        context,
        isConfident: !isLowConfidence,
        confidentText: wasOverridden ? 'Verified' : '$confPct% Confident',
        warningText: 'Needs Review',
      );
    }
    return _verificationBadge(
      context,
      currentVal.isEmpty || currentVal == 'Unanswered'
          ? 'Unanswered'
          : currentVal,
    );
  }

  Widget _buildFieldLabelWithConfidence(
    BuildContext context, {
    required String label,
    required bool isConfident,
    required String confidentText,
    required String warningText,
  }) {
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        spacing: CmTheme.spaceSm,
        runSpacing: CmTheme.spaceXs,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(label, style: CmTheme.partTitleStyle(context)),
          _buildConfidencePill(
            context,
            isConfident: isConfident,
            confidentText: confidentText,
            warningText: warningText,
          ),
        ],
      ),
    );
  }

  Widget _buildConfidencePill(
    BuildContext context, {
    required bool isConfident,
    required String confidentText,
    required String warningText,
  }) {
    return _verificationBadge(
      context,
      isConfident ? confidentText : warningText,
      icon: isConfident ? Icons.check_circle : Icons.warning_amber_rounded,
      fill: isConfident
          ? CmTheme.successSoftFill(context)
          : CmTheme.verificationWarningFill(context),
      ink: isConfident
          ? CmTheme.successPillInk(context)
          : CmTheme.verificationWarningInk(context),
    );
  }

  Widget _verificationBadge(
    BuildContext context,
    String text, {
    IconData? icon,
    Color? fill,
    Color? ink,
    bool outlined = false,
  }) {
    final foreground = ink ?? CmTheme.mutedInk(context);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: CmTheme.spaceSm,
        vertical: CmTheme.spaceXs,
      ),
      decoration: BoxDecoration(
        color: fill ?? CmTheme.fieldFill(context),
        borderRadius: BorderRadius.circular(CmTheme.radiusPill),
        border: outlined ? Border.all(color: CmTheme.hairline(context)) : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: foreground),
            const SizedBox(width: CmTheme.spaceXs),
          ],
          Flexible(
            child: Text(
              text,
              style: CmTheme.metaChipStyle(context).copyWith(color: foreground),
            ),
          ),
        ],
      ),
    );
  }

  InputDecoration _verificationInputDecoration(
    BuildContext context, {
    required String hint,
    IconData? prefixIcon,
    bool readOnly = false,
  }) {
    final ink = CmTheme.mutedInk(context);
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(CmTheme.radiusField),
      borderSide: BorderSide(color: CmTheme.hairline(context)),
    );
    return InputDecoration(
      hintText: hint,
      hintMaxLines: 1,
      hintStyle: CmTheme.bodyMutedStyle(context),
      prefixIcon: prefixIcon == null
          ? null
          : Icon(prefixIcon, size: 18, color: ink),
      prefixIconConstraints: const BoxConstraints(
        minWidth: 40,
        minHeight: kMinInteractiveDimension,
      ),
      suffixIcon: readOnly
          ? Icon(Icons.lock_outline, size: 16, color: ink)
          : null,
      suffixIconConstraints: const BoxConstraints(
        minWidth: 40,
        minHeight: kMinInteractiveDimension,
      ),
      isDense: true,
      filled: true,
      fillColor: readOnly
          ? CmTheme.fieldFill(context)
          : CmTheme.pageBackground(context),
      constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: CmTheme.spaceMd,
        vertical: CmTheme.spaceMd,
      ),
      border: border,
      enabledBorder: border,
      disabledBorder: border,
      focusedBorder: border.copyWith(
        borderSide: BorderSide(color: CmTheme.brandColor(context), width: 1.5),
      ),
    );
  }

  String _formatNum(num v) {
    if (v == v.roundToDouble()) return v.toInt().toString();
    return v.toStringAsFixed(2);
  }

  String _displaySectionType(String type) {
    switch (type) {
      case 'multiple_choice':
        return 'Multiple Choice • Bubbles A–D';
      case 'true_false':
        return 'True or False • Bubbles T / F';
      case 'identification':
        return 'Identification • CAPITAL LETTERS';
      default:
        return type;
    }
  }

  IconData _sectionIcon(String type) {
    switch (type) {
      case 'multiple_choice':
        return Icons.radio_button_checked;
      case 'true_false':
        return Icons.check_circle_outline;
      case 'identification':
        return Icons.edit_note;
      default:
        return Icons.article_outlined;
    }
  }

  // ------------------------------------------------------------
  // CHOOSE ANOTHER IMAGE
  // ------------------------------------------------------------

  _ScanPhase get _readyForNextSheet =>
      widget.cameraAvailable ? _ScanPhase.ready : _ScanPhase.uploadReady;

  void _chooseAnother({_ScanPhase next = _ScanPhase.ready}) {
    setState(() {
      _phase = next;
      _imageBytes = null;
      _processedImageBytes = null;
      _detectedMarkers = null;
      _omrResult = null;
      _identificationOcrNotice = null;
      _scoringResult = null;
      _answersVerified = false;
      _fileName = null;
      _cameFromCamera = false;
      _scanError = null;
      _qrMatchedStudent = null;
      _verificationDraft = null;
    });
  }

  void _startScan() {
    if (!_canStartAction) return;
    if (widget.cameraAvailable) {
      _runScannerAction(_openCameraCapture);
    } else {
      setState(() => _phase = _ScanPhase.uploadReady);
      _showInlineCard();
    }
  }

  Widget _buildInlineContent() {
    final scannerCard = widget.scannerCardBuilder!;
    final Widget content;
    if (_imageBytes != null) {
      if (widget.useWideStatusLayout &&
          (_isProcessing || _phase == _ScanPhase.verificationCancelled)) {
        return scannerCard(
          _buildAutomaticProcessingState(insideScannerCard: true),
        );
      }
      content = _buildAutomaticProcessingState();
    } else if (_phase == _ScanPhase.uploadReady) {
      content = _buildEmptyUploadState();
    } else {
      content = widget.entryBuilder!(
        _canStartAction ? _startScan : null,
        _canStartAction ? () => _runScannerAction(_pickImage) : null,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [scannerCard(null), const SizedBox(height: 6), content],
    );
  }

  // ------------------------------------------------------------
  // BUILD
  // ------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Refresh context-free styles on theme changes.
    if (widget.isInline) {
      return PopScope(
        canPop: !_isRunningAction && _phase == _ScanPhase.ready,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && !_isRunningAction) _chooseAnother();
        },
        child: _buildInlineContent(),
      );
    }

    return Scaffold(
      backgroundColor: CmTheme.pageBackground(context),
      appBar: AppBar(
        automaticallyImplyLeading: !widget.autoProcessOnStart,
        backgroundColor: CmTheme.cardSurface(context),
        foregroundColor: CmTheme.primaryInk(context),
        elevation: 0,
        surfaceTintColor: CmTheme.transparent,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Answer Sheet Scanner',
              style: TextStyle(
                color: CmTheme.primaryInk(context),
                fontWeight: FontWeight.w700,
                fontSize: 17,
              ),
            ),
            if (_examTitle().isNotEmpty)
              Text(
                _examTitle(),
                style: TextStyle(
                  color: CmTheme.mutedInk(context),
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
          ],
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: CmTheme.hairline(context)),
        ),
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1000),
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: _buildContent(),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildContent() {
    if (_imageBytes == null) {
      return _buildEmptyUploadState();
    }

    if (widget.autoProcessOnStart) {
      return _buildAutomaticProcessingState();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Selected File Header Card
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: CmTheme.activeSurface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: CmTheme.activeLine),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: CmTheme.activeInk.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.image_outlined,
                      color: CmTheme.activeInk,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Selected Answer Sheet',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: CmTheme.activeInk,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _fileName ?? 'Answer Sheet Image',
                          style: TextStyle(
                            fontSize: 13,
                            color: CmTheme.activeMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_detectedMarkers != null && _detectedMarkers!.length == 4)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: CmTheme.emeraldSuccess.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.check_circle,
                            size: 15,
                            color: CmTheme.activeInk,
                          ),
                          SizedBox(width: 5),
                          Text(
                            '4 Corner Markers Registered',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: CmTheme.activeInk,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              _buildImagePreviewWithOverlay(
                _processedImageBytes ?? _imageBytes!,
                showMarkerOverlay:
                    _detectedMarkers != null &&
                    _processedImageBytes == null &&
                    _sourceImageWidth != null &&
                    _sourceImageHeight != null,
              ),
            ],
          ),
        ),

        const SizedBox(height: 20),

        if (_isProcessing || _isSavingScore) _buildProcessingCard(),

        if (_processedImageBytes != null && !_isProcessing) ...[
          _buildProcessedResult(),
          const SizedBox(height: 20),
        ],

        _buildActionButtons(),
      ],
    );
  }

  // ------------------------------------------------------------
  // DESKTOP / FALLBACK FILE UPLOAD ZONE
  // ------------------------------------------------------------

  Widget _buildEmptyUploadState() {
    final canUseCamera = widget.isInline
        ? widget.cameraAvailable
        : !kIsWeb && MediaQuery.sizeOf(context).width < 1024;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: widget.isInline ? 20 : 28,
        vertical: widget.isInline ? 14 : 48,
      ),
      decoration: BoxDecoration(
        color: CmTheme.activeSurface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: CmTheme.activeLine, width: 1.5),
        boxShadow: [
          BoxShadow(
            color: CmTheme.scanCardShadow,
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: widget.isInline ? 44 : 76,
            height: widget.isInline ? 44 : 76,
            decoration: BoxDecoration(
              color: CmTheme.activeInk.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Icon(
              Icons.upload_file_outlined,
              size: widget.isInline ? 26 : 38,
              color: CmTheme.activeInk,
            ),
          ),
          SizedBox(height: widget.isInline ? 6 : 20),
          Text(
            'Upload an Answer Sheet Image',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: CmTheme.activeInk,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Select a JPG, JPEG, or PNG answer sheet scan. CheckMate will automatically detect the four corner registration markers, align perspective, and read bubble answers.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              color: CmTheme.activeMuted,
              height: 1.45,
            ),
          ),
          SizedBox(height: widget.isInline ? 10 : 28),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            alignment: WrapAlignment.center,
            children: [
              FilledButton.icon(
                onPressed: _canStartAction
                    ? () => _runScannerAction(_pickImage)
                    : null,
                style: FilledButton.styleFrom(
                  backgroundColor: CmTheme.navy,
                  foregroundColor: CmTheme.surfaceWhite,
                  padding: EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: widget.isInline ? 10 : 16,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                icon: const Icon(Icons.upload_outlined),
                label: const Text(
                  'Choose Answer Sheet Image',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                ),
              ),
              if (canUseCamera)
                OutlinedButton.icon(
                  onPressed: _canStartAction
                      ? () => _runScannerAction(_openCameraCapture)
                      : null,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: CmTheme.activeInk,
                    side: BorderSide(color: CmTheme.activeInk, width: 1.2),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 16,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: const Icon(Icons.camera_alt_outlined),
                  label: const Text(
                    'Use Camera Viewfinder',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14.5,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildImagePreviewWithOverlay(
    Uint8List bytes, {
    bool showMarkerOverlay = false,
  }) {
    return Container(
      width: double.infinity,
      height: 460,
      decoration: BoxDecoration(
        color: CmTheme.activePage,
        border: Border.all(color: CmTheme.activeLine),
        borderRadius: BorderRadius.circular(14),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Stack(
          fit: StackFit.expand,
          children: [
            InteractiveViewer(
              minScale: 1.0,
              maxScale: 4.0,
              child: Image.memory(
                bytes,
                fit: BoxFit.contain,
                width: double.infinity,
                height: double.infinity,
              ),
            ),
            if (showMarkerOverlay && _detectedMarkers != null)
              IgnorePointer(
                child: CustomPaint(
                  painter: _MarkerCoordinatesOverlayPainter(
                    markers: _detectedMarkers!,
                    imageWidth: (_sourceImageWidth ?? 1500).toDouble(),
                    imageHeight: (_sourceImageHeight ?? 2129).toDouble(),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildProcessingCard() {
    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: CmTheme.activeSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: CmTheme.activeLine),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              color: CmTheme.activeInk,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              _isSavingScore
                  ? 'Saving verified student score to My Subjects scorebook...'
                  : 'Detecting registration markers, correcting perspective, and analyzing OMR bubbles...',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: CmTheme.activeInk,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAutomaticProcessingState({bool insideScannerCard = false}) {
    final progress = _isProcessing || _isSavingScore;
    final (title, message, icon, iconColor) = switch (_phase) {
      _ScanPhase.processingFailed => (
        'Processing Failed',
        'Check the answer sheet image and try again.',
        Icons.error_outline,
        CmTheme.redDanger,
      ),
      _ScanPhase.recordingFailed => (
        'Unable to Record Score',
        _scanError ?? 'Retry verification to submit the score again.',
        Icons.error_outline,
        CmTheme.redDanger,
      ),
      _ScanPhase.verificationCancelled => (
        'Answer Verification Cancelled',
        'Your detected answers are still available. '
            'You can retry verification or select another answer sheet.',
        Icons.edit_note,
        CmTheme.activeInk,
      ),
      _ScanPhase.verifying => (
        'Verify Detected Answers',
        'Review the answers and student details before recording the score.',
        Icons.edit_note,
        CmTheme.activeInk,
      ),
      _ScanPhase.saving => (
        'Saving verified student score...',
        'Please wait while CheckMate saves the score to My Subjects.',
        Icons.check_circle_outline,
        CmTheme.activeInk,
      ),
      _ScanPhase.recorded => (
        'Sheet Scored',
        'Saved to My Subjects.',
        Icons.check_circle_outline,
        CmTheme.emeraldSuccess,
      ),
      _ => (
        switch (_phase) {
          _ScanPhase.aligning =>
            'Aligning answer sheet and detecting corner markers...',
          _ScanPhase.detecting =>
            'Detecting marked answers and reading identification responses...',
          _ => 'Preparing answer sheet...',
        },
        'Please wait while CheckMate processes your answer sheet.',
        Icons.document_scanner_outlined,
        CmTheme.activeInk,
      ),
    };
    final canRecoverVerification =
        _phase == _ScanPhase.verificationCancelled ||
        _phase == _ScanPhase.recordingFailed;

    final fileName = _fileName?.trim();
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (progress)
          SizedBox.square(
            dimension: insideScannerCard ? 30 : 48,
            child: CircularProgressIndicator(
              strokeWidth: insideScannerCard ? 3 : 4,
              color: CmTheme.activeInk,
              backgroundColor: insideScannerCard ? CmTheme.activeLine : null,
            ),
          )
        else if (!insideScannerCard)
          Icon(icon, size: 48, color: iconColor),
        if (progress || !insideScannerCard)
          SizedBox(height: insideScannerCard ? 8 : (widget.isInline ? 10 : 20)),
        Text(
          title,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: insideScannerCard ? 16 : 20,
            fontWeight: FontWeight.w700,
            color: CmTheme.activeInk,
          ),
        ),
        SizedBox(height: insideScannerCard ? 4 : 8),
        Text(
          message,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: insideScannerCard ? 12 : 14,
            color: CmTheme.activeMuted,
            height: insideScannerCard ? 1.35 : 1.5,
          ),
        ),
        if (progress) ...[
          SizedBox(height: insideScannerCard ? 8 : 16),
          if (insideScannerCard)
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 330),
              child: LinearProgressIndicator(
                minHeight: 4,
                borderRadius: BorderRadius.all(Radius.circular(4)),
                color: CmTheme.activeInk,
                backgroundColor: CmTheme.activeLine,
              ),
            )
          else
            LinearProgressIndicator(
              color: CmTheme.activeInk,
              backgroundColor: CmTheme.activeLine,
            ),
          if (insideScannerCard && fileName != null && fileName.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              fileName,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: CmTheme.activeMuted),
            ),
          ],
        ],
        if (_phase == _ScanPhase.processingFailed ||
            canRecoverVerification) ...[
          SizedBox(height: insideScannerCard ? 6 : 12),
          _buildProcessingActions(
            canRecoverVerification: canRecoverVerification,
            insideScannerCard: insideScannerCard,
          ),
        ],
      ],
    );
    if (insideScannerCard) return content;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Container(
          width: double.infinity,
          padding: EdgeInsets.all(widget.isInline ? 16 : 32),
          decoration: BoxDecoration(
            color: CmTheme.activeSurface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: CmTheme.activeLine),
          ),
          child: content,
        ),
      ),
    );
  }

  Widget _buildProcessingActions({
    required bool canRecoverVerification,
    required bool insideScannerCard,
  }) {
    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
    );
    const buttonPadding = EdgeInsets.symmetric(horizontal: 10, vertical: 6);
    const buttonText = TextStyle(fontSize: 13, fontWeight: FontWeight.w700);

    final retry = FilledButton.icon(
      style: insideScannerCard
          ? FilledButton.styleFrom(
              backgroundColor: CmTheme.navy,
              foregroundColor: CmTheme.surfaceWhite,
              minimumSize: const Size(0, 36),
              padding: buttonPadding,
              shape: buttonShape,
            )
          : null,
      onPressed: !_canStartAction
          ? null
          : canRecoverVerification
          ? () => _runScannerAction(() => _verifyDetectedAnswers(_omrResult!))
          : () => _runScannerAction(_retryProcessing),
      icon: Icon(
        !canRecoverVerification && _cameFromCamera
            ? Icons.camera_alt
            : Icons.refresh,
        size: insideScannerCard ? 16 : null,
      ),
      label: Text(
        canRecoverVerification
            ? 'Retry Verification'
            : _cameFromCamera
            ? 'Retake Answer Sheet'
            : 'Retry Processing',
        textAlign: insideScannerCard ? TextAlign.center : null,
        style: insideScannerCard ? buttonText : null,
      ),
    );
    final chooseImage = OutlinedButton.icon(
      style: insideScannerCard
          ? OutlinedButton.styleFrom(
              backgroundColor: CmTheme.activeSurface,
              foregroundColor: CmTheme.activeInk,
              side: BorderSide(color: CmTheme.activeLine),
              minimumSize: const Size(0, 36),
              padding: buttonPadding,
              shape: buttonShape,
            )
          : null,
      onPressed: _canStartAction ? () => _runScannerAction(_pickImage) : null,
      icon: Icon(Icons.upload_file, size: insideScannerCard ? 16 : null),
      label: Text(
        'Choose Another Image',
        textAlign: insideScannerCard ? TextAlign.center : null,
        style: insideScannerCard ? buttonText : null,
      ),
    );

    if (insideScannerCard) {
      return Row(
        children: [
          Expanded(child: retry),
          const SizedBox(width: 8),
          Expanded(child: chooseImage),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        retry,
        if (widget.isInline || !_cameFromCamera || canRecoverVerification) ...[
          const SizedBox(height: 6),
          chooseImage,
        ],
        if (widget.isInline &&
            widget.cameraAvailable &&
            (canRecoverVerification || !_cameFromCamera)) ...[
          const SizedBox(height: 6),
          OutlinedButton.icon(
            onPressed: _canStartAction
                ? () => _runScannerAction(_openCameraCapture)
                : null,
            icon: const Icon(Icons.photo_camera_outlined),
            label: const Text('Open Camera Scanner'),
          ),
        ],
      ],
    );
  }

  Future<void> _retryProcessing() async {
    if (!_cameFromCamera) {
      await _processImage();
    } else if (widget.isInline) {
      await _openCameraCapture();
    } else {
      Navigator.of(context).pop('retake');
    }
  }

  Widget _buildProcessedResult() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_detectedMarkers != null) _buildMarkerInformation(),
        if (_omrResult != null) ...[
          const SizedBox(height: 16),
          _buildOMRSummary(_omrResult!),
        ],
        if (_scoringResult != null) ...[
          const SizedBox(height: 16),
          _buildScoringSummary(_scoringResult!),
        ],
      ],
    );
  }

  Widget _buildOMRSummary(OMRProcessingResult result) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: CmTheme.activeSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: CmTheme.activeLine),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: CmTheme.emeraldSuccess.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(Icons.check_circle_outline, color: CmTheme.activeInk),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'OMR complete: ${result.answeredQuestions} of ${result.detectedQuestions} questions answered.',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: CmTheme.activeInk,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildScoringSummary(ScoringResult result) {
    final rec = _lastRecordedStudent;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: CmTheme.activeSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: CmTheme.activeLine),
      ),
      child: Row(
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: CmTheme.activeLine,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Text(
              '${result.percentage.round()}%',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: CmTheme.activeInk,
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      '${_formatNum(result.earnedPoints)} / ${_formatNum(result.totalPoints)} pts',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: CmTheme.activeInk,
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (rec != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: _lastNeedsReview
                              ? CmTheme.amberWarning.withValues(alpha: 0.18)
                              : CmTheme.emeraldSuccess.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          _lastNeedsReview
                              ? 'Saved (Needs Review)'
                              : (_lastUpdatedExisting
                                    ? 'Updated in Scorebook'
                                    : 'Saved to Scorebook'),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: CmTheme.activeInk,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${result.correctAnswers} correct • ${result.answeredQuestions} answered • ${result.totalQuestions} total',
                  style: TextStyle(fontSize: 13, color: CmTheme.activeMuted),
                ),
                if (rec != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Student: ${rec['name']} (${rec['student_number']}) • Section: ${rec['section']}',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: CmTheme.activeInk,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------
  // REGISTRATION MARKERS CARD (TOP-LEFT, TOP-RIGHT, BOTTOM-LEFT, BOTTOM-RIGHT)
  // ------------------------------------------------------------

  Widget _buildMarkerInformation() {
    final List<RegistrationPoint> markers = _detectedMarkers!;
    // Order displayed: Top-Left (0), Top-Right (1), Bottom-Left (3), Bottom-Right (2)
    final orderedIndices = markers.length == 4
        ? const [0, 1, 3, 2]
        : List<int>.generate(markers.length, (i) => i);

    // Marker physical size is 10pt on a 397pt wide sheet (~38x38 px on 1500x2129).
    final int estMarkerPx = _sourceImageWidth != null
        ? ((_sourceImageWidth! / 397.0) * 10.0).round().clamp(12, 120)
        : 38;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: CmTheme.activeSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: CmTheme.activeLine),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.crop_free, size: 19, color: CmTheme.activeInk),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Detected Corner Registration Markers',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                    color: CmTheme.activeInk,
                  ),
                ),
              ),
              Text(
                'Normalized 1500×2129 px',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: CmTheme.activeMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final idx in orderedIndices)
                Container(
                  width: 215,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: CmTheme.activePage,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: CmTheme.activeLine),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: const BoxDecoration(
                          color: CmTheme.emeraldSuccess,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _markerName(idx),
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: CmTheme.activeInk,
                              ),
                            ),
                            Text(
                              '(${markers[idx].x.toStringAsFixed(1)}, ${markers[idx].y.toStringAsFixed(1)}) • $estMarkerPx×${estMarkerPx}px',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: CmTheme.activeMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  String _markerName(int index) {
    switch (index) {
      case 0:
        return 'Top-Left';
      case 1:
        return 'Top-Right';
      case 2:
        return 'Bottom-Right';
      case 3:
        return 'Bottom-Left';
      default:
        return 'Marker ${index + 1}';
    }
  }

  // ------------------------------------------------------------
  // ACTION BUTTONS (CHOOSE ANOTHER SHEET & CONFIRM PROCESSED IMAGE)
  // ------------------------------------------------------------

  Widget _buildActionButtons() {
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        OutlinedButton.icon(
          onPressed: _canStartAction ? _chooseAnother : null,
          style: OutlinedButton.styleFrom(
            foregroundColor: CmTheme.activeInk,
            side: BorderSide(color: CmTheme.activeMuted),
            backgroundColor: CmTheme.activeSurface,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          icon: const Icon(Icons.refresh, size: 18),
          label: const Text(
            'Choose Another Sheet',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
        if (_processedImageBytes == null)
          FilledButton.icon(
            onPressed: _canStartAction
                ? () => _runScannerAction(_processImage)
                : null,
            style: FilledButton.styleFrom(
              backgroundColor: CmTheme.navy,
              foregroundColor: CmTheme.surfaceWhite,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            icon: const Icon(Icons.auto_fix_high, size: 18),
            label: const Text(
              'Process Answer Sheet',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        if (_processedImageBytes != null)
          FilledButton.icon(
            onPressed: !_canStartAction
                ? null
                : () => _runScannerAction(
                    _omrResult == null
                        ? _runOMR
                        : () => _verifyDetectedAnswers(_omrResult!),
                  ),
            style: FilledButton.styleFrom(
              backgroundColor: CmTheme.navy,
              foregroundColor: CmTheme.surfaceWhite,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            icon: Icon(
              _omrResult == null
                  ? Icons.document_scanner_outlined
                  : Icons.fact_check_outlined,
              size: 18,
            ),
            label: Text(
              _omrResult == null
                  ? 'Confirm Processed Image & Detect Answers'
                  : (_answersVerified
                        ? 'Review & Update Recorded Score'
                        : 'Verify Student Answers & Record Score'),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
      ],
    );
  }
}

// =============================================================
// INTERACTIVE BUBBLE RADIO BUTTON (FOR MULTIPLE CHOICE & TRUE/FALSE)
// =============================================================

class _BubbleOptionButton extends StatelessWidget {
  const _BubbleOptionButton({
    required this.label,
    required this.selected,
    required this.isCorrectKey,
    required this.hasAnswerKey,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool isCorrectKey;
  final bool hasAnswerKey;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    Theme.of(context); // Refresh context-free styles on theme changes.
    final surface = CmTheme.cardSurface(context);
    final neutralInk = CmTheme.primaryInk(context);
    final (fill, stroke, ink, weight, status) = switch ((
      selected,
      isCorrectKey,
      hasAnswerKey,
    )) {
      (true, true, _) => (
        CmTheme.emeraldSuccess,
        CmTheme.emeraldSuccess,
        CmTheme.verificationCorrectFillInk,
        1.5,
        'Correct selection',
      ),
      (true, false, true) => (
        CmTheme.redDanger,
        CmTheme.redDanger,
        CmTheme.verificationIncorrectFillInk,
        1.5,
        'Incorrect selection',
      ),
      (false, true, _) => (
        surface,
        CmTheme.emeraldSuccess,
        CmTheme.verificationKeyInk(context),
        3.0,
        'Answer key',
      ),
      (true, false, false) => (
        CmTheme.fieldFill(context),
        neutralInk,
        neutralInk,
        2.5,
        null,
      ),
      _ => (surface, CmTheme.hairline(context), neutralInk, 1.2, null),
    };
    final semanticLabel = switch (label) {
      'T' => 'True',
      'F' => 'False',
      _ => label,
    };

    return Semantics(
      label: semanticLabel,
      value: status,
      selected: selected,
      button: true,
      onTap: onTap,
      excludeSemantics: true,
      child: TextButton(
        onPressed: onTap,
        clipBehavior: Clip.antiAlias,
        style: TextButton.styleFrom(
          backgroundColor: fill,
          foregroundColor: ink,
          minimumSize: Size.zero,
          fixedSize: const Size.square(34),
          padding: const EdgeInsets.all(CmTheme.spaceXxs),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.compact,
          shape: const CircleBorder(),
          side: BorderSide(color: stroke, width: weight),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            style: CmTheme.verificationBubbleLetterStyle.copyWith(color: ink),
          ),
        ),
      ),
    );
  }
}

// =============================================================
// CIRCULAR ANIMATED SCORE RING PAINTER
// =============================================================

class _ScoreRingPainter extends CustomPainter {
  const _ScoreRingPainter({
    required this.progress,
    required this.trackColor,
    required this.progressColor,
  });

  final double progress;
  final Color trackColor;
  final Color progressColor;

  @override
  void paint(Canvas canvas, Size size) {
    const double strokeWidth = 12.0;
    final Offset center = Offset(size.width / 2, size.height / 2);
    final double radius = (math.min(size.width, size.height) - strokeWidth) / 2;

    final Paint trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    canvas.drawCircle(center, radius, trackPaint);

    if (progress > 0) {
      final Paint progressPaint = Paint()
        ..color = progressColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round;

      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        2 * math.pi * progress.clamp(0.0, 1.0),
        false,
        progressPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ScoreRingPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

// =============================================================
// DETECTED REGISTRATION MARKER OVERLAY PAINTER
// =============================================================

class _MarkerCoordinatesOverlayPainter extends CustomPainter {
  const _MarkerCoordinatesOverlayPainter({
    required this.markers,
    required this.imageWidth,
    required this.imageHeight,
  });

  final List<RegistrationPoint> markers;
  final double imageWidth;
  final double imageHeight;

  @override
  void paint(Canvas canvas, Size size) {
    if (markers.isEmpty || imageWidth <= 0 || imageHeight <= 0) return;

    final double scale = math.min(
      size.width / imageWidth,
      size.height / imageHeight,
    );
    final double renderedW = imageWidth * scale;
    final double renderedH = imageHeight * scale;
    final double offsetX = (size.width - renderedW) / 2;
    final double offsetY = (size.height - renderedH) / 2;

    Offset mapPoint(RegistrationPoint p) =>
        Offset(offsetX + p.x * scale, offsetY + p.y * scale);

    final mapped = markers.map(mapPoint).toList();

    if (mapped.length == 4) {
      final poly = Path()
        ..moveTo(mapped[0].dx, mapped[0].dy)
        ..lineTo(mapped[1].dx, mapped[1].dy)
        ..lineTo(mapped[2].dx, mapped[2].dy)
        ..lineTo(mapped[3].dx, mapped[3].dy)
        ..close();

      canvas.drawPath(
        poly,
        Paint()
          ..color = CmTheme.emeraldSuccess.withValues(alpha: 0.85)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
    }

    for (final pt in mapped) {
      canvas.drawCircle(
        pt,
        8,
        Paint()
          ..color = CmTheme.emeraldSuccess
          ..style = PaintingStyle.fill,
      );
      canvas.drawCircle(
        pt,
        12,
        Paint()
          ..color = CmTheme.surfaceWhite
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MarkerCoordinatesOverlayPainter oldDelegate) =>
      oldDelegate.markers != markers;
}

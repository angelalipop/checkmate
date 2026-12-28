import 'dart:convert';

import 'school_period.dart';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class ApiService {
  static String get baseUrl {
    const configuredUrl = String.fromEnvironment('API_BASE_URL');

    if (configuredUrl.isNotEmpty) {
      return configuredUrl;
    }

    if (kIsWeb) {
      return 'http://localhost:8080';
    }

    // Default Android emulator → Windows host.
    return 'http://10.0.2.2:8080';
  }

  // =========================
  // LOGIN
  // =========================

  static Future<Map<String, dynamic>> login({
    required String email,
    required String password,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/auth/login'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'email': email, 'password': password}),
    );

    final data = jsonDecode(response.body) as Map<String, dynamic>;

    if (response.statusCode != 200) {
      throw Exception(data['message'] ?? 'Login failed');
    }

    return data;
  }

  // =========================
  // CURRENT USER / SESSION
  // =========================

  static Future<Map<String, dynamic>> getCurrentUser(String token) async {
    final response = await http.get(
      Uri.parse('$baseUrl/me'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
    );

    final data = jsonDecode(response.body) as Map<String, dynamic>;

    if (response.statusCode != 200) {
      throw Exception(data['message'] ?? 'Session expired');
    }

    return data;
  }

  // =========================
  // GET SUBJECTS
  // =========================

  static Future<List<Map<String, dynamic>>> getSubjects(String token) async {
    final response = await http.get(
      Uri.parse('$baseUrl/subjects'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
    );

    final data = jsonDecode(response.body) as Map<String, dynamic>;

    if (response.statusCode != 200) {
      throw Exception(data['message'] ?? 'Failed to load subjects');
    }

    final subjects = data['subjects'];

    if (subjects is! List) {
      throw Exception('Invalid subjects data received.');
    }

    return subjects
        .map((subject) => Map<String, dynamic>.from(subject as Map))
        .toList();
  }

  // =========================
  // CREATE SUBJECT
  // =========================

  static Future<Map<String, dynamic>> createSubject({
    required String token,
    required String name,
    String? code,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/subjects'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({'name': name, 'code': code}),
    );

    final data = jsonDecode(response.body) as Map<String, dynamic>;

    if (response.statusCode != 201) {
      throw Exception(data['message'] ?? 'Failed to create subject');
    }

    final subject = data['subject'];

    if (subject is! Map) {
      throw Exception('Invalid subject data received.');
    }

    return Map<String, dynamic>.from(subject);
  }

  // =========================
  // GET CLASSES
  // =========================

  static Future<List<Map<String, dynamic>>> getClasses(String token) async {
    final response = await http.get(
      Uri.parse('$baseUrl/classes'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
    );

    final data = jsonDecode(response.body) as Map<String, dynamic>;

    if (response.statusCode != 200) {
      throw Exception(data['message'] ?? 'Failed to load classes');
    }

    final classes = data['classes'];

    if (classes is! List) {
      throw Exception('Invalid classes data received.');
    }

    return classes
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList();
  }

  // =========================
  // CREATE CLASS
  // =========================

  static Future<Map<String, dynamic>> createClass({
    required String token,
    required int subjectId,
    int? teacherId,
    required String section,
    String? schoolYear,
    String? semester,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/classes'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({
        'subject_id': subjectId,
        'teacher_id': teacherId,
        'section': section,
        'school_year': schoolYear,
        'semester': semester,
      }),
    );

    final data = jsonDecode(response.body) as Map<String, dynamic>;

    if (response.statusCode != 201) {
      throw Exception(data['message'] ?? 'Failed to create class');
    }

    final newClass = data['class'];

    if (newClass is! Map) {
      throw Exception('Invalid class data received.');
    }

    return Map<String, dynamic>.from(newClass);
  }

  // =========================
  // GET TEACHERS
  // =========================

  static Future<List<Map<String, dynamic>>> getTeachers(String token) async {
    final response = await http.get(
      Uri.parse('$baseUrl/teachers'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
    );

    final data = jsonDecode(response.body) as Map<String, dynamic>;

    if (response.statusCode != 200) {
      throw Exception(data['message'] ?? 'Failed to load teachers');
    }

    final teachers = data['teachers'];

    if (teachers is! List) {
      throw Exception('Invalid teachers data received.');
    }

    return teachers
        .map((teacher) => Map<String, dynamic>.from(teacher as Map))
        .toList();
  }

  // =========================
  // GET STUDENTS
  // =========================

  static Future<List<Map<String, dynamic>>> getStudents(
    String token, {
    int? classId,
    String? excludeSection,
  }) async {
    final queryParams = <String, String>{
      if (classId != null) 'class_id': '$classId',
      if (excludeSection != null && excludeSection.trim().isNotEmpty)
        'exclude_section': excludeSection.trim(),
    };
    final uri = Uri.parse('$baseUrl/students')
        .replace(queryParameters: queryParams.isEmpty ? null : queryParams);

    final response = await http.get(
      uri,
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
    );

    final data = jsonDecode(response.body) as Map<String, dynamic>;

    if (response.statusCode != 200) {
      throw Exception(data['message'] ?? 'Failed to load students');
    }

    final students = data['students'];

    if (students is! List) {
      throw Exception('Invalid students data received.');
    }

    return students
        .map((student) => Map<String, dynamic>.from(student as Map))
        .toList();
  }

  /// Retrieves all students assigned to [exam] across all of its assigned
  /// sections (`class_ids` / `class_id`), ordered by section, last name, and
  /// first name.
  static Future<List<Map<String, dynamic>>> getExamStudents(
    String token,
    Map<String, dynamic> exam,
  ) async {
    final embedded = exam['students'];
    if (embedded is List && embedded.isNotEmpty) {
      return embedded
          .whereType<Map>()
          .map((s) => Map<String, dynamic>.from(s))
          .toList();
    }

    final classIds = <int>{};
    final rawClassIds = exam['class_ids'];
    if (rawClassIds is List) {
      for (final item in rawClassIds) {
        final parsed = int.tryParse(item.toString());
        if (parsed != null) classIds.add(parsed);
      }
    }
    final directClassId = int.tryParse(exam['class_id']?.toString() ?? '');
    if (directClassId != null) {
      classIds.add(directClassId);
    } else if (exam['class'] is Map) {
      final nestedId = int.tryParse(
        (exam['class'] as Map)['id']?.toString() ?? '',
      );
      if (nestedId != null) classIds.add(nestedId);
    }

    if (classIds.isEmpty) {
      final examId = int.tryParse(exam['id']?.toString() ?? '');
      if (examId != null) {
        try {
          final detail = await getExamById(token, examId);
          final detailStudents = detail['students'];
          if (detailStudents is List) {
            return detailStudents
                .whereType<Map>()
                .map((s) => Map<String, dynamic>.from(s))
                .toList();
          }
        } catch (_) {
          // Fall back below.
        }
      }
      return <Map<String, dynamic>>[];
    }

    final sortedClassIds = classIds.toList()..sort();
    final combined = <Map<String, dynamic>>[];
    final seenKeys = <String>{};

    for (final cid in sortedClassIds) {
      final list = await getStudents(token, classId: cid);
      for (final student in list) {
        final sid = student['id']?.toString() ?? '';
        final snum = (student['student_number']?.toString() ?? '')
            .trim()
            .toLowerCase();
        final dedupKey = sid.isNotEmpty ? 'id:$sid' : 'c:$cid:n:$snum';
        if (seenKeys.add(dedupKey)) {
          combined.add(student);
        }
      }
    }

    combined.sort((a, b) {
      final secA = _extractSectionName(a).toLowerCase();
      final secB = _extractSectionName(b).toLowerCase();
      final cmpSec = secA.compareTo(secB);
      if (cmpSec != 0) return cmpSec;

      final lastA = (a['last_name']?.toString() ?? '').toLowerCase();
      final lastB = (b['last_name']?.toString() ?? '').toLowerCase();
      final cmpLast = lastA.compareTo(lastB);
      if (cmpLast != 0) return cmpLast;

      final firstA = (a['first_name']?.toString() ?? '').toLowerCase();
      final firstB = (b['first_name']?.toString() ?? '').toLowerCase();
      return firstA.compareTo(firstB);
    });

    return combined;
  }

  static String _extractSectionName(Map<String, dynamic> student) {
    final direct = student['section']?.toString().trim() ?? '';
    if (direct.isNotEmpty) return direct;
    final cls = student['class'];
    if (cls is Map) {
      return cls['section']?.toString().trim() ?? '';
    }
    return '';
  }

  // =========================
  // CREATE STUDENT
  // =========================

  static Future<Map<String, dynamic>> createStudent({
    required String token,
    required int classId,
    required String studentNumber,
    required String firstName,
    required String lastName,
    String? email,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/students'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({
        'class_id': classId,
        'student_number': studentNumber,
        'first_name': firstName,
        'last_name': lastName,
        'email': email,
      }),
    );

    final data = jsonDecode(response.body) as Map<String, dynamic>;

    if (response.statusCode != 201) {
      throw Exception(data['message'] ?? 'Failed to create student');
    }

    final student = data['student'];

    if (student is! Map) {
      throw Exception('Invalid student data received.');
    }

    return Map<String, dynamic>.from(student);
  }

  // =========================
  // UPDATE STUDENT (ONE-TIME EDIT) & BULK STUDENT EMAILS
  // =========================

  static Future<Map<String, dynamic>> updateStudent({
    required String token,
    required int studentId,
    String? studentNumber,
    String? firstName,
    String? lastName,
    String? email,
  }) async {
    final response = await http.put(
      Uri.parse('$baseUrl/students/$studentId'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({
        'student_number': ?studentNumber,
        'first_name': ?firstName,
        'last_name': ?lastName,
        'email': email,
      }),
    );

    final data = _decodeBody(response);

    if (response.statusCode != 200) {
      throw Exception(data['message'] ?? 'Failed to update student');
    }

    final student = data['student'];

    if (student is! Map) {
      throw Exception('Invalid student data received.');
    }

    return Map<String, dynamic>.from(student);
  }

  static Future<Map<String, dynamic>> updateStudentEmails({
    required String token,
    required String section,
    required List<Map<String, dynamic>> updates,
  }) async {
    final uri = Uri.parse('$baseUrl/student-emails');
    final headers = {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $token',
    };
    final payload = jsonEncode({'section': section, 'updates': updates});

    http.Response response = await http.put(
      uri,
      headers: headers,
      body: payload,
    );
    if (response.statusCode == 405) {
      response = await http.post(uri, headers: headers, body: payload);
    }
    if (response.statusCode == 405) {
      response = await http.patch(uri, headers: headers, body: payload);
    }

    final data = _decodeBody(response);

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(
        _extractErrorMessage(data, 'Failed to update student emails'),
      );
    }

    return data;
  }

  // =========================
  // DELETE STUDENT
  // =========================

  static Future<void> deleteStudent({
    required String token,
    required int studentId,
  }) async {
    final response = await http.delete(
      Uri.parse('$baseUrl/students/$studentId'),
      headers: {'Authorization': 'Bearer $token'},
    );

    if (response.statusCode != 200) {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      throw Exception(data['message'] ?? 'Failed to delete student');
    }
  }

  // =========================
  // GET EXAMS
  // =========================

  static Future<List<Map<String, dynamic>>> getExams(
    String token, {
    int? classId,
  }) async {
    final uri = classId == null
        ? Uri.parse('$baseUrl/exams')
        : Uri.parse('$baseUrl/exams?class_id=$classId');

    final response = await http.get(
      uri,
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
    );

    final data = jsonDecode(response.body) as Map<String, dynamic>;

    if (response.statusCode != 200) {
      throw Exception(data['message'] ?? 'Failed to load exams');
    }

    final exams = data['exams'];

    if (exams is! List) {
      throw Exception('Invalid exams data received.');
    }

    return exams.map((exam) => Map<String, dynamic>.from(exam as Map)).toList();
  }

  static Future<Map<String, dynamic>> getExamById(
    String token,
    int examId,
  ) async {
    final response = await http.get(
      Uri.parse('$baseUrl/exams/$examId'),
      headers: _authHeaders(token),
    );

    final data = _decodeBody(response);

    if (response.statusCode != 200) {
      throw Exception(data['message']?.toString() ?? 'Failed to load exam.');
    }

    final exam = data['exam'];
    if (exam is Map) {
      return Map<String, dynamic>.from(exam);
    }
    return data;
  }

  // =========================
  // CREATE EXAM
  // =========================

  static Future<Map<String, dynamic>> createExam({
    required String token,
    required int classId,
    List<int>? classIds,
    required String title,
    String? description,
    String? instructions,
    String? status,
    String? assessmentType,
    String? gradingPeriod,
    String? creationMode,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/exams'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({
        'class_id': classId,
        'class_ids': ?classIds,
        'title': title,
        'description': description,
        'instructions': instructions,
        'status': status,
        'assessment_type': ?assessmentType,
        'grading_period': ?gradingPeriod,
        'creation_mode': ?creationMode,
      }),
    );

    final data = _decodeBody(response);

    if (response.statusCode != 201) {
      throw Exception(_extractErrorMessage(data, 'Failed to create exam'));
    }

    final exam = data['exam'];

    if (exam is! Map) {
      throw Exception('Invalid exam data received.');
    }

    if (creationMode == 'answer_key' && exam['creation_mode'] != creationMode) {
      throw Exception(
        'The CheckMate API saved this as a regular draft. Rebuild and recreate '
        'the API container with the updated server code, then create a new '
        'exam from Add Answer Key and Create Answer Sheets.',
      );
    }

    return Map<String, dynamic>.from(exam);
  }

  // =========================
  // CREATE EXAM SECTION
  // =========================
  static Future<Map<String, dynamic>> createExamSection({
    required String token,
    required int examId,
    required String name,
    required String questionType,
    required int sectionOrder,
    required num defaultPoints,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/exam_sections'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({
        'exam_id': examId,
        'name': name,
        'question_type': questionType,
        'section_order': sectionOrder,
        'default_points': defaultPoints,
      }),
    );
    final decoded = jsonDecode(response.body);
    if (decoded is! Map) throw Exception('Invalid section response.');
    final data = Map<String, dynamic>.from(decoded);
    if (response.statusCode != 201) {
      throw Exception(
        data['message']?.toString() ?? 'Failed to create section.',
      );
    }
    final section = data['section'];
    if (section is! Map) throw Exception('Invalid section data received.');
    return Map<String, dynamic>.from(section);
  }

  static Future<void> deleteExamSection({
    required String token,
    required int sectionId,
  }) async {
    final response = await http.delete(
      Uri.parse('$baseUrl/exam_sections/$sectionId'),
      headers: {'Authorization': 'Bearer $token'},
    );
    if (response.statusCode != 200) {
      final data = _decodeBody(response);
      throw Exception(
        data['message']?.toString() ??
            'Failed to delete section.'
                '(HTTP ${response.statusCode}): ${response.body}',
      );
    }
  }

  static Future<void> deleteQuestion({
    required String token,
    required int questionId,
  }) async {
    final response = await http.delete(
      Uri.parse('$baseUrl/questions/$questionId'),
      headers: {'Authorization': 'Bearer $token'},
    );
    if (response.statusCode != 200) {
      final data = _decodeBody(response);
      throw Exception(
        data['message']?.toString() ?? 'Failed to delete question.',
      );
    }
  }

  // =========================
  // UPDATE EXAM / SECTION / QUESTION
  // =========================

  static Future<Map<String, dynamic>> updateExam({
    required String token,
    required int examId,
    required String title,
    int? classId,
    // Sections (class ids) the exam is given to. Omit to leave them as is.
    List<int>? classIds,
    // quiz | short_quiz | long_quiz | prelim | midterm | prefinal | final | other
    String? assessmentType,
    String? gradingPeriod,
    String? description,
    String? instructions,
    // draft | published | archived
    String? status,
  }) async {
    final response = await http.patch(
      Uri.parse('$baseUrl/exams/$examId'),
      headers: _authHeaders(token),
      body: jsonEncode({
        'class_id': ?classId,
        'class_ids': ?classIds,
        'assessment_type': ?assessmentType,
        'grading_period': ?gradingPeriod,
        'status': ?status,
        'title': title,
        'description': description,
        'instructions': instructions,
      }),
    );

    final data = _decodeBody(response);

    if (response.statusCode != 200) {
      throw Exception(_extractErrorMessage(data, 'Failed to update exam.'));
    }

    final exam = data['exam'];

    return exam is Map ? Map<String, dynamic>.from(exam) : data;
  }

  static Future<Map<String, dynamic>> updateExamSection({
    required String token,
    required int sectionId,
    required String name,
    required num defaultPoints,
    String? questionType,
  }) async {
    final response = await http.patch(
      Uri.parse('$baseUrl/exam_sections/$sectionId'),
      headers: _authHeaders(token),
      body: jsonEncode({
        'name': name,
        'default_points': defaultPoints,
        'question_type': ?questionType,
      }),
    );

    final data = _decodeBody(response);

    if (response.statusCode != 200) {
      throw Exception(
        data['message']?.toString() ?? 'Failed to update section.',
      );
    }

    final section = data['section'];

    return section is Map ? Map<String, dynamic>.from(section) : data;
  }

  static Future<Map<String, dynamic>> updateQuestion({
    required String token,
    required int questionId,
    required String questionText,
    required num points,
    dynamic choices,
    String? correctAnswer,
    int? sectionId,
  }) async {
    final response = await http.patch(
      Uri.parse('$baseUrl/questions/$questionId'),
      headers: _authHeaders(token),
      body: jsonEncode({
        'question_text': questionText,
        'points': points,
        'choices': choices,
        'correct_answer': correctAnswer,
        'section_id': ?sectionId,
      }),
    );

    final data = _decodeBody(response);

    if (response.statusCode != 200) {
      throw Exception(
        data['message']?.toString() ?? 'Failed to update question.',
      );
    }

    final question = data['question'];

    return question is Map ? Map<String, dynamic>.from(question) : data;
  }

  // =========================
  // GET EXAM SECTIONS
  // =========================

  static Future<List<Map<String, dynamic>>> getExamSections(
    String token,
    int examId,
  ) async {
    final uri = Uri.parse('$baseUrl/exam_sections?exam_id=$examId');

    final response = await http.get(
      uri,
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
    );

    final data = jsonDecode(response.body) as Map<String, dynamic>;

    if (response.statusCode != 200) {
      throw Exception(
        data['message']?.toString() ?? 'Failed to load exam sections.',
      );
    }

    final sections = data['sections'];

    if (sections is! List) {
      throw Exception('Invalid exam sections data received.');
    }

    return sections
        .map((section) => Map<String, dynamic>.from(section as Map))
        .toList();
  }
  // =========================
  // GET QUESTIONS
  // =========================

  static Future<List<Map<String, dynamic>>> getQuestions(
    String token,
    int sectionId,
  ) async {
    final uri = Uri.parse('$baseUrl/questions?section_id=$sectionId');

    final response = await http.get(
      uri,
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
    );

    final data = jsonDecode(response.body) as Map<String, dynamic>;

    if (response.statusCode != 200) {
      throw Exception(
        data['message']?.toString() ?? 'Failed to load questions.',
      );
    }

    final questions = data['questions'];

    if (questions is! List) {
      throw Exception('Invalid questions data received.');
    }

    return questions
        .map((question) => Map<String, dynamic>.from(question as Map))
        .toList();
  }
  // =========================
  // CREATE QUESTION
  // =========================

  static Future<Map<String, dynamic>> createQuestion({
    required String token,
    required int sectionId,
    required int questionNumber,
    required String questionText,
    required num points,
    dynamic choices,
    String? correctAnswer,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/questions'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({
        'section_id': sectionId,
        'question_number': questionNumber,
        'question_text': questionText,
        'points': points,
        'choices': choices,
        'correct_answer': correctAnswer,
      }),
    );

    final data = jsonDecode(response.body) as Map<String, dynamic>;

    if (response.statusCode != 201) {
      throw Exception(
        data['message']?.toString() ?? 'Failed to create question.',
      );
    }

    final question = data['question'];

    if (question is! Map) {
      throw Exception('Invalid question data received.');
    }

    return Map<String, dynamic>.from(question);
  }

  static Future<List<Map<String, dynamic>>> getAcceptableAnswers(
    String token,
    int questionId,
  ) async {
    final uri = Uri.parse(
      '$baseUrl/acceptable_answers?question_id=$questionId',
    );

    final response = await http.get(
      uri,
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
    );

    final data = jsonDecode(response.body) as Map<String, dynamic>;

    if (response.statusCode != 200) {
      throw Exception(
        data['message']?.toString() ?? 'Failed to load acceptable answers.',
      );
    }

    final answers = data['answers'];

    if (answers is! List) {
      throw Exception('Invalid acceptable answers data received.');
    }

    return answers
        .map((answer) => Map<String, dynamic>.from(answer as Map))
        .toList();
  }

  static Future<Map<String, dynamic>> createAcceptableAnswer({
    required String token,
    required int questionId,
    required String answer,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/acceptable_answers'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({'question_id': questionId, 'answer': answer}),
    );

    final data = jsonDecode(response.body) as Map<String, dynamic>;

    if (response.statusCode != 201) {
      throw Exception(
        data['message']?.toString() ?? 'Failed to add acceptable answer.',
      );
    }

    final answerData = data['answer'];

    if (answerData is! Map) {
      throw Exception('Invalid acceptable answer data received.');
    }

    return Map<String, dynamic>.from(answerData);
  }

  // =========================
  // TEACHER MANAGEMENT (ADMIN ONLY)
  // =========================

  static Map<String, String> _authHeaders(String token) => {
    'Content-Type': 'application/json',
    'Authorization': 'Bearer $token',
  };

  /// Decodes a JSON object body, tolerating empty / non-JSON responses.
  static Map<String, dynamic> _decodeBody(http.Response response) {
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
    } catch (_) {
      // Non-JSON body; callers rely on the status code instead.
    }
    return <String, dynamic>{};
  }

  static String _extractErrorMessage(
    Map<String, dynamic> data,
    String fallback,
  ) {
    final errors = data['errors'];
    if (errors is List && errors.isNotEmpty) {
      return errors.map((e) => e.toString()).join('\n');
    }
    final msg = data['message']?.toString();
    if (msg != null && msg.trim().isNotEmpty) {
      return msg.trim();
    }
    return fallback;
  }

  static Future<String> recognizeIdentification({
    required String token,
    required List<int> imageBytes,
    required Duration timeout,
  }) async {
    final client = http.Client();
    final http.Response response;
    try {
      response = await client
          .post(
            Uri.parse('$baseUrl/ocr/identification'),
            headers: _authHeaders(token),
            body: jsonEncode({'image_base64': base64Encode(imageBytes)}),
          )
          .timeout(timeout);
    } finally {
      client.close();
    }
    final data = _decodeBody(response);

    if (response.statusCode != 200) {
      throw Exception(data['error'] ?? 'Identification OCR failed.');
    }
    debugPrint(
      '[CheckMate][OCR] Server response (${response.statusCode}): ${response.body}',
    );

    final text = data['recognized_text'];
    if (text is! String) {
      throw const FormatException('Invalid Identification OCR response.');
    }
    return text.trim();
  }

  /// Retrieves a list of all teacher departments.
  static Future<List<String>> getTeacherDepartments(String token) async {
    final response = await http.get(
      Uri.parse('$baseUrl/teacher_departments'),
      headers: _authHeaders(token),
    );

    final data = _decodeBody(response);

    if (response.statusCode != 200) {
      throw Exception(
        data['message']?.toString() ?? 'Failed to load teacher departments',
      );
    }

    final departments = data['departments'];

    if (departments is! List) {
      return <String>[];
    }

    return departments.map((item) => item.toString()).toList();
  }

  static Future<Map<String, dynamic>> createTeacher({
    bool bulkInvite = false,
    required String token,
    required String firstName,
    String middleName = '',
    required String lastName,
    required String department,
    required String stiEmail,
    required String stiBranch,
    List<Map<String, dynamic>> assignments = const [],
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/teachers'),
      headers: _authHeaders(token),
      body: jsonEncode({
        if (bulkInvite) 'bulk_invite': true,
        'first_name': firstName,
        'middle_name': middleName,
        'last_name': lastName,
        'department': department,
        'sti_email': stiEmail,
        'sti_branch': stiBranch,
        'assignments': assignments,
      }),
    );

    final data = _decodeBody(response);

    if (response.statusCode != 201) {
      throw Exception(
        data['message']?.toString() ?? 'Failed to create teacher',
      );
    }

    final teacher = data['teacher'];

    return teacher is Map ? Map<String, dynamic>.from(teacher) : data;
  }

  static Future<bool> resendTeacherInvite({
    required String token,
    required int id,
    required String email,
  }) async {
    final response = await http
        .post(
          Uri.parse('$baseUrl/teachers/$id/invite'),
          headers: _authHeaders(token),
          body: jsonEncode({'email': email}),
        )
        .timeout(const Duration(seconds: 30));
    return response.statusCode == 200 &&
        _decodeBody(response)['submitted'] == true;
  }

  static Future<Map<String, dynamic>> updateTeacher({
    required String token,
    required int teacherId,
    required String firstName,
    String middleName = '',
    required String lastName,
    required String department,
    required String stiEmail,
    required String stiBranch,
    required String expectedName,
    required String expectedEmail,
    bool? isActive,
    List<Map<String, dynamic>>? assignments,
  }) async {
    final response = await http.put(
      Uri.parse('$baseUrl/teachers/$teacherId'),
      headers: _authHeaders(token),
      body: jsonEncode({
        'first_name': firstName,
        'middle_name': middleName,
        'last_name': lastName,
        'department': department,
        'sti_email': stiEmail,
        'sti_branch': stiBranch,
        'expected_email': expectedEmail,
        'expected_name': expectedName,
        'is_active': ?isActive,
        'assignments': ?assignments,
      }),
    );

    final data = _decodeBody(response);

    if (response.statusCode != 200) {
      throw Exception(
        data['message']?.toString() ?? 'Failed to update teacher',
      );
    }

    final teacher = data['teacher'];

    return teacher is Map ? Map<String, dynamic>.from(teacher) : data;
  }

  static Future<Map<String, dynamic>> setTeacherAssignments({
    required String token,
    required int teacherId,
    required List<Map<String, dynamic>> assignments,
  }) async {
    final response = await http.put(
      Uri.parse('$baseUrl/teachers/$teacherId/assignments'),
      headers: _authHeaders(token),
      body: jsonEncode({'assignments': assignments}),
    );

    final data = _decodeBody(response);

    if (response.statusCode != 200) {
      throw Exception(
        data['message']?.toString() ?? 'Failed to update assignments',
      );
    }

    final teacher = data['teacher'];

    return teacher is Map ? Map<String, dynamic>.from(teacher) : data;
  }

  static Future<List<Map<String, dynamic>>> getTeachingOptions(
    String token,
    int subjectId,
  ) async {
    final response = await http.get(
      Uri.parse('$baseUrl/teaching-options?subject_id=$subjectId'),
      headers: _authHeaders(token),
    );

    final data = _decodeBody(response);

    if (response.statusCode != 200) {
      throw Exception(data['message']?.toString() ?? 'Failed to load sections');
    }

    final sections = data['sections'];

    if (sections is! List) {
      return [];
    }

    return sections.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  static Future<List<Map<String, dynamic>>> getProgramTeachingOptions(
    String token, {
    required int academicSubjectId,
    required int programId,
    int? yearLevel,
    int? term,
    String? schoolYear,
  }) async {
    schoolYear ??= SchoolPeriod.year;
    term ??= SchoolPeriod.term;
    final response = await http.get(
      Uri.parse(
        '$baseUrl/teaching-options'
        '?academic_subject_id=$academicSubjectId&program_id=$programId'
        '${yearLevel != null ? '&year_level=$yearLevel' : ''}'
        '&term=$term'
        '${schoolYear != null ? '&school_year=${Uri.encodeQueryComponent(schoolYear)}' : ''}',
      ),
      headers: _authHeaders(token),
    );

    final data = _decodeBody(response);

    if (response.statusCode != 200) {
      throw Exception(data['message']?.toString() ?? 'Failed to load sections');
    }

    final sections = data['sections'];

    if (sections is! List) {
      return [];
    }

    return sections.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  static Future<List<Map<String, dynamic>>> getProgramSubjects(
    String token,
    int programId,
  ) async {
    final response = await http.get(
      Uri.parse('$baseUrl/teaching-options/subjects').replace(
        queryParameters: {
          'program_id': '$programId',
          if (SchoolPeriod.year != null) 'school_year': SchoolPeriod.year!,
          'semester': '${SchoolPeriod.forProgram(false)}',
          'shs_term': '${SchoolPeriod.forProgram(true)}',
        },
      ),
      headers: _authHeaders(token),
    );

    final data = _decodeBody(response);

    if (response.statusCode != 200) {
      throw Exception(data['message']?.toString() ?? 'Failed to load subjects');
    }

    final subjects = data['subjects'];

    if (subjects is! List) {
      return [];
    }

    return subjects.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  static Future<void> resetTeacherPassword({
    required String token,
    required int teacherId,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/teachers/$teacherId/reset-password'),
      headers: _authHeaders(token),
    );

    final data = _decodeBody(response);

    if (response.statusCode != 200) {
      throw Exception(
        data['message']?.toString() ?? 'Failed to send the setup link',
      );
    }
  }

  static Future<Map<String, dynamic>> setTeacherActive({
    required String token,
    required int teacherId,
    required bool active,
  }) async {
    final response = await http.patch(
      Uri.parse('$baseUrl/teachers/$teacherId/active'),
      headers: _authHeaders(token),
      body: jsonEncode({'is_active': active}),
    );

    final data = _decodeBody(response);

    if (response.statusCode != 200) {
      throw Exception(
        data['message']?.toString() ??
            (active ? 'Failed to enable account' : 'Failed to disable account'),
      );
    }

    final teacher = data['teacher'];

    return teacher is Map ? Map<String, dynamic>.from(teacher) : data;
  }

  static Future<void> deleteTeacher({
    required String token,
    required int teacherId,
  }) async {
    final response = await http.delete(
      Uri.parse('$baseUrl/teachers/$teacherId'),
      headers: _authHeaders(token),
    );

    if (response.statusCode != 200 && response.statusCode != 204) {
      final data = _decodeBody(response);

      throw Exception(
        data['message']?.toString() ?? 'Failed to delete teacher',
      );
    }
  }

  // =========================
  // CHANGE PASSWORD (own account)
  // =========================

  static Future<void> changePassword({
    required String token,
    required String currentPassword,
    required String newPassword,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/auth/change-password'),
      headers: _authHeaders(token),
      body: jsonEncode({
        'current_password': currentPassword,
        'new_password': newPassword,
      }),
    );

    final data = _decodeBody(response);

    if (response.statusCode != 200) {
      throw Exception(
        data['message']?.toString() ?? 'Failed to change password',
      );
    }
  }
}

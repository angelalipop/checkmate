import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'api_service.dart';
import 'auth_storage.dart';
import 'school_period.dart';

typedef CalendarData = Map<String, dynamic>;
typedef CalendarRequest = Future<CalendarData> Function(
  String method,
  CalendarData fields,
);

Future<CalendarData> _request(String method, CalendarData fields) async {
  final token = await AuthStorage.getToken();
  if (token == null || token.isEmpty) {
    throw Exception('Sign in again to view the calendar.');
  }
  final uri = Uri.parse('${ApiService.baseUrl}/admin-calendar');
  final get = method == 'GET';
  final req = http.Request(
    method,
    get
        ? uri.replace(
            queryParameters: {
              for (final x in fields.entries) x.key: x.value.toString(),
            },
          )
        : uri,
  );
  req.headers.addAll({
    'Authorization': 'Bearer $token',
    'Content-Type': 'application/json',
  });
  if (!get) req.body = jsonEncode(fields);
  try {
    final response = await req
        .send()
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 30));
    final data = jsonDecode(utf8.decode(response.bodyBytes)) as CalendarData;
    if (response.statusCode != 200 || data['status'] != 'ok') {
      throw Exception(data['message'] ?? 'Unable to access the calendar.');
    }
    return data;
  } on TimeoutException {
    throw Exception('The server took too long. Refresh before trying again.');
  } on FormatException {
    throw Exception(
      'Check that the calendar update is installed on the server.',
    );
  } on http.ClientException {
    throw Exception(
      'Cannot reach the CheckMate server. Check your connection.',
    );
  }
}

String calendarMessage(Object e) =>
    e.toString().replaceFirst('Exception: ', '');

class CalendarController extends ChangeNotifier {
  CalendarController({this.request = _request});
  final CalendarRequest request;
  CalendarData? data;
  bool busy = false;
  String? error;
  int _serial = 0;
  bool _chosen = false;
  String? get year => data?['year'];
  int get term => data?['term'] ?? 1;
  String get today => data!['today'];
  CalendarData? get dates => SchoolPeriod.dates(year);
  String get level => data?['level'] ?? 'college';
  bool get shs => level == 'shs';
  int get count => shs ? 3 : 2;
  bool scheduled(int i) => SchoolPeriod.scheduled(year, shs, i);
  String get lockDate => dates![SchoolPeriod.field(shs, 'start', 1)];
  String date(String key) => dates![SchoolPeriod.field(shs, key, term)];
  List<CalendarData> items(String key) =>
      (data![key] as List).cast<CalendarData>();
  String get phase {
    if (today.compareTo(date('open')) < 0) return 'Planning';
    if (today.compareTo(date('close')) <= 0) return 'Enrollment open';
    if (today.compareTo(date('start')) < 0) return 'Final setup';
    if (today.compareTo(date('end')) <= 0) return 'In session';
    return 'Completed';
  }

  Future<void> refresh({
    String? selectYear,
    int? selectTerm,
    String? selectLevel,
    bool silent = false,
  }) async {
    final id = ++_serial;
    if (!silent) {
      busy = true;
      error = null;
      notifyListeners();
    }
    try {
      final info = await request('GET', {
        'level': selectLevel ?? level,
        if (selectYear != null || (_chosen && year != null))
          'year': selectYear ?? year,
        if (selectTerm != null ||
            (_chosen && selectYear == null && selectLevel == null))
          'term': selectTerm ?? term,
      });
      if (id != _serial) return;
      if (selectYear != null || selectTerm != null || selectLevel != null) {
        _chosen = true;
      }
      SchoolPeriod.accept(info);
      data = info;
      error = null;
    } catch (e) {
      if (id == _serial) error = calendarMessage(e);
    } finally {
      if (id == _serial) {
        busy = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _serial++;
    super.dispose();
  }
}

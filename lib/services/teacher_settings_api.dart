import 'dart:convert';

import 'package:http/http.dart' as http;

import 'api_service.dart';
import 'auth_storage.dart';

class InvalidTeacherName implements Exception {}

class RecoveryError implements Exception {
  const RecoveryError(this.message);
  final String message;
}

class TeacherSettingsApi {
  const TeacherSettingsApi();
  static Future<String> _token() async {
    final token = await AuthStorage.getToken();
    if (token == null || token.isEmpty) throw StateError('Please sign in.');
    return token;
  }

  Future<Map<String, String>> profile([Map<String, String>? changes]) async {
    final token = await _token();
    final uri = Uri.parse('${ApiService.baseUrl}/teacher-profile');
    final headers = {
      'Authorization': 'Bearer $token',
      'Accept': 'application/json',
    };
    final response =
        await (changes == null
                ? http.get(uri, headers: headers)
                : http.put(
                    uri,
                    headers: {...headers, 'Content-Type': 'application/json'},
                    body: jsonEncode(changes),
                  ))
            .timeout(const Duration(seconds: 20));
    if (response.statusCode == 400 && changes != null) {
      throw InvalidTeacherName();
    }
    if (response.statusCode != 200) throw StateError('Profile unavailable.');
    final data = jsonDecode(utf8.decode(response.bodyBytes));
    if (data is! Map ||
        data['name'] is! String ||
        (data['name'] as String).trim().isEmpty) {
      throw const FormatException('Invalid profile');
    }
    return Map<String, String>.from(data);
  }

  Future<void> requestCode(String email) =>
      _recover({'action': 'send', 'email': email});

  Future<void> resetPassword(String email, String code, String next) =>
      _recover({
        'action': 'reset',
        'email': email,
        'code': code,
        'new_password': next,
      });

  Future<void> _recover(Map<String, String> values) async {
    final response = await http
        .post(
          Uri.parse('${ApiService.baseUrl}/auth/teacher_recovery'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(values),
        )
        .timeout(const Duration(seconds: 20));
    final data = jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode != 200 ||
        data is! Map ||
        data['message'] is! String) {
      throw RecoveryError(
        data is Map && data['message'] is String
            ? data['message'] as String
            : 'Recovery unavailable. Try again later.',
      );
    }
  }

  Future<void> changePassword(String current, String next) async {
    await ApiService.changePassword(
      token: await _token(),
      currentPassword: current,
      newPassword: next,
    );
  }
}

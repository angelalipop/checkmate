import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform, HandshakeException, SocketException;
import 'package:http/http.dart' as http;

/// Provider failures never contain credentials, addresses or message bodies.
class MailFailure implements Exception {
  const MailFailure(this.status) : _detail = null;
  const MailFailure._unknown(this._detail) : status = null;
  final String? _detail;
  final int? status;
  bool get rejected =>
      status != null &&
      status! >= 400 &&
      status! < 500 &&
      status != 408 &&
      status != 409;
  String get reason => status == null
      ? (_detail == null
            ? 'Delivery unconfirmed'
            : 'Delivery unconfirmed ($_detail)')
      : 'Resend HTTP $status';
}

class ResendService {
  static final shared = ResendService(Platform.environment);

  ResendService(Map<String, String> settings)
    : _key = settings['RESEND_API_KEY']?.trim() ?? '',
      sender = settings['CHECKMATE_MAIL_FROM']?.trim() ?? '';

  final String _key;
  final String sender;
  bool get configured => _key.isNotEmpty && sender.isNotEmpty;
  static final _id = RegExp(r'^[a-zA-Z0-9-]{1,128}$');

  http.Request _request(String verb, String path) =>
      http.Request(verb, Uri.https('api.resend.com', path))
        ..followRedirects = false
        ..headers['Authorization'] = 'Bearer $_key';

  // A send-only key may not read delivery history. Never infer failure from that.
  Future<String> deliveryStatus(String message, {http.Client? client}) async {
    if (!configured || !_id.hasMatch(message)) return 'unconfirmed';
    final transport = client ?? http.Client();
    try {
      final res = await transport
          .send(_request('GET', '/emails/$message'))
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return 'unconfirmed';
      final data = jsonDecode(utf8.decode(res.bodyBytes));
      return switch (data['last_event']) {
        'bounced' ||
        'failed' ||
        'suppressed' ||
        'canceled' ||
        'complained' => 'failed',
        'delivered' || 'opened' || 'clicked' => 'delivered',
        'delivery_delayed' => 'delayed',
        'sent' || 'queued' => 'submitted',
        _ => 'unconfirmed',
      };
    } catch (_) {
      return 'unconfirmed';
    } finally {
      if (client == null) transport.close();
    }
  }

  /// One recipient per request. The caller owns an injected test client.
  Future<String> send({
    required String to,
    required String subject,
    required String text,
    String? html,
    String? idempotencyKey,
    http.Client? client,
  }) async {
    if (!configured || to.trim().isEmpty) {
      throw const MailFailure(400);
    }
    final transport = client ?? http.Client();
    try {
      final request = _request('POST', '/emails')
        ..headers.addAll({
          'Content-Type': 'application/json; charset=utf-8',
          if (idempotencyKey != null) 'Idempotency-Key': idempotencyKey,
        })
        ..bodyBytes = utf8.encode(
          jsonEncode({
            'from': sender,
            'to': [to],
            'subject': subject.replaceAll(RegExp(r'[\r\n]+'), ' '),
            'text': text,
            if (html != null) 'html': html,
          }),
        );
      final response = await transport
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 12));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw MailFailure(response.statusCode);
      }
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      final id = data is Map ? data['id'] : null;
      if (id is! String || !_id.hasMatch(id)) {
        throw const MailFailure._unknown('missing message ID');
      }
      return id;
    } on MailFailure {
      rethrow;
    } on TimeoutException {
      throw const MailFailure._unknown('timeout');
    } on HandshakeException {
      throw const MailFailure._unknown('TLS');
    } on SocketException {
      throw const MailFailure._unknown('connection');
    } on http.ClientException {
      throw const MailFailure._unknown('transport');
    } on FormatException {
      throw const MailFailure._unknown('invalid response');
    } catch (_) {
      throw const MailFailure(null);
    } finally {
      if (client == null) transport.close();
    }
  }
}

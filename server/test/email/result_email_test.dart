import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:server/email/resend_service.dart';
import 'package:server/email/result_email_service.dart';
import 'package:test/test.dart';

void main() {
  const preview = {
    'scope': 'student',
    'action': 'preview',
    'assessment_id': 7,
    'student_id': 3,
  };
  test('explicit scope, assessment and confirmation are required', () {
    expect(ResultRequest.parse(preview).studentId, 3);
    expect(
      ResultRequest.parse({
        'scope': 'section',
        'action': 'preview',
        'assessment_id': 7,
      }).studentId,
      isNull,
    );
    for (final body in [
      {'exam_id': 7},
      {...preview, 'exam_id': 7},
      {...preview, 'action': 'send'},
      {...preview, 'scope': 'section'},
      {...preview, 'student_id': null},
      {...preview, 'email': 'elsewhere@example.invalid'},
      {...preview, 'action': 'send', 'preview_id': 'invalid'},
    ]) {
      expect(
        () => ResultRequest.parse(body),
        throwsA(isA<ResultEmailException>()),
      );
    }
  });
  final mail = ResendService({
    'RESEND_API_KEY': ' sample ',
    'CHECKMATE_MAIL_FROM': 'sender@example.invalid',
    'RESEND_FROM_EMAIL': 'stale@example.invalid',
  });
  test('the legacy student override is ignored', () {
    expect(mail.sender, 'sender@example.invalid');
    expect(
      ResendService({
        'RESEND_API_KEY': 'sample',
        'RESEND_FROM_EMAIL': 'old@example.invalid',
      }).configured,
      isFalse,
    );
  });
  test('reading status uses the same key and handles limited access', () async {
    for (final status in [200, 401, 403]) {
      final state = await mail.deliveryStatus(
        'id-23',
        client: MockClient((request) async {
          expect(request.headers['authorization'], 'Bearer sample');
          expect(request.url.toString(), 'https://api.resend.com/emails/id-23');
          expect(request.method, 'GET');
          return http.Response('{"last_event":"delivered"}', status);
        }),
      );
      expect(state, status == 200 ? 'delivered' : 'unconfirmed');
    }
  });
  Future<String> send(http.Client client) => mail.send(
    to: 'target@example.invalid',
    subject: 'Report',
    text: 'Sample',
    idempotencyKey: 'test/7/3',
    client: client,
  );
  test('sends one private message and requires a provider ID', () async {
    final id = await send(
      MockClient((request) async {
        final data = jsonDecode(utf8.decode(request.bodyBytes)) as Map;
        expect(request.headers['authorization'], 'Bearer sample');
        expect(data['from'], 'sender@example.invalid');
        expect(data['to'], ['target@example.invalid']);
        expect(data.containsKey('cc') || data.containsKey('bcc'), isFalse);
        expect(request.headers['idempotency-key'], 'test/7/3');
        return http.Response('{"id":"id-123"}', 200);
      }),
    );
    expect(id, 'id-123');
  });
  test('transport failure details never contain sensitive data', () async {
    await expectLater(
      send(MockClient((_) async => throw http.ClientException('private'))),
      throwsA(
        isA<MailFailure>()
            .having(
              (e) => e.reason,
              'safe detail',
              'Delivery unconfirmed (transport)',
            )
            .having((e) => e.rejected, 'rejected', false),
      ),
    );
  });
  test('uncertain delivery is distinct from definite rejection', () async {
    for (final status in [200, 401, 403, 408, 409, 422, 429, 500]) {
      await expectLater(
        send(MockClient((req) async => http.Response('{}', status))),
        throwsA(
          isA<MailFailure>().having(
            (e) => e.rejected,
            'rejected',
            [401, 403, 422, 429].contains(status),
          ),
        ),
      );
    }
  });
}

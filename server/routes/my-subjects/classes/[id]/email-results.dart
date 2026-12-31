import 'package:dart_frog/dart_frog.dart';

import 'package:server/auth/exam_access.dart';
import 'package:server/email/result_email_service.dart';

Future<Response> onRequest(RequestContext context, String id) async {
  if (context.request.method != HttpMethod.post) {
    return Response.json(
      statusCode: 405,
      body: {'status': 'error', 'message': 'Method not allowed.'},
    );
  }

  final actor = ExamActor.fromContext(context);

  if (actor == null) {
    return ExamAccess.deny(403, 'You are not authorized to send exam results.');
  }

  final classId = int.tryParse(id);

  if (classId == null) {
    return Response.json(
      statusCode: 400,
      body: {'status': 'error', 'message': 'Invalid class ID.'},
    );
  }

  final accessResponse = await ExamAccess.guardClass(context, classId);

  if (accessResponse != null) {
    return accessResponse;
  }

  try {
    final request = ResultRequest.parse(await context.request.json());

    final result = await ResultEmailService.sendExamResults(
      actorId: actor.id,
      isAdmin: actor.isAdmin,
      classId: classId,
      request: request,
    );

    return Response.json(
      headers: const {'Cache-Control': 'no-store'},
      body: {
        'status': 'success',
        'message': request.ticket == null
            ? 'Preview ready.'
            : 'Processing complete.',
        'data': result,
      },
    );
  } on ResultEmailException catch (e) {
    return Response.json(
      statusCode: e.statusCode,
      body: {'status': 'error', 'message': e.message},
    );
  } on FormatException {
    return Response.json(
      statusCode: 400,
      body: const {'message': 'Invalid email request.'},
    );
  } catch (_) {
    return Response.json(
      statusCode: 500,
      body: const {
        'message':
            'Result email unavailable. Check the mail setup and refresh the preview before retrying.',
      },
    );
  }
}

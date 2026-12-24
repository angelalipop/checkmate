import 'package:dart_frog/dart_frog.dart';
import 'package:server/auth/teacher_setup.dart';
import 'package:server/teachers/teacher_http.dart';

Future<Response> onRequest(RequestContext context, String id) async {
  final teacherId = parseId(id);

  if (teacherId == null) {
    return badRequest('Invalid teacher id');
  }

  if (context.request.method != HttpMethod.post) {
    return methodNotAllowed();
  }

  try {
    final sent = await TeacherSetup.send(teacherId);
    return Response.json(
      statusCode: sent ? 200 : 409,
      headers: {'Cache-Control': 'no-store'},
      body: sent
          ? {'status': 'ok'}
          : {
              'message':
                  'Link unavailable. Wait one minute and check account status and mail settings.',
            },
    );
  } catch (e) {
    return teacherErrorResponse(e);
  }
}

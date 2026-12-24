import 'dart:async';

import 'package:dart_frog/dart_frog.dart';
import 'package:server/auth/bulk_invite.dart';
import 'package:server/auth/teacher_setup.dart';
import 'package:server/teachers/teacher_http.dart';
import 'package:server/teachers/teacher_service.dart';

Future<Response> onRequest(RequestContext context) async {
  try {
    switch (context.request.method) {
      case HttpMethod.get:
        unawaited(BulkInvite.checkNext());
        final teachers = await TeacherService.getAll();

        return Response.json(
          body: {'status': 'ok', 'teachers': teachers},
        );

      case HttpMethod.post:
        final body = await context.request.json();

        if (body is! Map) {
          return badRequest('Invalid request body');
        }

        final teacher = await TeacherService.create(
          firstName: body['first_name']?.toString() ?? '',
          middleName: body['middle_name']?.toString() ?? '',
          lastName: body['last_name']?.toString() ?? '',
          department: body['department']?.toString() ?? '',
          stiEmail: body['sti_email'] is String
              ? body['sti_email'] as String
              : '',
          stiBranch: body['sti_branch'] is String
              ? body['sti_branch'] as String
              : '',
          assignments:
              TeacherService.parseAssignments(body['assignments']) ?? [],
        );

        final sent = body['bulk_invite'] == true
            ? await BulkInvite.send(
                teacher['id'] as int,
                teacher['sti_email'] as String,
              )
            : await TeacherSetup.send(teacher['id'] as int);
        return Response.json(
          statusCode: 201,
          body: {
            'status': 'ok',
            'teacher': {...teacher, 'link_sent': sent},
          },
        );

      default:
        return methodNotAllowed();
    }
  } catch (e) {
    return teacherErrorResponse(e);
  }
}

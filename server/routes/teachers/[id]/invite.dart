import 'package:dart_frog/dart_frog.dart';
import 'package:server/auth/bulk_invite.dart';
import 'package:server/teachers/teacher_http.dart';

Future<Response> onRequest(RequestContext context, String id) async {
  if(context.request.method!=HttpMethod.post)return methodNotAllowed();
  final teacherId=parseId(id);
  if(teacherId==null)return badRequest('Invalid teacher id');
  try {
    final data=await context.request.json();
    if(data is! Map || data['email'] is! String)return badRequest('Verify the recipient.');
    final sent=await BulkInvite.send(teacherId,data['email'] as String);
    return Response.json(statusCode:sent?200:409,body:{'submitted':sent});
  } catch(e){return teacherErrorResponse(e);}
}

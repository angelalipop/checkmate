import 'package:dart_frog/dart_frog.dart';
import 'package:server/academic/academic_exception.dart';
import 'package:server/academic/academic_http.dart';
import 'package:server/calendar/calendar_service.dart';

Future<Response> onRequest(RequestContext context) => academicGuard(() async {
  final actor = academicActorId(context);
  if (actor == null ||
      context.read<Map<String, dynamic>>()['role'] != 'admin') {
    throw AcademicException('Administrator access required.', statusCode: 403);
  }
  final r = context.request;
  if (r.method == HttpMethod.get) {
    final p = r.uri.queryParameters;
    final term = int.tryParse(p['term'] ?? '');
    if (p.containsKey('term') && term == null) {
      throw AcademicException('Invalid semester or term.');
    }
    return academicOk(
      await CalendarService.dashboard(
        p['year'],
        term,
        level: p['level'] ?? 'college',
      ),
    );
  }
  if (![HttpMethod.post, HttpMethod.put, HttpMethod.patch].contains(r.method)) {
    return academicMethodNotAllowed();
  }
  final data = await academicBody(context);
  if (r.method == HttpMethod.patch) {
    await CalendarService.assign(data, actor);
  } else {
    await CalendarService.dates(
      data,
      actor,
      create: r.method == HttpMethod.post,
    );
  }
  return academicOk({'saved': true});
});

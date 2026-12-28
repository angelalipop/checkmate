import 'package:dart_frog/dart_frog.dart';

/// Profile recovery has moved to the teacher sign-in screen.
Response onRequest(RequestContext context) => Response.json(
  statusCode: 410,
  headers: const {'Cache-Control': 'no-store'},
  body: const {'message': 'Use Forgot password on the sign-in screen.'},
);

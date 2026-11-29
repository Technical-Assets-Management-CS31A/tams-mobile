import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tams_mobile/core/errors/failures.dart';

import '../../helpers/login_fixtures.dart';

void main() {
  final options = RequestOptions(path: '/x');

  Failure fromType(
    DioExceptionType type, {
    int? status,
    Object? body,
    String? rawMessage,
  }) => Failure.fromDio(
    DioException(
      requestOptions: options,
      type: type,
      message: rawMessage,
      response: status == null
          ? null
          : Response(requestOptions: options, statusCode: status, data: body),
    ),
  );

  Failure fromStatus(int status, {Object? body}) =>
      fromType(DioExceptionType.badResponse, status: status, body: body);

  group('Failure.fromDio', () {
    test('timeouts map to a timeout message', () {
      for (final t in [
        DioExceptionType.connectionTimeout,
        DioExceptionType.sendTimeout,
        DioExceptionType.receiveTimeout,
        DioExceptionType.transformTimeout,
      ]) {
        expect(fromType(t).message, 'Connection timed out. Please try again.');
      }
    });

    test('connection error says the server is unreachable', () {
      expect(
        fromType(DioExceptionType.connectionError).message,
        "Can't reach the server. Check your internet connection.",
      );
    });

    test('unknown errors never show the raw Dio message', () {
      final f = fromType(
        DioExceptionType.unknown,
        rawMessage: 'SocketException: OS Error: errno = 111',
      );
      expect(f.message, 'Something went wrong. Please try again.');
    });

    test('401 means the session expired', () {
      expect(
        fromStatus(401).message,
        'Your session has expired. Please sign in again.',
      );
    });

    test('400/403/404 show the backend message (PascalCase body)', () {
      for (final status in [400, 403, 404]) {
        expect(
          fromStatus(
            status,
            body: errorResponse('Item is already borrowed.'),
          ).message,
          'Item is already borrowed.',
        );
      }
    });

    test('camelCase message is read too', () {
      expect(
        fromStatus(400, body: {'message': 'Bad input.'}).message,
        'Bad input.',
      );
    });

    test('RFC 7807 problem detail is read', () {
      expect(
        fromStatus(
          404,
          body: {'code': 'APPROVAL_NOT_FOUND', 'detail': 'Request not found.'},
        ).message,
        'Request not found.',
      );
    });

    test('errorCode reads the problem code', () {
      DioException withBody(Object? body) => DioException(
        requestOptions: options,
        type: DioExceptionType.badResponse,
        response: Response(
          requestOptions: options,
          statusCode: 409,
          data: body,
        ),
      );
      expect(
        Failure.errorCode(withBody({'code': 'APPROVAL_EXPIRED'})),
        'APPROVAL_EXPIRED',
      );
      expect(Failure.errorCode(withBody({'detail': 'x'})), isNull);
      expect(Failure.errorCode(withBody('html')), isNull);
    });

    test('400/403/404 without a message use a default', () {
      expect(
        fromStatus(400).message,
        "That didn't work. Please check and try again.",
      );
      expect(fromStatus(403).message, "You don't have permission to do that.");
      const notFound = "We couldn't find that. It may have been removed.";
      expect(fromStatus(404).message, notFound);
      expect(fromStatus(404, body: 'html page').message, notFound);
    });

    test('technical backend messages are never shown', () {
      for (final text in [
        r'The JSON value could not be converted to System.Guid. Path: $.roomId',
        'System.InvalidOperationException: Sequence contains no elements',
        'Object reference not set to an instance of an object (null).',
        '<!DOCTYPE html><html>Bad Request</html>',
      ]) {
        expect(
          fromStatus(400, body: {'detail': text}).message,
          "That didn't work. Please check and try again.",
          reason: text,
        );
      }
    });

    test('a technical detail falls back to a readable validation error', () {
      expect(
        fromStatus(
          400,
          body: {
            'detail': r'Path: $.email',
            'errors': {
              'email': ['Email is required.'],
            },
          },
        ).message,
        'Email is required.',
      );
    });

    test('5xx stays generic even if the body has details', () {
      expect(
        fromStatus(
          500,
          body: errorResponse('NullReferenceException at ...'),
        ).message,
        'TAMS is having trouble right now. Please try again in a few minutes.',
      );
    });

    test('other statuses never show the status code', () {
      expect(
        fromStatus(409).message,
        'This was changed in the meantime. Refresh and try again.',
      );
      expect(
        fromStatus(429).message,
        'Too many attempts. Please wait a moment and try again.',
      );
      expect(
        fromStatus(418).message,
        'Something went wrong. Please try again.',
      );
      expect(
        fromStatus(418, body: {'detail': 'Room is closed.'}).message,
        'Room is closed.',
      );
    });

    test('messageOf hides the text of errors that are not Failures', () {
      expect(
        Failure.messageOf(const Failure('Room is closed.')),
        'Room is closed.',
      );
      expect(
        Failure.messageOf(StateError('Bad state: no element')),
        'Something went wrong. Please try again.',
      );
    });

    test('toString returns the message', () {
      expect(const Failure('boom').toString(), 'boom');
    });
  });
}

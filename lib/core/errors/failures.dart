import 'package:dio/dio.dart';

/// An error with a message that is safe to show to the user.
class Failure implements Exception {
  final String message;
  const Failure(this.message);

  /// For a reply the app can't read (a 2xx body of the wrong shape).
  static const unexpected = Failure(
    'Something went wrong on our end. Please try again.',
  );

  /// For an error that isn't a [Failure], whose text is never shown.
  static const genericMessage = 'Something went wrong. Please try again.';

  /// The message to show for [error]: its own if it's a [Failure],
  /// otherwise [genericMessage], since other errors' text is technical.
  static String messageOf(Object? error) =>
      error is Failure ? error.message : genericMessage;

  factory Failure.fromDio(DioException e) {
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return const Failure('Connection timed out. Please try again.');
      case DioExceptionType.connectionError:
        return const Failure(
          "Can't reach the server. Check your internet connection.",
        );
      case DioExceptionType.badCertificate:
        return const Failure(
          "Couldn't connect securely. Check your connection and try again.",
        );
      case DioExceptionType.cancel:
        return const Failure('The request was cancelled.');
      case DioExceptionType.badResponse:
        return _fromStatus(e.response?.statusCode, serverMessage(e));
      case DioExceptionType.unknown:
        // Raw e.message here is technical (socket errors etc.), never show it.
        return const Failure(genericMessage);
    }
  }

  static Failure _fromStatus(int? status, String? serverMessage) {
    switch (status) {
      case 400 || 422:
        return Failure(
          serverMessage ?? "That didn't work. Please check and try again.",
        );
      case 401:
        return const Failure('Your session has expired. Please sign in again.');
      case 403:
        return Failure(
          serverMessage ?? "You don't have permission to do that.",
        );
      case 404:
        return Failure(
          serverMessage ?? "We couldn't find that. It may have been removed.",
        );
      case 408:
        return const Failure('Connection timed out. Please try again.');
      case 409:
        return Failure(
          serverMessage ??
              'This was changed in the meantime. Refresh and try again.',
        );
      case 429:
        return const Failure(
          'Too many attempts. Please wait a moment and try again.',
        );
    }
    // 5xx messages can contain internal details, so keep them generic.
    if (status != null && status >= 500) {
      return const Failure(
        'TAMS is having trouble right now. Please try again in a few minutes.',
      );
    }
    return Failure(serverMessage ?? genericMessage);
  }

  /// The human-readable message of an error body, if any: `detail` of an
  /// RFC 7807 problem (PRD 6.3), the first entry of its validation `errors`
  /// (e.g. `{"email": ["Email is required."]}`), or `message` of the older
  /// ApiResponse body. The old backend's error handler writes PascalCase
  /// (`Message`), while normal responses are camelCase, so check both.
  static String? serverMessage(DioException e) {
    final data = e.response?.data;
    if (data is! Map) return null;
    for (final message in [
      data['detail'],
      _firstValidationError(data['errors']),
      data['message'],
      data['Message'],
    ]) {
      if (message is String) {
        if (friendly(message) case final text?) return text;
      }
    }
    return null;
  }

  /// [message] if it reads as written for users, else null. ASP.NET's
  /// own model-binding errors (e.g. "The JSON value could not be converted
  /// to System.Guid. Path: \$.roomId") and exception text are not.
  static String? friendly(String? message) {
    final text = message?.trim();
    if (text == null || text.isEmpty || text.length > 240) return null;
    return _technical.hasMatch(text) ? null : text;
  }

  static final _technical = RegExp(
    r'\$\.|System\.|Microsoft\.|Exception|JSON|Path:|LineNumber|'
    r'BytePositionInLine|stack ?trace|could not be converted|'
    r'\bnull\b|\bGuid\b|\bSQL\b|<[a-z!/]',
    caseSensitive: false,
  );

  static String? _firstValidationError(Object? errors) {
    if (errors is! Map) return null;
    for (final messages in errors.values) {
      if (messages is List && messages.isNotEmpty && messages.first is String) {
        if (friendly(messages.first as String) case final m?) return m;
      }
    }
    return null;
  }

  /// The stable machine-readable `code` of a problem body (for example
  /// `APPROVAL_EXPIRED`), if any.
  static String? errorCode(DioException e) {
    final data = e.response?.data;
    final code = data is Map ? data['code'] : null;
    return code is String && code.isNotEmpty ? code : null;
  }

  @override
  String toString() => message;
}

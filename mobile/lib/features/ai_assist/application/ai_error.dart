import 'package:dio/dio.dart';

/// The problem+json `error.code` of an API failure, when present.
String? aiErrorCode(DioException error) {
  final data = error.response?.data;
  if (data is! Map) return null;
  final details = data['error'];
  if (details is Map) return details['code'] as String?;
  return data['code'] as String?;
}

/// Seconds to wait from a numeric `Retry-After` header.
int? aiRetryAfterSeconds(DioException error) =>
    int.tryParse((error.response?.headers.value('Retry-After') ?? '').trim());

/// Whether [error] never reached the API or timed out on the way.
bool isAiConnectionError(DioException error) => switch (error.type) {
  DioExceptionType.connectionError ||
  DioExceptionType.connectionTimeout ||
  DioExceptionType.receiveTimeout ||
  DioExceptionType.sendTimeout => true,
  _ => false,
};

/// Default wait when a 429 carries no usable `Retry-After`.
const int aiDefaultRetryAfterSeconds = 60;

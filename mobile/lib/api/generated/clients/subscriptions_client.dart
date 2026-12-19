// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, unused_import, invalid_annotation_target, unnecessary_import

import 'package:dio/dio.dart';
import 'package:retrofit/retrofit.dart';

import '../models/revenue_cat_webhook.dart';
import '../models/subscription_status.dart';

part 'subscriptions_client.g.dart';

@RestApi()
abstract class SubscriptionsClient {
  factory SubscriptionsClient(Dio dio, {String? baseUrl}) =
      _SubscriptionsClient;

  /// Access status (trial, pro, comp, read-only) and plan.
  ///
  /// Returns the caller's server-computed AccessSummary and the latest RevenueCat plan status. Per-user budget `subscription_reads` is 600 per hour; exhaustion answers `429 rate_limited` with `Retry-After`.
  @GET('/v1/subscription')
  Future<SubscriptionStatus> getSubscription();

  /// Pull current state from RevenueCat (post-purchase / restore).
  ///
  /// Pulls the current RevenueCat customer for the authenticated user. The body is not accepted; any body answers `400 validation_failed`. `Idempotency-Key` is required (1–128 characters) and a repeat within 24 hours returns the stored status without another RevenueCat read. A new key triggers a new read. This operation converges to RevenueCat state and never answers `409`. Per-user budget `subscription_syncs` is 30 per hour, in addition to the shared RevenueCat sync budget; either exhausted budget answers `429 rate_limited` with `Retry-After`.
  ///
  /// [idempotencyKey] - Client-generated key reused for retries of this sync within 24 hours.
  @POST('/v1/subscription/sync')
  Future<SubscriptionStatus> syncSubscription({
    @Header('Idempotency-Key') required String idempotencyKey,
  });

  /// RevenueCat webhook receiver (idempotent by event id).
  ///
  /// Authenticated by the shared bearer secret configured in RevenueCat and the required.
  /// `X-RevenueCat-Webhook-Signature` HMAC header (`t=<unix>,v1=<hex>`, at most 256.
  /// characters). The HMAC is checked in every environment except development. The request.
  /// body is limited to 64 KiB; it is a signal to re-read current RevenueCat state and is.
  /// never trusted to grant access. Duplicate event ids are accepted with no effect, and.
  /// out-of-order delivery converges to the latest RevenueCat read. Edge rate limit is 300.
  /// requests per minute per client. This endpoint has no user authentication or principal.
  ///
  /// [xRevenueCatWebhookSignature] - HMAC signature over the timestamp and raw request body.
  @POST('/v1/webhooks/revenuecat')
  Future<void> receiveRevenueCatWebhook({
    @Header('X-RevenueCat-Webhook-Signature')
    required String xRevenueCatWebhookSignature,
    @Body() required RevenueCatWebhook body,
  });
}

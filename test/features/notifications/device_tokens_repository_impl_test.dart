import 'package:flutter_test/flutter_test.dart';
import 'package:tams_mobile/core/errors/failures.dart';
import 'package:tams_mobile/features/notifications/data/device_tokens_repository_impl.dart';

import '../../helpers/route_http_adapter.dart';

void main() {
  test('register sends the token and platform', () async {
    final adapter = RouteHttpAdapter(
      (_) => ok({'id': 'd-1', 'platform': 'ANDROID', 'lastSeenAt': 'x'}),
    );

    await DeviceTokensRepositoryImpl(routeDio(adapter))
        .register('fid-1', 'ANDROID');

    final sent = adapter.to('POST', '/device-tokens').single;
    expect(sent.data, {'token': 'fid-1', 'platform': 'ANDROID'});
  });

  test('register retries once on DEVICE_TOKEN_CONFLICT', () async {
    var calls = 0;
    final adapter = RouteHttpAdapter(
      (_) => ++calls == 1 ? problem(409, 'DEVICE_TOKEN_CONFLICT') : ok(),
    );

    await DeviceTokensRepositoryImpl(routeDio(adapter))
        .register('fid-1', 'ANDROID');

    expect(adapter.to('POST', '/device-tokens'), hasLength(2));
  });

  test('register gives up after a second conflict', () async {
    final adapter = RouteHttpAdapter(
      (_) => problem(409, 'DEVICE_TOKEN_CONFLICT'),
    );

    await expectLater(
      DeviceTokensRepositoryImpl(routeDio(adapter))
          .register('fid-1', 'ANDROID'),
      throwsA(isA<Failure>()),
    );
    expect(adapter.to('POST', '/device-tokens'), hasLength(2));
  });

  test('register does not retry other errors', () async {
    final adapter = RouteHttpAdapter((_) => problem(400, 'VALIDATION_FAILED'));

    await expectLater(
      DeviceTokensRepositoryImpl(routeDio(adapter)).register('fid-1', 'IOS'),
      throwsA(isA<Failure>()),
    );
    expect(adapter.to('POST', '/device-tokens'), hasLength(1));
  });

  test('unregister sends the token', () async {
    final adapter = RouteHttpAdapter((_) => ok({'removed': true}));

    await DeviceTokensRepositoryImpl(routeDio(adapter)).unregister('fid-1');

    final sent = adapter.to('POST', '/device-tokens/unregister').single;
    expect(sent.data, {'token': 'fid-1'});
  });

  test('unregister turns a network error into a Failure', () async {
    final adapter = RouteHttpAdapter(offline);

    await expectLater(
      DeviceTokensRepositoryImpl(routeDio(adapter)).unregister('fid-1'),
      throwsA(isA<Failure>()),
    );
  });
}

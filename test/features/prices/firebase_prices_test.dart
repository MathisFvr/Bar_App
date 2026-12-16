import 'dart:convert';

import 'package:bar_app/features/prices/data/firebase_auth_service.dart';
import 'package:bar_app/features/prices/data/firestore_price_repository.dart';
import 'package:bar_app/features/prices/data/key_value_storage.dart';
import 'package:bar_app/features/prices/data/remote_price_repository.dart';
import 'package:bar_app/features/prices/domain/user_price.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('FirebaseAuthService', () {
    test('signs up anonymously, persists session, and reloads without network', () async {
      final storage = InMemoryStorage();
      var now = DateTime.utc(2026, 12, 15, 10, 0);
      var networkCalls = 0;

      final client = MockClient((request) async {
        networkCalls++;
        expect(request.url.path, '/v1/accounts:signUp');
        expect(request.url.queryParameters['key'], 'test-api-key');
        expect(jsonDecode(request.body), {'returnSecureToken': true});
        return http.Response(
          jsonEncode({
            'idToken': 'token-1',
            'refreshToken': 'refresh-1',
            'expiresIn': '3600',
            'localId': 'uid-abc',
          }),
          200,
        );
      });

      final auth = FirebaseAuthService(
        client: client,
        storage: storage,
        apiKey: 'test-api-key',
        clock: () => now,
      );

      final session = await auth.ensureSignedIn();
      expect(session.userId, 'uid-abc');
      expect(session.idToken, 'token-1');
      expect(networkCalls, 1);

      // Reloading in a fresh instance reuses the valid cached token with 0 calls.
      final reloaded = FirebaseAuthService(
        client: client,
        storage: storage,
        apiKey: 'test-api-key',
        clock: () => now.add(const Duration(minutes: 10)),
      );
      await reloaded.load();
      expect(reloaded.currentUserId, 'uid-abc');
      expect(reloaded.cachedValidIdToken, 'token-1');

      final same = await reloaded.ensureSignedIn();
      expect(same.idToken, 'token-1');
      expect(networkCalls, 1);
    });

    test('refreshes expired token keeping the same UID', () async {
      final storage = InMemoryStorage();
      var now = DateTime.utc(2026, 12, 15, 10, 0);
      final paths = <String>[];

      final client = MockClient((request) async {
        paths.add(request.url.path);
        if (request.url.path == '/v1/accounts:signUp') {
          return http.Response(
            jsonEncode({
              'idToken': 'token-1',
              'refreshToken': 'refresh-1',
              'expiresIn': '3600',
              'localId': 'uid-1',
            }),
            200,
          );
        }
        expect(request.url.path, '/v1/token');
        expect(request.bodyFields['grant_type'], 'refresh_token');
        expect(request.bodyFields['refresh_token'], 'refresh-1');
        return http.Response(
          jsonEncode({
            'id_token': 'token-2',
            'refresh_token': 'refresh-2',
            'expires_in': '3600',
            'user_id': 'uid-1',
          }),
          200,
        );
      });

      final auth = FirebaseAuthService(
        client: client,
        storage: storage,
        apiKey: 'test-key',
        clock: () => now,
      );
      await auth.ensureSignedIn();

      now = now.add(const Duration(hours: 2));
      final refreshed = await auth.ensureSignedIn();
      expect(refreshed.userId, 'uid-1');
      expect(refreshed.idToken, 'token-2');
      expect(paths, ['/v1/accounts:signUp', '/v1/token']);
    });

    test('recreates anonymous account when refresh token is revoked (HTTP 400)', () async {
      final storage = InMemoryStorage()
        ..values[FirebaseAuthService.storageKey] = jsonEncode({
          'userId': 'old-uid',
          'refreshToken': 'revoked-refresh',
        });

      final client = MockClient((request) async {
        if (request.url.path == '/v1/token') {
          return http.Response(
            jsonEncode({'error': {'message': 'TOKEN_EXPIRED'}}),
            400,
          );
        }
        return http.Response(
          jsonEncode({
            'idToken': 'fresh-token',
            'refreshToken': 'fresh-refresh',
            'expiresIn': '3600',
            'localId': 'new-uid',
          }),
          200,
        );
      });

      final auth = FirebaseAuthService(
        client: client,
        storage: storage,
        apiKey: 'test-key',
      );
      final session = await auth.ensureSignedIn();
      expect(session.userId, 'new-uid');
      expect(session.idToken, 'fresh-token');
    });

    test('reports clear error when anonymous auth is disabled', () async {
      final client = MockClient(
        (_) async => http.Response(
          jsonEncode({'error': {'message': 'ADMIN_RESTRICTED_OPERATION'}}),
          400,
        ),
      );
      final auth = FirebaseAuthService(
        client: client,
        storage: InMemoryStorage(),
        apiKey: 'test-key',
      );

      expect(
        auth.ensureSignedIn,
        throwsA(
          isA<FirebaseAuthException>().having(
            (e) => e.message,
            'message',
            contains('anonyme'),
          ),
        ),
      );
    });
  });

  group('FirestorePriceRepository', () {
    test('batches fetchForBars into chunks of 30 and parses double/integer amounts', () async {
      final chunkSizes = <int>[];
      var authCalls = 0;

      final client = MockClient((request) async {
        if (request.url.host.contains('identitytoolkit')) {
          authCalls++;
          return http.Response('{}', 500);
        }
        expect(request.url.toString(), endsWith('/documents:runQuery'));
        final payload = jsonDecode(request.body) as Map<String, dynamic>;
        final values = ((payload['structuredQuery']['where']['fieldFilter']
            ['value']['arrayValue']['values']) as List);
        chunkSizes.add(values.length);

        if (chunkSizes.length == 1) {
          return http.Response(
            jsonEncode([
              {
                'document': {
                  'name': 'projects/demo/databases/(default)/documents/prices/p1',
                  'fields': {
                    'barId': {'stringValue': 'node/0'},
                    'drink': {'stringValue': 'pint'},
                    'amount': {'doubleValue': 5.5},
                    'isHappyHour': {'booleanValue': true},
                    'recordedAt': {'timestampValue': '2026-12-15T08:00:00Z'},
                    'authorId': {'stringValue': 'uid-other'},
                  },
                },
              },
              {
                'document': {
                  'name': 'projects/demo/databases/(default)/documents/prices/p2',
                  'fields': {
                    'barId': {'stringValue': 'node/0'},
                    'drink': {'stringValue': 'half_pint'},
                    'amount': {'integerValue': '4'},
                    'isHappyHour': {'booleanValue': false},
                    'recordedAt': {'timestampValue': '2026-12-15T09:00:00Z'},
                    'authorId': {'stringValue': 'uid-me'},
                  },
                },
              },
            ]),
            200,
          );
        }
        // Empty Firestore runQuery response contains no document key.
        return http.Response(
          jsonEncode([
            {'readTime': '2026-12-15T09:05:00Z'},
          ]),
          200,
        );
      });

      final repo = FirestorePriceRepository(
        client: client,
        auth: FirebaseAuthService(
          client: client,
          storage: InMemoryStorage(),
          apiKey: 'api-key',
        ),
        projectId: 'demo',
      );

      final barIds = [for (var i = 0; i < 35; i++) 'node/$i'];
      final result = await repo.fetchForBars(barIds);

      expect(chunkSizes, [30, 5]);
      // Public read should not trigger anonymous sign-up.
      expect(authCalls, 0);
      expect(result.length, 35);
      expect(result['node/0'], hasLength(2));
      // Newest first: p2 (09:00, 4 €) before p1 (08:00, 5.50 € HH).
      expect(result['node/0']![0].id, 'p2');
      expect(result['node/0']![0].amount, 4.0);
      expect(result['node/0']![0].drink, DrinkType.halfPint);
      expect(result['node/0']![1].id, 'p1');
      expect(result['node/0']![1].amount, 5.5);
      expect(result['node/0']![1].isHappyHour, isTrue);
      expect(result['node/0']![1].isShared, isTrue);
      expect(result['node/34'], isEmpty);
    });

    test('authenticates and retries read automatically on HTTP 403', () async {
      var queryAttempts = 0;
      final client = MockClient((request) async {
        if (request.url.path == '/v1/accounts:signUp') {
          return http.Response(
            jsonEncode({
              'idToken': 'anon-token',
              'refreshToken': 'anon-refresh',
              'expiresIn': '3600',
              'localId': 'uid-reader',
            }),
            200,
          );
        }
        queryAttempts++;
        if (request.headers['Authorization'] != 'Bearer anon-token') {
          return http.Response('Permission denied', 403);
        }
        return http.Response(
          jsonEncode([
            {'readTime': '2026-12-15T09:00:00Z'},
          ]),
          200,
        );
      });

      final repo = FirestorePriceRepository(
        client: client,
        auth: FirebaseAuthService(
          client: client,
          storage: InMemoryStorage(),
          apiKey: 'api-key',
        ),
        projectId: 'demo',
      );

      final result = await repo.fetchForBars(const ['node/1']);
      expect(queryAttempts, 2);
      expect(result['node/1'], isEmpty);
    });

    test('adds and deletes a shared price with token refresh retry on 401', () async {
      var addCalls = 0;
      var deleteCalls = 0;
      final storage = InMemoryStorage()
        ..values[FirebaseAuthService.storageKey] = jsonEncode({
          'userId': 'uid-me',
          'refreshToken': 'ref-1',
          'idToken': 'stale-token',
          'expiresAt': DateTime.utc(2026, 12, 15, 12, 0).toIso8601String(),
        });

      final client = MockClient((request) async {
        if (request.url.path == '/v1/token') {
          return http.Response(
            jsonEncode({
              'id_token': 'fresh-token',
              'refresh_token': 'ref-2',
              'expires_in': '3600',
              'user_id': 'uid-me',
            }),
            200,
          );
        }
        if (request.method == 'POST' && request.url.path.endsWith('/prices')) {
          addCalls++;
          if (request.headers['Authorization'] == 'Bearer stale-token') {
            return http.Response('Unauthorized', 401);
          }
          expect(request.headers['Authorization'], 'Bearer fresh-token');
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final fields = body['fields'] as Map<String, dynamic>;
          expect(fields['barId']['stringValue'], 'node/42');
          expect(fields['drink']['stringValue'], 'pint');
          expect(fields['amount']['doubleValue'], 6.0);
          expect(fields['currency']['stringValue'], 'EUR');
          expect(fields['isHappyHour']['booleanValue'], isTrue);
          expect(fields['authorId']['stringValue'], 'uid-me');
          return http.Response(
            jsonEncode({
              'name': 'projects/demo/databases/(default)/documents/prices/doc-99',
              'fields': fields,
            }),
            200,
          );
        }
        if (request.method == 'DELETE') {
          deleteCalls++;
          expect(request.url.path, endsWith('/prices/doc-99'));
          // 404 is treated as already deleted.
          return http.Response('Not found', 404);
        }
        return http.Response('Unexpected', 500);
      });

      final repo = FirestorePriceRepository(
        client: client,
        auth: FirebaseAuthService(
          client: client,
          storage: storage,
          apiKey: 'api-key',
          clock: () => DateTime.utc(2026, 12, 15, 10, 0),
        ),
        projectId: 'demo',
      );
      await repo.init();

      final created = await repo.addPrice(
        barId: 'node/42',
        drink: DrinkType.pint,
        amount: 6.0,
        isHappyHour: true,
        recordedAt: DateTime.utc(2026, 12, 15, 10, 5),
      );
      expect(addCalls, 2);
      expect(created.id, 'doc-99');
      expect(created.currencyCode, 'EUR');
      expect(created.isShared, isTrue);
      expect(created.isHappyHour, isTrue);
      expect(created.authorId, 'uid-me');

      await repo.deletePrice('doc-99');
      expect(deleteCalls, 1);
    });

    test('publishes and parses foreign currency prices (CZK) above 500 units', () async {
      final storage = InMemoryStorage()
        ..values[FirebaseAuthService.storageKey] = jsonEncode({
          'userId': 'uid-cz',
          'refreshToken': 'ref-cz',
          'idToken': 'valid-token',
          'expiresAt': DateTime.utc(2026, 12, 16, 12, 0).toIso8601String(),
        });

      final client = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final fields = body['fields'] as Map<String, dynamic>;
        expect(fields['amount']['doubleValue'], 750.0);
        expect(fields['currency']['stringValue'], 'CZK');
        return http.Response(
          jsonEncode({
            'name': 'projects/demo/databases/(default)/documents/prices/doc-cz',
            'fields': fields,
          }),
          200,
        );
      });

      final repo = FirestorePriceRepository(
        client: client,
        auth: FirebaseAuthService(
          client: client,
          storage: storage,
          apiKey: 'api-key',
          clock: () => DateTime.utc(2026, 12, 16, 10, 0),
        ),
        projectId: 'demo',
      );
      await repo.init();

      final created = await repo.addPrice(
        barId: 'node/prague',
        drink: DrinkType.cocktail,
        amount: 750.0,
        currencyCode: 'CZK',
        isHappyHour: false,
        recordedAt: DateTime.utc(2026, 12, 16, 10, 5),
      );
      expect(created.amount, 750.0);
      expect(created.currencyCode, 'CZK');
    });

    test('falls back cleanly on HTTP 403 for EUR when legacy Firestore rules omit currency', () async {
      var attempts = 0;
      final storage = InMemoryStorage()
        ..values[FirebaseAuthService.storageKey] = jsonEncode({
          'userId': 'uid-legacy',
          'refreshToken': 'ref-legacy',
          'idToken': 'valid-token',
          'expiresAt': DateTime.utc(2026, 12, 16, 12, 0).toIso8601String(),
        });

      final client = MockClient((request) async {
        attempts++;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final fields = body['fields'] as Map<String, dynamic>;
        if (fields.containsKey('currency')) {
          return http.Response('Permission denied', 403);
        }
        return http.Response(
          jsonEncode({
            'name': 'projects/demo/databases/(default)/documents/prices/doc-old',
            'fields': fields,
          }),
          200,
        );
      });

      final repo = FirestorePriceRepository(
        client: client,
        auth: FirebaseAuthService(
          client: client,
          storage: storage,
          apiKey: 'api-key',
          clock: () => DateTime.utc(2026, 12, 16, 10, 0),
        ),
        projectId: 'demo',
      );
      await repo.init();

      final created = await repo.addPrice(
        barId: 'node/paris',
        drink: DrinkType.pint,
        amount: 6.5,
        currencyCode: 'EUR',
        isHappyHour: false,
        recordedAt: DateTime.utc(2026, 12, 16, 10, 5),
      );
      expect(attempts, 2);
      expect(created.currencyCode, 'EUR');

      // Foreign currency must NOT silently strip `currency` on 403.
      await expectLater(
        () => repo.addPrice(
          barId: 'node/prague',
          drink: DrinkType.pint,
          amount: 65,
          currencyCode: 'CZK',
          isHappyHour: false,
          recordedAt: DateTime.utc(2026, 12, 16, 10, 6),
        ),
        throwsA(isA<RemotePriceException>()),
      );
    });

    test('throws RemotePriceException on HTTP 500', () async {
      final client = MockClient((_) async => http.Response('Boom', 500));
      final repo = FirestorePriceRepository(
        client: client,
        auth: FirebaseAuthService(
          client: client,
          storage: InMemoryStorage(),
          apiKey: 'api-key',
        ),
        projectId: 'demo',
      );

      expect(
        () => repo.fetchForBars(const ['node/1']),
        throwsA(isA<RemotePriceException>()),
      );
    });
  });
}

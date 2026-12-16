import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../core/config/app_config.dart';
import '../domain/currency.dart';
import '../domain/user_price.dart';
import 'firebase_auth_service.dart';
import 'remote_price_repository.dart';

/// Dépôt de prix partagés s'appuyant sur l'API REST officielle Cloud Firestore
/// (plan gratuit Spark, aucune dépendance native requise).
class FirestorePriceRepository implements RemotePriceRepository {
  FirestorePriceRepository({
    required this._client,
    required this._auth,
    required this._projectId,
    this._databaseId = AppConfig.defaultFirebaseDatabaseId,
    this._collection = 'prices',
    this.requestTimeout = const Duration(seconds: 15),
    this._baseUrl = 'https://firestore.googleapis.com/v1',
  });

  /// Limite officielle Firestore pour l'opérateur `IN`.
  static const int maxInQuerySize = 30;

  final http.Client _client;
  final FirebaseAuthService _auth;
  final String _projectId;
  final String _databaseId;
  final String _collection;
  final Duration requestTimeout;
  final String _baseUrl;

  String get _documentsRoot =>
      '$_baseUrl/projects/$_projectId/databases/$_databaseId/documents';

  @override
  String? get currentUserId => _auth.currentUserId;

  @override
  Future<void> init() => _auth.load();

  @override
  Future<Map<String, List<UserPrice>>> fetchForBars(
    Iterable<String> barIds,
  ) async {
    final uniqueIds = <String>[];
    final seen = <String>{};
    for (final raw in barIds) {
      final id = raw.trim();
      if (id.isNotEmpty && seen.add(id)) {
        uniqueIds.add(id);
      }
    }
    if (uniqueIds.isEmpty) return const {};

    final result = <String, List<UserPrice>>{
      for (final id in uniqueIds) id: <UserPrice>[],
    };

    for (var i = 0; i < uniqueIds.length; i += maxInQuerySize) {
      final end = (i + maxInQuerySize < uniqueIds.length)
          ? i + maxInQuerySize
          : uniqueIds.length;
      final chunk = uniqueIds.sublist(i, end);
      final prices = await _queryChunk(chunk);
      for (final price in prices) {
        result[price.barId]?.add(price);
      }
    }

    for (final list in result.values) {
      list.sort((a, b) => b.recordedAt.compareTo(a.recordedAt));
    }
    return result;
  }

  Future<List<UserPrice>> _queryChunk(List<String> barIds) async {
    final uri = Uri.parse('$_documentsRoot:runQuery');
    final body = jsonEncode({
      'structuredQuery': {
        'from': [
          {'collectionId': _collection},
        ],
        'where': {
          'fieldFilter': {
            'field': {'fieldPath': 'barId'},
            'op': 'IN',
            'value': {
              'arrayValue': {
                'values': [
                  for (final id in barIds) {'stringValue': id},
                ],
              },
            },
          },
        },
        'limit': 300,
      },
    });

    // En lecture, on envoie le jeton uniquement si l'utilisateur en a déjà un
    // en cache (évite de créer des comptes anonymes pour les lectures simples).
    var token = _auth.cachedValidIdToken;
    var response = await _sendPost(uri, body, idToken: token);

    // Si les règles Firestore exigent une authentification même en lecture, ou
    // si le jeton vient d'expirer, on s'authentifie puis on réessaie une fois.
    if (response.statusCode == 401 || response.statusCode == 403) {
      try {
        final session = await _auth.ensureSignedIn(
          forceRefresh: response.statusCode == 401,
        );
        token = session.idToken;
      } on FirebaseAuthException catch (error) {
        throw RemotePriceException(error.message, statusCode: error.statusCode);
      }
      response = await _sendPost(uri, body, idToken: token);
    }

    if (response.statusCode != 200) {
      throw RemotePriceException(
        _extractError(response.body) ?? 'Lecture Firestore refusée',
        statusCode: response.statusCode,
      );
    }

    return parseQueryResponse(utf8.decode(response.bodyBytes));
  }

  @override
  Future<UserPrice> addPrice({
    required String barId,
    required DrinkType drink,
    required double amount,
    String currencyCode = AppCurrency.defaultCode,
    required bool isHappyHour,
    required DateTime recordedAt,
  }) async {
    final normalizedCurrency = AppCurrency.fromCode(currencyCode).code;
    FirebaseAuthSession session;
    try {
      session = await _auth.ensureSignedIn();
    } on FirebaseAuthException catch (error) {
      throw RemotePriceException(error.message, statusCode: error.statusCode);
    }

    final uri = Uri.parse('$_documentsRoot/$_collection');
    String buildBody(String uid, {bool includeCurrency = true}) => jsonEncode({
          'fields': {
            'barId': {'stringValue': barId},
            'drink': {'stringValue': drink.storageKey},
            'amount': {'doubleValue': amount},
            if (includeCurrency)
              'currency': {'stringValue': normalizedCurrency},
            'isHappyHour': {'booleanValue': isHappyHour},
            'recordedAt': {
              'timestampValue': recordedAt.toUtc().toIso8601String(),
            },
            'authorId': {'stringValue': uid},
          },
        });

    var response = await _sendPost(
      uri,
      buildBody(session.userId),
      idToken: session.idToken,
    );

    if (response.statusCode == 401) {
      try {
        session = await _auth.ensureSignedIn(forceRefresh: true);
      } on FirebaseAuthException catch (error) {
        throw RemotePriceException(error.message, statusCode: error.statusCode);
      }
      response = await _sendPost(
        uri,
        buildBody(session.userId),
        idToken: session.idToken,
      );
    }

    // Compatibilité descendante : si la base Firestore utilise encore les
    // anciennes règles sans champ `currency`, on retente sans ce champ pour
    // les prix en EUR (jamais pour une devise étrangère afin d'éviter toute
    // confusion de devise).
    if (response.statusCode == 403 &&
        normalizedCurrency == AppCurrency.eur.code) {
      response = await _sendPost(
        uri,
        buildBody(session.userId, includeCurrency: false),
        idToken: session.idToken,
      );
    }

    if (response.statusCode != 200) {
      throw RemotePriceException(
        _extractError(response.body) ?? 'Publication Firestore refusée',
        statusCode: response.statusCode,
      );
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const RemotePriceException('Réponse Firestore invalide');
    }
    final parsed = parseDocument(decoded);
    if (parsed == null) {
      throw const RemotePriceException('Document Firestore créé illisible');
    }
    return parsed;
  }

  @override
  Future<void> deletePrice(String priceId) async {
    FirebaseAuthSession session;
    try {
      session = await _auth.ensureSignedIn();
    } on FirebaseAuthException catch (error) {
      throw RemotePriceException(error.message, statusCode: error.statusCode);
    }

    final uri = Uri.parse(
      '$_documentsRoot/$_collection/${Uri.encodeComponent(priceId)}',
    );
    var response = await _sendDelete(uri, idToken: session.idToken);

    if (response.statusCode == 401) {
      try {
        session = await _auth.ensureSignedIn(forceRefresh: true);
      } on FirebaseAuthException catch (error) {
        throw RemotePriceException(error.message, statusCode: error.statusCode);
      }
      response = await _sendDelete(uri, idToken: session.idToken);
    }

    if (response.statusCode == 200 ||
        response.statusCode == 204 ||
        response.statusCode == 404) {
      return;
    }

    throw RemotePriceException(
      _extractError(response.body) ?? 'Suppression Firestore refusée',
      statusCode: response.statusCode,
    );
  }

  Future<http.Response> _sendPost(
    Uri uri,
    String body, {
    String? idToken,
  }) async {
    try {
      return await _client
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              if (idToken != null && idToken.isNotEmpty)
                'Authorization': 'Bearer $idToken',
            },
            body: body,
          )
          .timeout(requestTimeout);
    } on TimeoutException {
      throw const RemotePriceException('Délai dépassé (Firestore)');
    } catch (error) {
      throw RemotePriceException('Erreur réseau Firestore : $error');
    }
  }

  Future<http.Response> _sendDelete(Uri uri, {String? idToken}) async {
    try {
      return await _client
          .delete(
            uri,
            headers: {
              'Accept': 'application/json',
              if (idToken != null && idToken.isNotEmpty)
                'Authorization': 'Bearer $idToken',
            },
          )
          .timeout(requestTimeout);
    } on TimeoutException {
      throw const RemotePriceException('Délai dépassé (Firestore)');
    } catch (error) {
      throw RemotePriceException('Erreur réseau Firestore : $error');
    }
  }

  /// Analyse la réponse JSON de `:runQuery`.
  static List<UserPrice> parseQueryResponse(String body) {
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      throw const RemotePriceException('Réponse Firestore invalide');
    }
    if (decoded is! List) {
      throw const RemotePriceException('Réponse Firestore inattendue');
    }

    final prices = <UserPrice>[];
    for (final item in decoded) {
      if (item is! Map) continue;
      final doc = item['document'];
      if (doc == null) continue;
      final parsed = parseDocument(doc);
      if (parsed != null) prices.add(parsed);
    }
    return prices;
  }

  /// Convertit un document REST Firestore en [UserPrice].
  static UserPrice? parseDocument(Object? raw) {
    if (raw is! Map) return null;
    final name = raw['name'];
    final fields = raw['fields'];
    if (name is! String || name.isEmpty || fields is! Map) return null;

    final docId = name.split('/').last.trim();
    if (docId.isEmpty) return null;

    final barId = _stringField(fields['barId']);
    final drinkKey = _stringField(fields['drink']);
    final amount = _doubleField(fields['amount']);
    final currencyCode =
        AppCurrency.normalizeCode(_stringField(fields['currency'])) ??
            AppCurrency.defaultCode;
    final currency = AppCurrency.fromCode(currencyCode);
    final recordedAt = _timestampField(fields['recordedAt']);
    final isHappyHour = _boolField(fields['isHappyHour']) ?? false;
    final authorId = _stringField(fields['authorId']);

    if (barId == null ||
        barId.isEmpty ||
        amount == null ||
        amount <= 0 ||
        amount > currency.maxPriceAmount ||
        recordedAt == null) {
      return null;
    }

    return UserPrice(
      id: docId,
      barId: barId,
      drink: DrinkType.fromStorage(drinkKey),
      amount: amount,
      currencyCode: currency.code,
      recordedAt: recordedAt,
      isHappyHour: isHappyHour,
      authorId: authorId,
      isShared: true,
      pendingSync: false,
    );
  }

  static String? _stringField(Object? raw) {
    if (raw is! Map) return null;
    final value = raw['stringValue'];
    return value is String ? value : null;
  }

  static bool? _boolField(Object? raw) {
    if (raw is! Map) return null;
    final value = raw['booleanValue'];
    return value is bool ? value : null;
  }

  static double? _doubleField(Object? raw) {
    if (raw is! Map) return null;
    final doubleVal = raw['doubleValue'];
    if (doubleVal is num) return doubleVal.toDouble();
    final intVal = raw['integerValue'];
    if (intVal is num) return intVal.toDouble();
    if (intVal is String) return double.tryParse(intVal);
    return null;
  }

  static DateTime? _timestampField(Object? raw) {
    if (raw is! Map) return null;
    final value = raw['timestampValue'] ?? raw['stringValue'];
    if (value is! String) return null;
    return DateTime.tryParse(value)?.toLocal();
  }

  static String? _extractError(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) {
        final error = decoded['error'];
        if (error is Map && error['message'] is String) {
          return error['message'] as String;
        }
      } else if (decoded is List && decoded.isNotEmpty) {
        final first = decoded.first;
        if (first is Map && first['error'] is Map) {
          final msg = (first['error'] as Map)['message'];
          if (msg is String) return msg;
        }
      }
    } on FormatException {
      return null;
    }
    return null;
  }
}

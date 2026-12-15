import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'key_value_storage.dart';

/// Session Firebase Authentication anonyme persistée localement.
class FirebaseAuthSession {
  const FirebaseAuthSession({
    required this.userId,
    required this.refreshToken,
    this.idToken,
    this.expiresAt,
  });

  final String userId;
  final String refreshToken;
  final String? idToken;
  final DateTime? expiresAt;

  bool hasValidTokenAt(DateTime now) {
    final token = idToken;
    final expiry = expiresAt;
    if (token == null || token.isEmpty || expiry == null) return false;
    return now.isBefore(expiry.subtract(const Duration(seconds: 60)));
  }

  Map<String, Object?> toJson() => {
        'userId': userId,
        'refreshToken': refreshToken,
        if (idToken != null) 'idToken': idToken,
        if (expiresAt != null) 'expiresAt': expiresAt!.toUtc().toIso8601String(),
      };

  static FirebaseAuthSession? fromJson(Object? json) {
    if (json is! Map) return null;
    final userId = json['userId'];
    final refreshToken = json['refreshToken'];
    if (userId is! String ||
        userId.isEmpty ||
        refreshToken is! String ||
        refreshToken.isEmpty) {
      return null;
    }
    final rawToken = json['idToken'];
    final rawExpiry = json['expiresAt'];
    return FirebaseAuthSession(
      userId: userId,
      refreshToken: refreshToken,
      idToken: rawToken is String && rawToken.isNotEmpty ? rawToken : null,
      expiresAt:
          rawExpiry is String ? DateTime.tryParse(rawExpiry)?.toUtc() : null,
    );
  }
}

class FirebaseAuthException implements Exception {
  const FirebaseAuthException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => statusCode == null
      ? 'FirebaseAuthException: $message'
      : 'FirebaseAuthException(HTTP $statusCode): $message';
}

/// Client léger d'authentification anonyme Firebase via l'API REST officielle.
///
/// Permet d'attribuer un UID stable à l'appareil (persisté dans
/// [KeyValueStorage]) sans ajouter de SDK natif lourd, afin que les règles de
/// sécurité Firestore autorisent chaque utilisateur à supprimer uniquement ses
/// propres relevés de prix.
class FirebaseAuthService {
  FirebaseAuthService({
    required this._client,
    required this._storage,
    required this._apiKey,
    this._clock = DateTime.now,
    this.requestTimeout = const Duration(seconds: 15),
    this._identityToolkitBaseUrl = 'https://identitytoolkit.googleapis.com',
    this._secureTokenBaseUrl = 'https://securetoken.googleapis.com',
  });

  static const String storageKey = 'firebase_auth_session_v1';

  final http.Client _client;
  final KeyValueStorage _storage;
  final String _apiKey;
  final DateTime Function() _clock;
  final Duration requestTimeout;
  final String _identityToolkitBaseUrl;
  final String _secureTokenBaseUrl;

  FirebaseAuthSession? _session;
  Future<FirebaseAuthSession>? _inFlight;
  bool _loaded = false;

  String? get currentUserId => _session?.userId;

  /// Jeton d'accès en cache encore valide (ne déclenche aucun appel réseau).
  String? get cachedValidIdToken {
    final session = _session;
    if (session == null) return null;
    return session.hasValidTokenAt(_clock().toUtc()) ? session.idToken : null;
  }

  /// Charge la session sauvegardée depuis le stockage local.
  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    String? raw;
    try {
      raw = await _storage.read(storageKey);
    } catch (error) {
      debugPrint('Lecture de la session Firebase impossible : $error');
    }
    if (raw == null || raw.isEmpty) return;
    try {
      _session = FirebaseAuthSession.fromJson(jsonDecode(raw));
    } on FormatException catch (error) {
      debugPrint('Session Firebase locale illisible, ignorée : $error');
    }
  }

  /// Garantit une session anonyme authentifiée avec un jeton valide.
  Future<FirebaseAuthSession> ensureSignedIn({bool forceRefresh = false}) async {
    await load();
    final now = _clock().toUtc();
    final current = _session;
    if (!forceRefresh && current != null && current.hasValidTokenAt(now)) {
      return current;
    }

    final pending = _inFlight;
    if (pending != null && !forceRefresh) return pending;

    final task = _authenticate(forceRefresh: forceRefresh);
    _inFlight = task;
    try {
      return await task;
    } finally {
      if (identical(_inFlight, task)) _inFlight = null;
    }
  }

  Future<FirebaseAuthSession> _authenticate({required bool forceRefresh}) async {
    final current = _session;
    if (current != null) {
      final refreshed = await _refreshToken(current.refreshToken);
      if (refreshed != null) {
        _session = refreshed;
        await _persistSession(refreshed);
        return refreshed;
      }
      // Le refresh token est définitivement invalide : on repart d'un compte
      // anonyme neuf.
      _session = null;
      await _persistSession(null);
    }

    final created = await _signUpAnonymously();
    _session = created;
    await _persistSession(created);
    return created;
  }

  Future<FirebaseAuthSession?> _refreshToken(String refreshToken) async {
    final uri = Uri.parse('$_secureTokenBaseUrl/v1/token')
        .replace(queryParameters: {'key': _apiKey});
    final http.Response response;
    try {
      response = await _client
          .post(
            uri,
            headers: const {'Accept': 'application/json'},
            body: {
              'grant_type': 'refresh_token',
              'refresh_token': refreshToken,
            },
          )
          .timeout(requestTimeout);
    } on TimeoutException {
      throw const FirebaseAuthException('Délai dépassé (rafraîchissement auth)');
    } catch (error) {
      throw FirebaseAuthException('Erreur réseau auth : $error');
    }

    if (response.statusCode == 400) {
      // Refresh token expiré, révoqué ou projet changé : recréation autorisée.
      return null;
    }
    if (response.statusCode != 200) {
      throw FirebaseAuthException(
        _extractErrorMessage(response.body) ?? 'Rafraîchissement refusé',
        statusCode: response.statusCode,
      );
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const FirebaseAuthException('Réponse auth invalide');
    }
    if (decoded is! Map) {
      throw const FirebaseAuthException('Réponse auth invalide');
    }

    final idToken = decoded['id_token'];
    final nextRefresh = decoded['refresh_token'];
    final userId = decoded['user_id'];
    final expiresIn = _parseExpiresIn(decoded['expires_in']);
    if (idToken is! String ||
        idToken.isEmpty ||
        nextRefresh is! String ||
        nextRefresh.isEmpty ||
        userId is! String ||
        userId.isEmpty) {
      throw const FirebaseAuthException('Réponse de rafraîchissement incomplète');
    }

    return FirebaseAuthSession(
      userId: userId,
      refreshToken: nextRefresh,
      idToken: idToken,
      expiresAt: _clock().toUtc().add(Duration(seconds: expiresIn)),
    );
  }

  Future<FirebaseAuthSession> _signUpAnonymously() async {
    final uri = Uri.parse('$_identityToolkitBaseUrl/v1/accounts:signUp')
        .replace(queryParameters: {'key': _apiKey});
    final http.Response response;
    try {
      response = await _client
          .post(
            uri,
            headers: const {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: '{"returnSecureToken":true}',
          )
          .timeout(requestTimeout);
    } on TimeoutException {
      throw const FirebaseAuthException('Délai dépassé (connexion anonyme)');
    } catch (error) {
      throw FirebaseAuthException('Erreur réseau auth : $error');
    }

    if (response.statusCode != 200) {
      final apiError = _extractErrorMessage(response.body);
      if (apiError == 'ADMIN_RESTRICTED_OPERATION' ||
          apiError == 'OPERATION_NOT_ALLOWED') {
        throw FirebaseAuthException(
          'Authentification anonyme désactivée dans Firebase Console.',
          statusCode: response.statusCode,
        );
      }
      throw FirebaseAuthException(
        apiError ?? 'Connexion anonyme refusée',
        statusCode: response.statusCode,
      );
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const FirebaseAuthException('Réponse auth invalide');
    }
    if (decoded is! Map) {
      throw const FirebaseAuthException('Réponse auth invalide');
    }

    final idToken = decoded['idToken'];
    final refreshToken = decoded['refreshToken'];
    final userId = decoded['localId'];
    final expiresIn = _parseExpiresIn(decoded['expiresIn']);
    if (idToken is! String ||
        idToken.isEmpty ||
        refreshToken is! String ||
        refreshToken.isEmpty ||
        userId is! String ||
        userId.isEmpty) {
      throw const FirebaseAuthException('Réponse de connexion anonyme incomplète');
    }

    return FirebaseAuthSession(
      userId: userId,
      refreshToken: refreshToken,
      idToken: idToken,
      expiresAt: _clock().toUtc().add(Duration(seconds: expiresIn)),
    );
  }

  Future<void> _persistSession(FirebaseAuthSession? session) async {
    try {
      await _storage.write(
        storageKey,
        session == null ? '' : jsonEncode(session.toJson()),
      );
    } catch (error) {
      debugPrint('Enregistrement de la session Firebase impossible : $error');
    }
  }

  static int _parseExpiresIn(Object? raw) {
    if (raw is int && raw > 0) return raw;
    if (raw is String) {
      final parsed = int.tryParse(raw);
      if (parsed != null && parsed > 0) return parsed;
    }
    return 3600;
  }

  static String? _extractErrorMessage(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) {
        final error = decoded['error'];
        if (error is Map && error['message'] is String) {
          return error['message'] as String;
        }
        if (error is String) return error;
      }
    } on FormatException {
      return null;
    }
    return null;
  }
}

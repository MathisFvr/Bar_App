import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../../core/config/app_config.dart';
import '../domain/currency.dart';
import '../domain/user_price.dart';
import 'key_value_storage.dart';
import 'remote_price_repository.dart';

export 'key_value_storage.dart';

/// Prix relevés par les utilisateurs : persistance locale sur l'appareil et
/// synchronisation optionnelle avec une base partagée (Firebase Firestore).
class UserPriceStore extends ChangeNotifier {
  UserPriceStore(
    this._storage, {
    this._remote,
    this._clock = DateTime.now,
    this._syncCacheTtl = AppConfig.sharedPricesCacheTtl,
  });

  static const String storageKey = 'user_prices_v1';
  static const String pendingDeletesStorageKey = 'user_price_pending_deletes_v1';

  final KeyValueStorage _storage;
  final RemotePriceRepository? _remote;
  final DateTime Function() _clock;
  final Duration _syncCacheTtl;

  /// Prix enregistrés par cet appareil (locaux, en attente d'envoi ou publiés
  /// par cet utilisateur).
  final Map<String, List<UserPrice>> _localByBar = {};

  /// Prix communautaires récupérés depuis la base partagée.
  final Map<String, List<UserPrice>> _remoteByBar = {};

  /// Date de dernière synchronisation réussie par bar.
  final Map<String, DateTime> _syncedAt = {};

  /// Bars dont la synchronisation distante est actuellement en cours.
  final Set<String> _inFlightBarIds = {};

  /// Identifiants distants supprimés hors-ligne en attente de suppression.
  final Set<String> _pendingDeleteIds = {};

  /// Identifiants supprimés durant cette session (évite qu'une réponse réseau
  /// antérieure en cours ne réaffiche un prix tout juste supprimé).
  final Set<String> _deletedIds = {};

  int _idCounter = 0;
  bool _isSyncing = false;
  String? _lastSyncError;
  Future<void>? _syncPendingInFlight;

  /// `true` si la synchronisation partagée (Firebase) est activée.
  bool get isRemoteEnabled => _remote != null;

  /// Identifiant Firebase anonyme courant, s'il existe.
  String? get currentUserId => _remote?.currentUserId;

  /// `true` pendant une requête de synchronisation distante.
  bool get isSyncing => _isSyncing;

  /// Dernière erreur de synchronisation distante, ou `null` si tout va bien.
  String? get lastSyncError => _lastSyncError;

  /// Nombre de relevés locaux en attente d'envoi vers la base partagée.
  int get pendingSyncCount {
    var count = 0;
    for (final prices in _localByBar.values) {
      for (final price in prices) {
        if (price.pendingSync) count++;
      }
    }
    return count;
  }

  /// Indique si ce relevé appartient à cet appareil / utilisateur.
  bool isMine(UserPrice price) {
    if (!price.isShared || price.pendingSync) return true;
    final uid = currentUserId;
    if (uid != null && price.authorId == uid) return true;
    return _hasLocalId(price.barId, price.id);
  }

  /// Seuls les relevés de l'utilisateur courant peuvent être supprimés.
  bool canDelete(UserPrice price) => isMine(price);

  Future<void> load() async {
    await _remote?.init();
    await _loadLocalPrices();
    await _loadPendingDeletes();
    notifyListeners();
  }

  /// Tous les prix connus pour un bar (communauté + appareil), du plus récent
  /// au plus ancien.
  List<UserPrice> pricesFor(String barId) {
    final byId = <String, UserPrice>{};
    final remoteList = _remoteByBar[barId];
    if (remoteList != null) {
      for (final price in remoteList) {
        if (!_pendingDeleteIds.contains(price.id)) {
          byId[price.id] = price;
        }
      }
    }
    final localList = _localByBar[barId];
    if (localList != null) {
      for (final price in localList) {
        if (!_pendingDeleteIds.contains(price.id)) {
          byId.putIfAbsent(price.id, () => price);
        }
      }
    }
    if (byId.isEmpty) return const <UserPrice>[];
    final merged = byId.values.toList()
      ..sort((a, b) => b.recordedAt.compareTo(a.recordedAt));
    return List.unmodifiable(merged);
  }

  /// Enregistre un nouveau prix. Si la base partagée est configurée, le publie
  /// immédiatement ; en cas d'absence de réseau, le garde en attente d'envoi.
  Future<UserPrice> add({
    required String barId,
    required DrinkType drink,
    required double amount,
    String currencyCode = AppCurrency.defaultCode,
    bool isHappyHour = false,
  }) async {
    final normalizedCurrency = AppCurrency.fromCode(currencyCode).code;
    final now = _clock();
    final remote = _remote;

    if (remote != null) {
      try {
        final published = await remote.addPrice(
          barId: barId,
          drink: drink,
          amount: amount,
          currencyCode: normalizedCurrency,
          isHappyHour: isHappyHour,
          recordedAt: now,
        );
        _insertLocal(published);
        if (_remoteByBar.containsKey(barId)) {
          _upsertRemote(published);
        }
        _lastSyncError = null;
        notifyListeners();
        await _persistLocalPrices();
        return published;
      } catch (error) {
        debugPrint('Publication du prix impossible, mis en attente : $error');
        _lastSyncError = '$error';
        final pending = UserPrice(
          id: 'local-${now.microsecondsSinceEpoch}-${_idCounter++}',
          barId: barId,
          drink: drink,
          amount: amount,
          currencyCode: normalizedCurrency,
          recordedAt: now,
          isHappyHour: isHappyHour,
          isShared: false,
          pendingSync: true,
        );
        _insertLocal(pending);
        notifyListeners();
        await _persistLocalPrices();
        return pending;
      }
    }

    final local = UserPrice(
      id: '${now.microsecondsSinceEpoch}-${_idCounter++}',
      barId: barId,
      drink: drink,
      amount: amount,
      currencyCode: normalizedCurrency,
      recordedAt: now,
      isHappyHour: isHappyHour,
    );
    _insertLocal(local);
    notifyListeners();
    await _persistLocalPrices();
    return local;
  }

  /// Supprime un relevé appartenant à l'utilisateur (localement et sur la base
  /// partagée le cas échéant).
  Future<void> remove(UserPrice price) async {
    if (!canDelete(price)) return;

    final localList = _localByBar[price.barId];
    if (localList != null) {
      localList.removeWhere((p) => p.id == price.id);
      if (localList.isEmpty) _localByBar.remove(price.barId);
    }

    final remoteList = _remoteByBar[price.barId];
    if (remoteList != null) {
      remoteList.removeWhere((p) => p.id == price.id);
    }

    final remote = _remote;
    final needsRemoteDelete =
        remote != null && price.isShared && !price.pendingSync;
    _deletedIds.add(price.id);
    if (needsRemoteDelete) {
      _pendingDeleteIds.add(price.id);
    }

    notifyListeners();
    await _persistLocalPrices();
    if (needsRemoteDelete) {
      await _persistPendingDeletes();
      try {
        await remote.deletePrice(price.id);
        _pendingDeleteIds.remove(price.id);
        _lastSyncError = null;
        await _persistPendingDeletes();
      } catch (error) {
        debugPrint('Suppression distante reportée : $error');
        _lastSyncError = '$error';
      }
    }
  }

  /// Synchronise les prix partagés pour une liste de bars, en évitant les
  /// requêtes redondantes grâce au cache TTL.
  Future<void> syncBars(
    Iterable<String> barIds, {
    bool force = false,
  }) async {
    final remote = _remote;
    if (remote == null) return;

    if (pendingSyncCount > 0 || _pendingDeleteIds.isNotEmpty) {
      await syncPending();
    }

    final now = _clock();
    final toFetch = <String>[];
    final seen = <String>{};
    for (final rawId in barIds) {
      final id = rawId.trim();
      if (id.isEmpty || !seen.add(id) || _inFlightBarIds.contains(id)) {
        continue;
      }
      final lastSync = _syncedAt[id];
      if (!force && lastSync != null && now.difference(lastSync) < _syncCacheTtl) {
        continue;
      }
      toFetch.add(id);
    }

    if (toFetch.isEmpty) return;

    _inFlightBarIds.addAll(toFetch);
    _setSyncing(true);
    try {
      final fetched = await remote.fetchForBars(toFetch);
      final syncedTime = _clock();
      for (final barId in toFetch) {
        final remotePrices = fetched[barId] ?? const <UserPrice>[];
        _remoteByBar[barId] = [
          for (final price in remotePrices)
            if (!_pendingDeleteIds.contains(price.id) &&
                !_deletedIds.contains(price.id))
              price,
        ];
        _syncedAt[barId] = syncedTime;
      }
      _lastSyncError = null;
      notifyListeners();
    } catch (error) {
      debugPrint('Synchronisation des prix partagés impossible : $error');
      _lastSyncError = '$error';
      notifyListeners();
    } finally {
      _inFlightBarIds.removeAll(toFetch);
      _setSyncing(_inFlightBarIds.isNotEmpty);
    }
  }

  /// Envoie les prix créés hors-ligne et rejoue les suppressions en attente.
  Future<void> syncPending() {
    final existing = _syncPendingInFlight;
    if (existing != null) return existing;
    final task = _runSyncPending();
    _syncPendingInFlight = task;
    return task.whenComplete(() {
      if (identical(_syncPendingInFlight, task)) {
        _syncPendingInFlight = null;
      }
    });
  }

  Future<void> _runSyncPending() async {
    final remote = _remote;
    if (remote == null) return;

    var localChanged = false;
    var deletesChanged = false;

    for (final priceId in _pendingDeleteIds.toList()) {
      try {
        await remote.deletePrice(priceId);
        _pendingDeleteIds.remove(priceId);
        deletesChanged = true;
      } catch (error) {
        debugPrint('Suppression en attente échouée ($priceId) : $error');
        _lastSyncError = '$error';
      }
    }

    final pendingUploads = <UserPrice>[
      for (final list in _localByBar.values)
        for (final price in list)
          if (price.pendingSync) price,
    ];

    for (final pending in pendingUploads) {
      try {
        final published = await remote.addPrice(
          barId: pending.barId,
          drink: pending.drink,
          amount: pending.amount,
          currencyCode: pending.currencyCode,
          isHappyHour: pending.isHappyHour,
          recordedAt: pending.recordedAt,
        );
        final list = _localByBar[pending.barId];
        if (list != null) {
          list.removeWhere((p) => p.id == pending.id);
        }
        _insertLocal(published);
        if (_remoteByBar.containsKey(pending.barId)) {
          _upsertRemote(published);
        }
        localChanged = true;
        _lastSyncError = null;
      } catch (error) {
        debugPrint('Envoi en attente échoué (${pending.id}) : $error');
        _lastSyncError = '$error';
      }
    }

    if (deletesChanged) await _persistPendingDeletes();
    if (localChanged) {
      await _persistLocalPrices();
      notifyListeners();
    }
  }

  /// Invalide les horodatages de cache pour forcer un rechargement distant.
  void clearSyncCache() => _syncedAt.clear();

  bool _hasLocalId(String barId, String priceId) {
    final list = _localByBar[barId];
    if (list == null) return false;
    for (final price in list) {
      if (price.id == priceId) return true;
    }
    return false;
  }

  void _insertLocal(UserPrice price) {
    final list = _localByBar.putIfAbsent(price.barId, () => []);
    list.removeWhere((p) => p.id == price.id);
    list.insert(0, price);
    list.sort((a, b) => b.recordedAt.compareTo(a.recordedAt));
  }

  void _upsertRemote(UserPrice price) {
    final list = _remoteByBar.putIfAbsent(price.barId, () => []);
    list.removeWhere((p) => p.id == price.id);
    list.insert(0, price);
    list.sort((a, b) => b.recordedAt.compareTo(a.recordedAt));
  }

  void _setSyncing(bool value) {
    if (_isSyncing == value) return;
    _isSyncing = value;
    notifyListeners();
  }

  Future<void> _loadLocalPrices() async {
    String? raw;
    try {
      raw = await _storage.read(storageKey);
    } catch (error) {
      debugPrint('Lecture des prix impossible : $error');
    }
    _localByBar.clear();
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final item in decoded) {
            final price = UserPrice.fromJson(item);
            if (price != null) {
              _localByBar.putIfAbsent(price.barId, () => []).add(price);
            }
          }
        }
      } on FormatException catch (error) {
        debugPrint('Prix enregistrés illisibles, ignorés : $error');
      }
    }
    for (final prices in _localByBar.values) {
      prices.sort((a, b) => b.recordedAt.compareTo(a.recordedAt));
    }
  }

  Future<void> _loadPendingDeletes() async {
    String? raw;
    try {
      raw = await _storage.read(pendingDeletesStorageKey);
    } catch (error) {
      debugPrint('Lecture des suppressions en attente impossible : $error');
    }
    _pendingDeleteIds.clear();
    if (raw == null || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        for (final item in decoded) {
          if (item is String && item.isNotEmpty) {
            _pendingDeleteIds.add(item);
          }
        }
      }
    } on FormatException catch (error) {
      debugPrint('Suppressions en attente illisibles, ignorées : $error');
    }
  }

  Future<void> _persistLocalPrices() async {
    final all = [
      for (final prices in _localByBar.values)
        for (final price in prices) price.toJson(),
    ];
    try {
      await _storage.write(storageKey, jsonEncode(all));
    } catch (error) {
      debugPrint('Enregistrement des prix impossible : $error');
    }
  }

  Future<void> _persistPendingDeletes() async {
    try {
      await _storage.write(
        pendingDeletesStorageKey,
        jsonEncode(_pendingDeleteIds.toList()),
      );
    } catch (error) {
      debugPrint('Enregistrement des suppressions en attente impossible : $error');
    }
  }
}

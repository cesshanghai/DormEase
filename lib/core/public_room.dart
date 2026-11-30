import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart'
    show debugPrint, debugPrintStack, kDebugMode;

import 'firebase_emulators.dart';
import 'firebase_environment.dart';

class PublicBedspace {
  final int bunkNumber;
  final String position, status;

  const PublicBedspace({
    required this.bunkNumber,
    required this.position,
    required this.status,
  });

  factory PublicBedspace.fromMap(Map<String, dynamic> data) {
    final bunk = data['bunkNumber'];
    final position = data['position'];
    final status = data['status'];
    if (bunk is! num ||
        !bunk.isFinite ||
        position is! String ||
        status is! String ||
        !const {'upper', 'lower'}.contains(position) ||
        !const {
          'available',
          'reserved',
          'pending_application',
          'occupied',
          'unavailable',
        }.contains(status)) {
      throw const FormatException('Public bedspace information is invalid.');
    }
    return PublicBedspace(
      bunkNumber: bunk.toInt(),
      position: position,
      status: status,
    );
  }
}

class PublicRoom {
  final String id, roomNumber, status;
  final String description;
  final List<String> amenities, galleryImageUrls;
  final String? coverImageUrl;
  final int capacity;
  final int activeTenantCount;
  final double? monthlyRate;
  final bool inventoryInitialized, availabilityReliable;
  final List<PublicBedspace> bedspaces;

  const PublicRoom({
    required this.id,
    required this.roomNumber,
    required this.status,
    this.description = '',
    this.amenities = const [],
    this.coverImageUrl,
    this.galleryImageUrls = const [],
    required this.capacity,
    this.activeTenantCount = 0,
    required this.monthlyRate,
    required this.inventoryInitialized,
    required this.availabilityReliable,
    required this.bedspaces,
  });

  factory PublicRoom.fromMap(Map<String, dynamic> data) {
    final id = data['roomId'];
    final number = data['roomNumber'];
    final capacity = data['capacity'];
    final status = data['status'];
    final initialized = data['inventoryInitialized'];
    final reliable = data['availabilityReliable'];
    final spaces = data['bedspaces'];
    if (id is! String ||
        id.trim().isEmpty ||
        number is! String ||
        number.trim().isEmpty ||
        capacity is! num ||
        !capacity.isFinite ||
        status is! String ||
        initialized is! bool ||
        reliable is! bool ||
        spaces is! List) {
      throw const FormatException('Public room information is incomplete.');
    }
    final rate = data['monthlyRate'];
    final gallery = data['galleryImageUrls'];
    final amenities = data['amenities'];
    return PublicRoom(
      id: id,
      roomNumber: number,
      capacity: capacity.toInt(),
      activeTenantCount: data['activeTenantCount'] is num
          ? (data['activeTenantCount'] as num).toInt()
          : 0,
      status: status,
      description:
          data['description'] is String ? data['description'] as String : '',
      amenities: amenities is List
          ? amenities.whereType<String>().toList(growable: false)
          : const [],
      coverImageUrl: data['coverImageUrl'] is String
          ? data['coverImageUrl'] as String
          : null,
      galleryImageUrls: gallery is List
          ? gallery.whereType<String>().toList(growable: false)
          : const [],
      monthlyRate: rate is num && rate.isFinite ? rate.toDouble() : null,
      inventoryInitialized: initialized,
      availabilityReliable: reliable,
      bedspaces: spaces
          .map((value) => PublicBedspace.fromMap(_asStringMap(value)))
          .toList(growable: false),
    );
  }

  bool get canSelectPreference =>
      status == 'available' && inventoryInitialized && availabilityReliable;

  int get availableCount =>
      bedspaces.where((space) => space.status == 'available').length;

  int availablePositionCount(String position) => bedspaces
      .where(
          (space) => space.position == position && space.status == 'available')
      .length;

  bool hasAvailablePosition(String position) => bedspaces.any(
      (space) => space.position == position && space.status == 'available');

  List<int> availableBunkNumbers(String position) {
    final bunks = bedspaces
        .where((space) =>
            space.position == position && space.status == 'available')
        .map((space) => space.bunkNumber)
        .toList(growable: false);
    bunks.sort();
    return bunks;
  }
}

Map<String, dynamic> _asStringMap(Object? value) {
  if (value is! Map) {
    throw const FormatException('Public room response is invalid.');
  }
  return value.map((key, item) => MapEntry(key.toString(), item));
}

String _safeCallableDiagnosticMessage(String? message) {
  var safe = (message ?? '<no message>').replaceAll(RegExp(r'\s+'), ' ').trim();
  safe = safe
      .replaceAll(
          RegExp(
            r'[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}',
            caseSensitive: false,
          ),
          '[redacted email]')
      .replaceAll(
        RegExp(r'https?://\S+', caseSensitive: false),
        '[redacted URL]',
      )
      .replaceAll(RegExp(r'\b[A-Za-z0-9_-]{28,}\b'), '[redacted identifier]');
  return safe.length <= 240 ? safe : '${safe.substring(0, 240)}...';
}

class PublicRoomService {
  const PublicRoomService._();

  static const _cacheTtl = Duration(seconds: 60);
  static List<PublicRoom>? _cachedList;
  static DateTime? _cachedListAt;
  static final Map<String, ({PublicRoom room, DateTime at})> _cachedDetails =
      {};

  static bool _isFresh(DateTime? at) =>
      at != null && DateTime.now().difference(at) < _cacheTtl;

  static List<PublicRoom>? get cachedRooms =>
      _isFresh(_cachedListAt) ? _cachedList : null;

  static PublicRoom? cachedRoom(String roomId) {
    final entry = _cachedDetails[roomId];
    if (entry != null && _isFresh(entry.at)) return entry.room;
    final list = cachedRooms;
    if (list != null) {
      for (final room in list) {
        if (room.id == roomId) return room;
      }
    }
    return null;
  }

  static Future<List<PublicRoom>> list({bool forceRefresh = false}) async {
    if (!forceRefresh && _cachedList != null && _isFresh(_cachedListAt)) {
      return _cachedList!;
    }
    try {
      final response = await FirebaseFunctions.instance
          .httpsCallable('listPublicRooms')
          .call<List<Object?>>();
      final rooms = response.data
          .map((value) => PublicRoom.fromMap(_asStringMap(value)))
          .toList(growable: false);
      final now = DateTime.now();
      _cachedList = rooms;
      _cachedListAt = now;
      for (final room in rooms) {
        _cachedDetails[room.id] = (room: room, at: now);
      }
      return rooms;
    } on FirebaseFunctionsException catch (error) {
      if (kDebugMode) {
        final projectId = Firebase.app().options.projectId;
        final functionsProjectId =
            FirebaseFunctions.instance.app.options.projectId;
        debugPrint(
          'Public room list callable failed: code=${error.code}; '
          'message=${_safeCallableDiagnosticMessage(error.message)}; '
          'firebaseProject=$projectId; functionsProject=$functionsProjectId; '
          'region=us-central1; '
          'route=${firebaseFunctionsEndpointForDiagnostics()}; '
          'USE_FIREBASE_EMULATORS=$useFirebaseEmulators; '
          'USE_FIREBASE_FUNCTIONS_EMULATOR=$useFirebaseFunctionsEmulator.',
        );
      }
      rethrow;
    } catch (error, stackTrace) {
      if (kDebugMode) {
        debugPrint('Public room list response parsing failed (${error.runtimeType}).');
        debugPrintStack(stackTrace: stackTrace);
      }
      rethrow;
    }
  }

  static Future<PublicRoom> details(String roomId,
      {bool forceRefresh = false}) async {
    final cached = _cachedDetails[roomId];
    if (!forceRefresh && cached != null && _isFresh(cached.at)) {
      return cached.room;
    }
    try {
      final response = await FirebaseFunctions.instance
          .httpsCallable('getPublicRoomDetails')
          .call<Map<Object?, Object?>>({'roomId': roomId});
      final room = PublicRoom.fromMap(_asStringMap(response.data));
      _cachedDetails[roomId] = (room: room, at: DateTime.now());
      return room;
    } on FirebaseFunctionsException catch (error) {
      if (kDebugMode) {
        final projectId = Firebase.app().options.projectId;
        final functionsProjectId =
            FirebaseFunctions.instance.app.options.projectId;
        debugPrint(
          'Public room details callable failed: code=${error.code}; '
          'message=${_safeCallableDiagnosticMessage(error.message)}; '
          'firebaseProject=$projectId; functionsProject=$functionsProjectId; '
          'region=us-central1; '
          'route=${firebaseFunctionsEndpointForDiagnostics()}; '
          'USE_FIREBASE_EMULATORS=$useFirebaseEmulators; '
          'USE_FIREBASE_FUNCTIONS_EMULATOR=$useFirebaseFunctionsEmulator.',
        );
      }
      rethrow;
    } catch (error, stackTrace) {
      if (kDebugMode) {
        debugPrint(
            'Public room details response parsing failed (${error.runtimeType}).');
        debugPrintStack(stackTrace: stackTrace);
      }
      rethrow;
    }
  }
}

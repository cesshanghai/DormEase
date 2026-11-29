import 'models.dart';

/// Each capacity unit is one individual sleeping space. Legacy labels are
/// paired in a stable order: A = Bunk 1 Upper, B = Bunk 1 Lower, and so on.
enum BedspacePosition { upper, lower }

enum BedspaceStatus {
  available,
  pendingApplication,
  reserved,
  occupied,
  unavailable,
}

extension BedspaceStatusStorage on BedspaceStatus {
  String get storageValue => switch (this) {
        BedspaceStatus.available => 'available',
        BedspaceStatus.pendingApplication => 'pending_application',
        BedspaceStatus.reserved => 'reserved',
        BedspaceStatus.occupied => 'occupied',
        BedspaceStatus.unavailable => 'unavailable',
      };
}

BedspaceStatus _parseBedspaceStatus(Object? value) => switch (value) {
      'available' => BedspaceStatus.available,
      'pending_application' => BedspaceStatus.pendingApplication,
      'reserved' => BedspaceStatus.reserved,
      'occupied' => BedspaceStatus.occupied,
      'unavailable' => BedspaceStatus.unavailable,
      _ => throw FormatException('Unknown bedspace status.'),
    };

BedspacePosition _parseBedspacePosition(Object? value) => switch (value) {
      'upper' => BedspacePosition.upper,
      'lower' => BedspacePosition.lower,
      _ => throw FormatException('Unknown bedspace position.'),
    };

String bedspaceId(String roomId, int bunkNumber, BedspacePosition position) {
  final id = roomId.trim();
  if (id.isEmpty) throw ArgumentError.value(roomId, 'roomId');
  if (bunkNumber < 1) throw ArgumentError.value(bunkNumber, 'bunkNumber');
  return '${id}__bunk_${bunkNumber}_${position.name}';
}

/// A domain representation. The optional fields support persisted inventory
/// metadata and future application claims without changing legacy assignments.
class Bedspace {
  final String id;
  final String roomId;
  final String roomNumber;
  final int bunkNumber;
  final BedspacePosition position;
  final String legacyBedNumber;
  final BedspaceStatus status;
  final String? tenantId;
  final String? applicationId;
  final String? unavailableReason;
  final String? updatedBy;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? assignedAt;
  final DateTime? claimExpiresAt;

  const Bedspace({
    required this.id,
    required this.roomId,
    required this.roomNumber,
    required this.bunkNumber,
    required this.position,
    required this.legacyBedNumber,
    required this.status,
    this.tenantId,
    this.applicationId,
    this.unavailableReason,
    this.updatedBy,
    this.createdAt,
    this.updatedAt,
    this.assignedAt,
    this.claimExpiresAt,
  });

  factory Bedspace.fromMap(
      {required String id, required Map<String, dynamic> data}) {
    final roomId = data['roomId'];
    final roomNumber = data['roomNumber'];
    final bunkNumber = data['bunkNumber'];
    final legacyBedNumber = data['legacyBedNumber'];
    if (roomId is! String || roomId.trim().isEmpty ||
        roomNumber is! String || bunkNumber is! int || bunkNumber < 1 ||
        legacyBedNumber is! String || legacyBedNumber.trim().isEmpty) {
      throw const FormatException('Bedspace data is incomplete.');
    }
    final position = _parseBedspacePosition(data['position']);
    if (id != bedspaceId(roomId, bunkNumber, position)) {
      throw const FormatException('Bedspace identifier does not match its location.');
    }
    final status = _parseBedspaceStatus(data['status']);
    final tenantId = data['tenantId'];
    final applicationId = data['applicationId'];
    final unavailableReason = data['unavailableReason'];
    final updatedBy = data['updatedBy'];
    if ((tenantId != null && tenantId is! String) ||
        (applicationId != null && applicationId is! String) ||
        (unavailableReason != null && unavailableReason is! String) ||
        (updatedBy != null && updatedBy is! String)) {
      throw const FormatException('Bedspace optional fields are invalid.');
    }
    return Bedspace(
      id: id,
      roomId: roomId,
      roomNumber: roomNumber,
      bunkNumber: bunkNumber,
      position: position,
      legacyBedNumber: legacyBedNumber,
      status: status,
      tenantId: tenantId as String?,
      applicationId: applicationId as String?,
      unavailableReason: unavailableReason as String?,
      updatedBy: updatedBy as String?,
      createdAt: parseFirestoreDate(data['createdAt']),
      updatedAt: parseFirestoreDate(data['updatedAt']),
      assignedAt: parseFirestoreDate(data['assignedAt']),
      claimExpiresAt: parseFirestoreDate(data['claimExpiresAt']),
    );
  }

  factory Bedspace.create({
    required String roomId,
    required String roomNumber,
    required int bunkNumber,
    required BedspacePosition position,
    required String legacyBedNumber,
    BedspaceStatus status = BedspaceStatus.available,
    String? tenantId,
    String? applicationId,
    String? unavailableReason,
    String? updatedBy,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? assignedAt,
    DateTime? claimExpiresAt,
  }) =>
      Bedspace(
        id: bedspaceId(roomId, bunkNumber, position),
        roomId: roomId,
        roomNumber: roomNumber,
        bunkNumber: bunkNumber,
        position: position,
        legacyBedNumber: legacyBedNumber,
        status: status,
        tenantId: tenantId,
        applicationId: applicationId,
        unavailableReason: unavailableReason,
        updatedBy: updatedBy,
        createdAt: createdAt,
        updatedAt: updatedAt,
        assignedAt: assignedAt,
        claimExpiresAt: claimExpiresAt,
      );

  Map<String, Object?> toMap() => {
        'roomId': roomId,
        'roomNumber': roomNumber,
        'bunkNumber': bunkNumber,
        'position': position.name,
        'legacyBedNumber': legacyBedNumber,
        'status': status.storageValue,
        if (tenantId != null) 'tenantId': tenantId,
        if (applicationId != null) 'applicationId': applicationId,
        if (unavailableReason != null) 'unavailableReason': unavailableReason,
        if (updatedBy != null) 'updatedBy': updatedBy,
        if (createdAt != null) 'createdAt': createdAt,
        if (updatedAt != null) 'updatedAt': updatedAt,
        if (assignedAt != null) 'assignedAt': assignedAt,
        if (claimExpiresAt != null) 'claimExpiresAt': claimExpiresAt,
      };
}

/// Future application claim representation. Claims are inputs to occupancy,
/// not Tenant records, and therefore never increment physical occupancy.
class BedspaceClaim {
  final String applicationId;
  final String roomId;
  final String legacyBedNumber;
  final DateTime? createdAt;
  final DateTime? expiresAt;

  const BedspaceClaim({
    required this.applicationId,
    required this.roomId,
    required this.legacyBedNumber,
    this.createdAt,
    this.expiresAt,
  });
}

class BedspaceUnavailableOverride {
  final String reason;
  final DateTime? updatedAt;
  final String? updatedBy;

  const BedspaceUnavailableOverride({
    required this.reason,
    this.updatedAt,
    this.updatedBy,
  });
}

class BedspaceOccupancy {
  final List<Bedspace> bedspaces;
  final int unmappedAssignments;
  final int conflictCount;
  final bool inventoryInitialized;

  const BedspaceOccupancy({
    required this.bedspaces,
    this.unmappedAssignments = 0,
    this.conflictCount = 0,
    this.inventoryInitialized = true,
  });

  int get total => bedspaces.length;
  int get occupied => _count(BedspaceStatus.occupied);
  int get pendingApplication => _count(BedspaceStatus.pendingApplication);
  int get reserved => _count(BedspaceStatus.reserved);
  int get unavailable => _count(BedspaceStatus.unavailable);
  int get available {
    final knownAvailable = _count(BedspaceStatus.available);
    return knownAvailable > unmappedAssignments
        ? knownAvailable - unmappedAssignments
        : 0;
  }
  int get needsReview => unmappedAssignments + conflictCount;

  int _count(BedspaceStatus status) =>
      bedspaces.where((bedspace) => bedspace.status == status).length;

  /// All current ownership/claims, including unmapped legacy assignments.
  int get assignedOrClaimed =>
      occupied + pendingApplication + reserved + unmappedAssignments;
}

enum RoomOccupancyVisualState {
  fullyOccupied,
  partiallyOccupied,
  empty,
  unavailable,
  maintenance,
  needsReview,
}

RoomOccupancyVisualState roomOccupancyVisualState(
  BedspaceOccupancy occupancy, {
  required String roomStatus,
}) {
  if (occupancy.needsReview > 0) return RoomOccupancyVisualState.needsReview;
  if (!occupancy.inventoryInitialized) return RoomOccupancyVisualState.needsReview;
  if (roomStatus == 'maintenance') return RoomOccupancyVisualState.maintenance;
  if (roomStatus != 'available') return RoomOccupancyVisualState.needsReview;

  final usable = occupancy.total - occupancy.unavailable;
  if (usable <= 0) return RoomOccupancyVisualState.unavailable;
  if (occupancy.occupied == 0) return RoomOccupancyVisualState.empty;
  if (occupancy.occupied >= usable) {
    return RoomOccupancyVisualState.fullyOccupied;
  }
  return RoomOccupancyVisualState.partiallyOccupied;
}

/// Builds the current per-space view from generic legacy bed labels and the
/// existing Tenant/reservation records. Optional inputs add future claim and
/// per-space unavailability data without forcing a database migration now.
BedspaceOccupancy calculateRoomBedspaceOccupancy({
  required Room room,
  required Iterable<Tenant> tenants,
  required Iterable<BedReservation> reservations,
  Iterable<BedspaceClaim> pendingClaims = const [],
  Map<String, BedspaceUnavailableOverride> unavailableOverrides = const {},
  Iterable<Bedspace>? inventory,
}) {
  final allTenants = tenants.toList();
  final labels = bedLabels(room.capacity);
  final persisted = inventory == null
      ? <Bedspace>[]
      : inventory.where((space) => space.roomId == room.id).toList();
  final persistedById = <String, Bedspace>{};
  var inventoryReady = inventory == null || persisted.length == room.capacity;
  var inventoryConflicts = 0;
  for (final space in persisted) {
    if (persistedById.containsKey(space.id)) {
      inventoryReady = false;
      inventoryConflicts++;
    } else {
      persistedById[space.id] = space;
    }
  }
  final roomTenants = allTenants
      .where((tenant) => tenant.roomId == room.id && _tenantReserves(tenant))
      .toList();
  final roomReservations =
      reservations.where((reservation) => reservation.roomId == room.id).toList();
  final unknownTenantIds = <String>{};
  final occupantsByBed = <String, List<Tenant>>{};

  for (final tenant in roomTenants) {
    var bed = _normalizeBed(tenant.bedNumber);
    if (bed.isEmpty) {
      final legacyReservation = roomReservations
          .where((reservation) => reservation.tenantId == tenant.id)
          .toList();
      if (legacyReservation.length == 1) {
        bed = _normalizeBed(legacyReservation.single.bedNumber);
      } else {
        unknownTenantIds.add(tenant.id);
        continue;
      }
    }
    occupantsByBed.putIfAbsent(bed, () => []).add(tenant);
  }

  final reservationsByBed = <String, List<BedReservation>>{};
  for (final reservation in roomReservations) {
    reservationsByBed
        .putIfAbsent(_normalizeBed(reservation.bedNumber), () => [])
        .add(reservation);
  }
  final claimsByBed = <String, List<BedspaceClaim>>{};
  for (final claim in pendingClaims.where((claim) => claim.roomId == room.id)) {
    claimsByBed
        .putIfAbsent(_normalizeBed(claim.legacyBedNumber), () => [])
        .add(claim);
  }

  final bedspaces = <Bedspace>[];
  var conflicts = 0;
  for (var index = 0; index < labels.length; index++) {
    final label = labels[index];
    final normalized = label.toLowerCase();
    final bunk = index ~/ 2 + 1;
    final position = index.isEven ? BedspacePosition.upper : BedspacePosition.lower;
    final id = bedspaceId(room.id, bunk, position);
    final stored = persistedById[id];
    final storedIdentityMatches = stored == null ||
        (stored.roomNumber == room.roomNumber &&
            stored.bunkNumber == bunk &&
            stored.position == position &&
            stored.legacyBedNumber.toLowerCase() == normalized);
    final storedStatusMatches = stored == null ||
        {
          BedspaceStatus.available,
          BedspaceStatus.unavailable,
          BedspaceStatus.pendingApplication,
          BedspaceStatus.reserved,
        }.contains(stored.status);
    final storedApplicationClaim = stored != null &&
        (stored.status == BedspaceStatus.pendingApplication ||
            stored.status == BedspaceStatus.reserved);
    final storedClaimReferencesMatch = stored == null ||
        (storedApplicationClaim
            ? (stored.applicationId?.trim().isNotEmpty ?? false) &&
                stored.tenantId == null
            : stored.applicationId == null && stored.tenantId == null);
    if (inventory != null && (stored == null || !storedIdentityMatches || !storedStatusMatches)) {
      inventoryReady = false;
    }
    if (inventory != null && !storedClaimReferencesMatch) inventoryReady = false;
    final slotTenants = occupantsByBed[normalized] ?? const <Tenant>[];
    final slotReservations = reservationsByBed[normalized] ?? const <BedReservation>[];
    final slotClaims = claimsByBed[normalized] ?? const <BedspaceClaim>[];
    final activeTenants = slotTenants.where((tenant) => tenant.status == 'active').toList();
    final reservingTenants = slotTenants.where((tenant) => tenant.status != 'active').toList();
    final tenantIds = slotTenants.map((tenant) => tenant.id).toSet();
    final reservationOwners = slotReservations.map((claim) => claim.tenantId).toSet();
    final override = unavailableOverrides[label] ??
        unavailableOverrides[normalized] ??
        (stored?.status == BedspaceStatus.unavailable
            ? BedspaceUnavailableOverride(
                reason: stored?.unavailableReason ?? 'Marked unavailable.',
                updatedAt: stored?.updatedAt,
                updatedBy: stored?.updatedBy,
              )
            : null);
    final roomUnavailable = room.status != 'available';
    final hasUnavailableCondition = override != null || roomUnavailable;

    final hasConflict = (stored != null &&
            (!storedIdentityMatches || !storedStatusMatches || !storedClaimReferencesMatch)) ||
        activeTenants.length > 1 ||
        reservingTenants.length > 1 ||
        reservationOwners.length > 1 ||
        slotClaims.map((claim) => claim.applicationId).toSet().length > 1 ||
        (slotTenants.isNotEmpty &&
            reservationOwners.any((owner) => !tenantIds.contains(owner))) ||
        (slotClaims.isNotEmpty &&
            (activeTenants.isNotEmpty || reservingTenants.isNotEmpty || slotReservations.isNotEmpty)) ||
        (storedApplicationClaim &&
            (activeTenants.isNotEmpty || reservingTenants.isNotEmpty ||
                slotReservations.isNotEmpty || slotClaims.isNotEmpty)) ||
        (hasUnavailableCondition &&
            (activeTenants.isNotEmpty || reservingTenants.isNotEmpty ||
                slotReservations.isNotEmpty || slotClaims.isNotEmpty || storedApplicationClaim));
    if (hasConflict) conflicts++;

    final BedspaceStatus state;
    if (activeTenants.isNotEmpty) {
      state = BedspaceStatus.occupied;
    } else if (reservingTenants.isNotEmpty || slotReservations.isNotEmpty) {
      state = BedspaceStatus.reserved;
    } else if (slotClaims.isNotEmpty) {
      state = BedspaceStatus.pendingApplication;
    } else if (stored?.status == BedspaceStatus.pendingApplication) {
      state = BedspaceStatus.pendingApplication;
    } else if (stored?.status == BedspaceStatus.reserved) {
      state = BedspaceStatus.reserved;
    } else if (hasUnavailableCondition) {
      state = BedspaceStatus.unavailable;
    } else {
      state = BedspaceStatus.available;
    }

    final owner = activeTenants.isNotEmpty
        ? activeTenants.first
        : reservingTenants.isNotEmpty
            ? reservingTenants.first
            : null;
    final reservation = slotReservations.isEmpty ? null : slotReservations.first;
    final claim = slotClaims.isEmpty ? null : slotClaims.first;
    bedspaces.add(Bedspace.create(
      roomId: room.id,
      roomNumber: room.roomNumber,
      bunkNumber: bunk,
      position: position,
      legacyBedNumber: label,
      status: state,
      tenantId: owner?.id ?? reservation?.tenantId,
      applicationId: claim?.applicationId ??
          reservation?.applicationId ??
          (storedApplicationClaim ? stored.applicationId : null),
      unavailableReason: override?.reason ??
          (roomUnavailable ? 'Room status is ${room.status}.' : null),
      updatedBy: stored?.updatedBy,
      updatedAt: override?.updatedAt,
      createdAt: stored?.createdAt,
      assignedAt: reservation?.assignedAt,
      claimExpiresAt: claim?.expiresAt,
    ));
  }

  if (inventory != null) {
    final expectedIds = bedspaces.map((space) => space.id).toSet();
    final extras = persisted.where((space) => !expectedIds.contains(space.id));
    for (final _ in extras) {
      inventoryReady = false;
      inventoryConflicts++;
    }
  }

  final knownLabels = labels.map((label) => label.toLowerCase()).toSet();
  for (final entry in occupantsByBed.entries) {
    if (!knownLabels.contains(entry.key)) {
      unknownTenantIds.addAll(entry.value.map((tenant) => tenant.id));
    }
  }
  final knownRoomIds = allTenants.map((tenant) => tenant.id).toSet();
  final orphanReservations = roomReservations
      .where((reservation) => !knownRoomIds.contains(reservation.tenantId) ||
          !knownLabels.contains(_normalizeBed(reservation.bedNumber)))
      .toList();
  final unmappedReservationCount = orphanReservations.length;

  return BedspaceOccupancy(
    bedspaces: List.unmodifiable(bedspaces),
    unmappedAssignments: unknownTenantIds.length + unmappedReservationCount,
    conflictCount: conflicts + inventoryConflicts,
    inventoryInitialized: inventoryReady,
  );
}

void validateUniqueBedspaceIds(Iterable<Bedspace> bedspaces) {
  final seen = <String>{};
  for (final bedspace in bedspaces) {
    if (!seen.add(bedspace.id)) {
      throw StateError('Duplicate bedspace identifier: ${bedspace.id}');
    }
  }
}

bool _tenantReserves(Tenant tenant) =>
    const {'active', 'pending', 'temporary_away'}.contains(tenant.status);

String _normalizeBed(String? value) => value?.trim().toLowerCase() ?? '';

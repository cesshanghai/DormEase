import 'package:dormease/core/bedspace.dart';
import 'package:dormease/core/models.dart';
import 'package:flutter_test/flutter_test.dart';

Room room({int capacity = 6, String status = 'available', String id = 'r1'}) =>
    Room(
      id: id,
      roomNumber: 'Room 1',
      status: status,
      capacity: capacity,
      monthlyRate: 1000,
    );

Tenant tenant({
  String id = 't1',
  String status = 'active',
  String? bed = 'A',
  String? roomId = 'r1',
}) =>
    Tenant(
      id: id,
      fullName: id,
      username: '$id@example.test',
      status: status,
      roomId: roomId,
      bedNumber: bed,
    );

BedReservation reservation({
  String id = 'r1_a',
  String roomId = 'r1',
  String bed = 'A',
  String tenantId = 't1',
}) =>
    BedReservation(
      id: id,
      roomId: roomId,
      bedNumber: bed,
      tenantId: tenantId,
    );

void main() {
  test('stable IDs and positions map legacy labels to bunk upper/lower', () {
    final spaces = calculateRoomBedspaceOccupancy(
      room: room(capacity: 8),
      tenants: const [],
      reservations: const [],
    ).bedspaces;

    expect(spaces, hasLength(8));
    expect(spaces[0].id, bedspaceId('r1', 1, BedspacePosition.upper));
    expect(spaces[0].legacyBedNumber, 'A');
    expect(spaces[0].bunkNumber, 1);
    expect(spaces[0].position, BedspacePosition.upper);
    expect(spaces[1].legacyBedNumber, 'B');
    expect(spaces[1].position, BedspacePosition.lower);
    expect(spaces[7].legacyBedNumber, 'H');
    expect(spaces[7].bunkNumber, 4);
    expect(spaces[7].position, BedspacePosition.lower);
    expect(spaces[0].id, isNot(spaces[1].id));
  });

  test('capacity growth preserves all existing legacy labels and IDs', () {
    final before = calculateRoomBedspaceOccupancy(
      room: room(capacity: 6),
      tenants: const [],
      reservations: const [],
    ).bedspaces;
    final after = calculateRoomBedspaceOccupancy(
      room: room(capacity: 8),
      tenants: const [],
      reservations: const [],
    ).bedspaces;

    expect(after.take(6).map((space) => space.id), before.map((space) => space.id));
    expect(after.skip(6).map((space) => space.legacyBedNumber), ['G', 'H']);
  });

  test('duplicate bedspace identifiers are rejected', () {
    final duplicate = Bedspace.create(
      roomId: 'r1',
      roomNumber: 'Room 1',
      bunkNumber: 1,
      position: BedspacePosition.upper,
      legacyBedNumber: 'A',
    );
    expect(
      () => validateUniqueBedspaceIds([duplicate, duplicate]),
      throwsStateError,
    );
  });

  test('occupied tenant and reservation for the same owner count once', () {
    final result = calculateRoomBedspaceOccupancy(
      room: room(),
      tenants: [tenant()],
      reservations: [reservation()],
    );

    expect(result.occupied, 1);
    expect(result.reserved, 0);
    expect(result.available, 5);
    expect(result.assignedOrClaimed, 1);
  });

  test('reservation owned by a different Tenant flags the bedspace for review', () {
    final result = calculateRoomBedspaceOccupancy(
      room: room(),
      tenants: [tenant()],
      reservations: [reservation(tenantId: 'another-tenant')],
    );

    expect(result.occupied, 1);
    expect(result.reserved, 0);
    expect(result.needsReview, 1);
  });

  test('pending application claim is separate from physical occupancy', () {
    final result = calculateRoomBedspaceOccupancy(
      room: room(),
      tenants: const [],
      reservations: const [],
      pendingClaims: const [
        BedspaceClaim(
          applicationId: 'app-1',
          roomId: 'r1',
          legacyBedNumber: 'C',
        ),
      ],
    );

    expect(result.occupied, 0);
    expect(result.pendingApplication, 1);
    expect(result.available, 5);
    expect(result.assignedOrClaimed, 1);
    expect(
      roomOccupancyVisualState(result, roomStatus: 'available'),
      RoomOccupancyVisualState.empty,
    );
  });

  test('unconverted Tenant assignment is reserved, not physically occupied', () {
    final result = calculateRoomBedspaceOccupancy(
      room: room(),
      tenants: [tenant(status: 'pending')],
      reservations: [reservation()],
    );

    expect(result.occupied, 0);
    expect(result.reserved, 1);
    expect(result.pendingApplication, 0);
    expect(result.available, 5);
  });

  test('temporary-away Tenant remains reserved and not physically occupied', () {
    final result = calculateRoomBedspaceOccupancy(
      room: room(),
      tenants: [tenant(status: 'temporary_away')],
      reservations: [reservation()],
    );
    expect(result.occupied, 0);
    expect(result.reserved, 1);
  });

  test('unavailable override removes a space from availability', () {
    final result = calculateRoomBedspaceOccupancy(
      room: room(),
      tenants: const [],
      reservations: const [],
      unavailableOverrides: const {
        'B': BedspaceUnavailableOverride(reason: 'Repair'),
      },
    );
    expect(result.unavailable, 1);
    expect(result.available, 5);
    expect(result.bedspaces[1].unavailableReason, 'Repair');
  });

  test('persistent unavailable record removes a space from availability', () {
    final base = calculateRoomBedspaceOccupancy(
      room: room(capacity: 2),
      tenants: const [],
      reservations: const [],
    ).bedspaces;
    final inventory = [
      base[0],
      Bedspace.create(
        roomId: 'r1',
        roomNumber: 'Room 1',
        bunkNumber: 1,
        position: BedspacePosition.lower,
        legacyBedNumber: 'B',
        status: BedspaceStatus.unavailable,
        unavailableReason: 'Damaged bunk',
      ),
    ];
    final result = calculateRoomBedspaceOccupancy(
      room: room(capacity: 2),
      tenants: const [],
      reservations: const [],
      inventory: inventory,
    );
    expect(result.inventoryInitialized, isTrue);
    expect(result.unavailable, 1);
    expect(result.available, 1);
    expect(result.bedspaces[1].unavailableReason, 'Damaged bunk');
  });

  test('missing persistent records are flagged until Admin initialization', () {
    final result = calculateRoomBedspaceOccupancy(
      room: room(capacity: 2),
      tenants: const [],
      reservations: const [],
      inventory: const [],
    );
    expect(result.inventoryInitialized, isFalse);
    expect(
      roomOccupancyVisualState(result, roomStatus: 'available'),
      RoomOccupancyVisualState.needsReview,
    );
  });

  test('room maintenance marks unclaimed spaces unavailable', () {
    final result = calculateRoomBedspaceOccupancy(
      room: room(status: 'maintenance'),
      tenants: [tenant()],
      reservations: [reservation()],
    );
    expect(result.occupied, 1);
    expect(result.unavailable, 5);
    expect(result.available, 0);
    expect(
      roomOccupancyVisualState(result, roomStatus: 'maintenance'),
      RoomOccupancyVisualState.maintenance,
    );
  });

  test('unmapped legacy assignments suppress availability and flag review', () {
    final result = calculateRoomBedspaceOccupancy(
      room: room(),
      tenants: [tenant(bed: null)],
      reservations: const [],
    );
    expect(result.unmappedAssignments, 1);
    expect(result.available, 5);
    expect(
      roomOccupancyVisualState(result, roomStatus: 'available'),
      RoomOccupancyVisualState.needsReview,
    );
  });

  test('room status reflects physical empty, partial, and full occupancy', () {
    BedspaceOccupancy calculate(int count) => calculateRoomBedspaceOccupancy(
          room: room(),
          tenants: [
            for (var i = 0; i < count; i++)
              tenant(id: 't$i', bed: String.fromCharCode(65 + i)),
          ],
          reservations: const [],
        );

    expect(
      roomOccupancyVisualState(calculate(0), roomStatus: 'available'),
      RoomOccupancyVisualState.empty,
    );
    expect(
      roomOccupancyVisualState(calculate(1), roomStatus: 'available'),
      RoomOccupancyVisualState.partiallyOccupied,
    );
    expect(
      roomOccupancyVisualState(calculate(6), roomStatus: 'available'),
      RoomOccupancyVisualState.fullyOccupied,
    );
  });

  test('bedspace model serializes stable location and state metadata', () {
    final createdAt = DateTime.utc(2026, 1, 2);
    final model = Bedspace.create(
      roomId: 'r1',
      roomNumber: 'Room 1',
      bunkNumber: 2,
      position: BedspacePosition.lower,
      legacyBedNumber: 'D',
      status: BedspaceStatus.pendingApplication,
      applicationId: 'app-2',
      createdAt: createdAt,
      claimExpiresAt: createdAt.add(const Duration(days: 7)),
    );

    final restored = Bedspace.fromMap(id: model.id, data: model.toMap());
    expect(restored.id, model.id);
    expect(restored.position, BedspacePosition.lower);
    expect(restored.status, BedspaceStatus.pendingApplication);
    expect(restored.applicationId, 'app-2');
    expect(restored.createdAt, createdAt);
  });
}

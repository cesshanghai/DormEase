import 'package:dormease/core/models.dart';
import 'package:dormease/core/room_bed_integrity.dart';
import 'package:flutter_test/flutter_test.dart';

Room _room({int capacity = 2, String status = 'available'}) => Room(
      id: 'room-1',
      roomNumber: '101',
      status: status,
      capacity: capacity,
      monthlyRate: 1000,
    );

Tenant _tenant(String id, String status, String? bed) => Tenant(
      id: id,
      fullName: id,
      username: '$id@example.com',
      status: status,
      roomId: 'room-1',
      bedNumber: bed,
    );

BedReservation _reservation({
  String id = 'room-1_b',
  String roomId = 'room-1',
  String bed = 'B',
  String tenantId = 'tenant-1',
}) =>
    BedReservation(
      id: id,
      roomId: roomId,
      bedNumber: bed,
      tenantId: tenantId,
    );

void main() {
  group('room and bed integrity rules', () {
    test('active tenants occupy their assigned bed', () {
      expect(
        bedHasActiveAssignment(
          roomId: 'room-1',
          bedNumber: 'A',
          tenants: [_tenant('tenant-1', 'active', 'A')],
          reservations: const [],
        ),
        isTrue,
      );
    });

    test('pending tenants occupy their assigned bed', () {
      expect(
        bedHasActiveAssignment(
          roomId: 'room-1',
          bedNumber: 'A',
          tenants: [_tenant('tenant-1', 'pending', 'A')],
          reservations: const [],
        ),
        isTrue,
      );
    });

    test('temporary-away tenants keep their assigned bed reserved', () {
      expect(
        availableBedLabels(
          room: _room(),
          tenants: [_tenant('tenant-1', 'temporary_away', 'A')],
          reservations: const [],
        ),
        ['B'],
      );
      expect(
        shouldReleaseBedReservation(
          nextTenantStatus: 'temporary_away',
          reservationOwnedByTenant: true,
        ),
        isFalse,
      );
    });

    test('an unconverted guest application does not reserve a bed', () {
      expect(
        availableBedLabels(
          room: _room(),
          tenants: const [],
          reservations: const [],
        ),
        ['A', 'B'],
      );
    });

    test('rooms with unknown status do not advertise available beds', () {
      expect(
        availableBedLabels(
          room: _room(status: 'unknown'),
          tenants: const [],
          reservations: const [],
        ),
        isEmpty,
      );
    });

    test('rooms with invalid capacity do not advertise assignable beds', () {
      expect(
        availableBedLabels(
          room: _room(capacity: 0),
          tenants: const [],
          reservations: const [],
        ),
        isEmpty,
      );
    });

    test('an occupied bed cannot be assigned again', () {
      expect(
        () => validateBedIsAvailable(
          roomId: 'room-1',
          bedNumber: 'b',
          tenants: [_tenant('tenant-1', 'active', 'B')],
          reservations: const [],
        ),
        throwsStateError,
      );
    });

    test('an existing reservation blocks a second assignment', () {
      expect(
        () => validateBedIsAvailable(
          roomId: 'room-1',
          bedNumber: 'B',
          tenants: const [],
          reservations: [_reservation()],
        ),
        throwsStateError,
      );
    });

    test('a nonexistent bed is rejected', () {
      expect(
        () => validateRoomBedAssignment(
          room: _room(),
          bedNumber: 'C',
          tenantStatus: 'active',
        ),
        throwsStateError,
      );
    });

    test('a bed outside current room capacity is rejected', () {
      expect(
        () => validateRoomBedAssignment(
          room: _room(capacity: 1),
          bedNumber: 'B',
          tenantStatus: 'active',
        ),
        throwsStateError,
      );
    });

    test('maintenance rooms cannot receive a tenant assignment', () {
      expect(
        () => validateRoomBedAssignment(
          room: _room(status: 'maintenance'),
          bedNumber: 'A',
          tenantStatus: 'active',
        ),
        throwsStateError,
      );
    });

    test('only the shared available room status accepts new assignments', () {
      expect(
        validateRoomBedAssignment(
          room: _room(status: 'available'),
          bedNumber: 'A',
          tenantStatus: 'active',
        ),
        'A',
      );
      expect(
        () => validateRoomBedAssignment(
          room: _room(status: 'closed'),
          bedNumber: 'A',
          tenantStatus: 'active',
        ),
        throwsStateError,
      );
    });

    test('an unchanged Maintenance assignment is retained for edits', () {
      expect(
        isUnchangedRoomBedAssignment(
          targetRoomId: 'room-1',
          targetBedNumber: 'A',
          existingRoomId: 'room-1',
          existingBedNumber: 'A',
          targetRoomCapacity: 2,
        ),
        isTrue,
      );
      expect(
        validateRoomBedAssignment(
          room: _room(status: 'maintenance'),
          bedNumber: 'A',
          tenantStatus: 'active',
          existingRoomId: 'room-1',
          existingBedNumber: 'A',
        ),
        'A',
      );
    });

    test('a new assignment to a Maintenance room is rejected', () {
      expect(
        () => validateRoomBedAssignment(
          room: _room(status: 'maintenance'),
          bedNumber: 'A',
          tenantStatus: 'active',
        ),
        throwsStateError,
      );
    });

    test('reassignment into a Maintenance room is rejected', () {
      expect(
        () => validateRoomBedAssignment(
          room: _room(status: 'maintenance'),
          bedNumber: 'A',
          tenantStatus: 'active',
          existingRoomId: 'room-2',
          existingBedNumber: 'B',
        ),
        throwsStateError,
      );
    });

    test('Inactive keeps the same assignment while releasing its claim', () {
      const originalRoomId = 'room-1';
      const originalBed = 'A';
      expect(
        isUnchangedRoomBedAssignment(
          targetRoomId: originalRoomId,
          targetBedNumber: originalBed,
          existingRoomId: originalRoomId,
          existingBedNumber: originalBed,
          targetRoomCapacity: 2,
        ),
        isTrue,
      );
      expect(
        shouldReleaseBedReservation(
          nextTenantStatus: 'inactive',
          reservationOwnedByTenant: true,
        ),
        isTrue,
      );
    });

    test('reassignment to an available room remains allowed', () {
      final availableRoom = Room(
        id: 'room-2',
        roomNumber: '102',
        status: 'available',
        capacity: 2,
        monthlyRate: 1000,
      );
      expect(
        validateRoomBedAssignment(
          room: availableRoom,
          bedNumber: 'B',
          tenantStatus: 'active',
          existingRoomId: 'room-1',
          existingBedNumber: 'A',
        ),
        'B',
      );
    });

    test('pending occupancy blocks room deletion', () {
      expect(
        roomHasActiveAssignments(
          roomId: 'room-1',
          tenants: [_tenant('tenant-1', 'pending', 'A')],
          reservations: const [],
        ),
        isTrue,
      );
    });

    test('an orphan reservation blocks room deletion and bed availability', () {
      final reservation = _reservation(tenantId: 'missing-tenant');
      expect(
        roomHasActiveAssignments(
          roomId: 'room-1',
          tenants: const [],
          reservations: [reservation],
        ),
        isTrue,
      );
      expect(
        availableBedLabels(
          room: _room(),
          tenants: const [],
          reservations: [reservation],
        ),
        ['A'],
      );
    });

    test('capacity cannot exclude any reserved bed label', () {
      expect(
        () => validateCapacityCoversBeds(1, ['B']),
        throwsStateError,
      );
      expect(() => validateCapacityCoversBeds(2, ['B']), returnsNormally);
    });

    test('capacity cannot exclude a pending tenant bed label', () {
      expect(
        () => validateCapacityCoversBeds(
          1,
          reservedBedLabels(
            roomId: 'room-1',
            tenants: [_tenant('tenant-1', 'pending', 'B')],
            reservations: const [],
          ),
        ),
        throwsStateError,
      );
    });

    test('reservation supplies a missing legacy tenant bed label once', () {
      final tenant = _tenant('tenant-1', 'active', null);
      final reservation = _reservation(tenantId: tenant.id);
      expect(
        roomAssignmentCount(
          roomId: 'room-1',
          tenants: [tenant],
          reservations: [reservation],
        ),
        1,
      );
      expect(
        reservedBedLabels(
          roomId: 'room-1',
          tenants: [tenant],
          reservations: [reservation],
        ),
        ['B'],
      );
    });

    test('unknown tenant assignment stays protected without a reservation', () {
      expect(
        reservedBedLabels(
          roomId: 'room-1',
          tenants: [_tenant('tenant-1', 'active', null)],
          reservations: const [],
        ),
        [''],
      );
    });

    test('inactive tenants do not reserve beds', () {
      expect(
        availableBedLabels(
          room: _room(),
          tenants: [_tenant('tenant-1', 'inactive', 'A')],
          reservations: const [],
        ),
        ['A', 'B'],
      );
    });

    test('changing an owner to inactive releases their reservation', () {
      expect(
        shouldReleaseBedReservation(
          nextTenantStatus: 'inactive',
          reservationOwnedByTenant: true,
        ),
        isTrue,
      );
      expect(
        shouldReleaseBedReservation(
          nextTenantStatus: 'active',
          reservationOwnedByTenant: true,
        ),
        isFalse,
      );
      expect(
        shouldReleaseBedReservation(
          nextTenantStatus: 'inactive',
          reservationOwnedByTenant: false,
        ),
        isFalse,
      );
    });
  });
}

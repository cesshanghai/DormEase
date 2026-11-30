import 'models.dart';

const reservingTenantStatuses = {'active', 'pending', 'temporary_away'};
const allowedTenantStatuses = {
  'active',
  'pending',
  'temporary_away',
  'moved_out',
  'inactive',
};

bool tenantReservesBed(Tenant tenant) =>
    reservingTenantStatuses.contains(tenant.status);

bool shouldReleaseBedReservation({
  required String nextTenantStatus,
  required bool reservationOwnedByTenant,
}) =>
    reservationOwnedByTenant &&
    !reservingTenantStatuses.contains(nextTenantStatus);

String? canonicalBedLabel(int capacity, String? requested) {
  final value = requested?.trim().toLowerCase();
  if (value == null || value.isEmpty) return null;
  for (final label in bedLabels(capacity)) {
    if (label.toLowerCase() == value) return label;
  }
  return null;
}

bool isUnchangedRoomBedAssignment({
  required String targetRoomId,
  required String targetBedNumber,
  required String? existingRoomId,
  required String? existingBedNumber,
  required int targetRoomCapacity,
}) {
  final targetBed = canonicalBedLabel(targetRoomCapacity, targetBedNumber);
  final existingBed = canonicalBedLabel(targetRoomCapacity, existingBedNumber);
  return existingRoomId == targetRoomId &&
      targetBed != null &&
      existingBed != null &&
      existingBed == targetBed;
}

void validateTenantStatus(String status) {
  if (!allowedTenantStatuses.contains(status)) {
    throw StateError('Tenant status "$status" is not allowed.');
  }
}

String validateRoomBedAssignment({
  required Room room,
  required String bedNumber,
  required String tenantStatus,
  String? existingRoomId,
  String? existingBedNumber,
}) {
  validateTenantStatus(tenantStatus);
  if (room.status != 'available' && room.status != 'maintenance') {
    throw StateError('The selected room has an invalid status.');
  }
  final bed = canonicalBedLabel(room.capacity, bedNumber);
  if (bed == null) {
    throw StateError('Bed $bedNumber is not valid for this room capacity.');
  }
  final isUnchangedAssignment = isUnchangedRoomBedAssignment(
    targetRoomId: room.id,
    targetBedNumber: bed,
    existingRoomId: existingRoomId,
    existingBedNumber: existingBedNumber,
    targetRoomCapacity: room.capacity,
  );
  if (room.status == 'maintenance' && !isUnchangedAssignment) {
    throw StateError('The selected room is under maintenance.');
  }
  return bed;
}

bool bedHasActiveAssignment({
  required String roomId,
  required String bedNumber,
  required Iterable<Tenant> tenants,
  required Iterable<BedReservation> reservations,
  String? excludingTenantId,
}) {
  final normalizedBed = bedNumber.trim().toLowerCase();
  return tenants.any((tenant) =>
          tenant.id != excludingTenantId &&
          tenantReservesBed(tenant) &&
          tenant.roomId == roomId &&
          (tenant.bedNumber ?? '').trim().toLowerCase() == normalizedBed) ||
      reservations.any((reservation) =>
          reservation.roomId == roomId &&
          reservation.bedNumber.trim().toLowerCase() == normalizedBed &&
          reservation.tenantId != excludingTenantId);
}

void validateBedIsAvailable({
  required String roomId,
  required String bedNumber,
  required Iterable<Tenant> tenants,
  required Iterable<BedReservation> reservations,
  String? excludingTenantId,
}) {
  if (bedHasActiveAssignment(
    roomId: roomId,
    bedNumber: bedNumber,
    tenants: tenants,
    reservations: reservations,
    excludingTenantId: excludingTenantId,
  )) {
    throw StateError('That bed is already assigned to another tenant.');
  }
}

List<String> availableBedLabels({
  required Room room,
  required Iterable<Tenant> tenants,
  required Iterable<BedReservation> reservations,
  String? excludingTenantId,
}) {
  if (room.status != 'available') return const [];
  return bedLabels(room.capacity)
      .where((bed) => !bedHasActiveAssignment(
            roomId: room.id,
            bedNumber: bed,
            tenants: tenants,
            reservations: reservations,
            excludingTenantId: excludingTenantId,
          ))
      .toList();
}

bool roomHasActiveAssignments({
  required String roomId,
  required Iterable<Tenant> tenants,
  required Iterable<BedReservation> reservations,
}) =>
    tenants.any(
        (tenant) => tenantReservesBed(tenant) && tenant.roomId == roomId) ||
    reservations.any((reservation) => reservation.roomId == roomId);

int roomAssignmentCount({
  required String roomId,
  required Iterable<Tenant> tenants,
  required Iterable<BedReservation> reservations,
}) {
  final claimedBeds = <String>{};
  final roomReservations = reservations
      .where((reservation) => reservation.roomId == roomId)
      .toList();
  for (final tenant in tenants.where(
      (tenant) => tenantReservesBed(tenant) && tenant.roomId == roomId)) {
    final bed = (tenant.bedNumber ?? '').trim().toLowerCase();
    // Older tenant profiles may omit bedNumber even though the reservation
    // still identifies the occupied bed. Count that tenant once, by the
    // persisted reservation, rather than inventing an additional unknown bed.
    if (bed.isEmpty &&
        roomReservations
            .any((reservation) => reservation.tenantId == tenant.id)) {
      continue;
    }
    claimedBeds.add(bed.isEmpty ? 'tenant:${tenant.id}' : 'bed:$bed');
  }
  for (final reservation in roomReservations) {
    final bed = reservation.bedNumber.trim().toLowerCase();
    claimedBeds.add(bed.isEmpty ? 'reservation:${reservation.id}' : 'bed:$bed');
  }
  return claimedBeds.length;
}

List<String> reservedBedLabels({
  required String roomId,
  required Iterable<Tenant> tenants,
  required Iterable<BedReservation> reservations,
}) {
  final roomReservations = reservations
      .where((reservation) => reservation.roomId == roomId)
      .toList();
  final labels = <String>[];
  for (final tenant in tenants.where(
      (tenant) => tenantReservesBed(tenant) && tenant.roomId == roomId)) {
    final bed = (tenant.bedNumber ?? '').trim();
    if (bed.isNotEmpty ||
        !roomReservations
            .any((reservation) => reservation.tenantId == tenant.id)) {
      // Keep an unknown assignment protected unless its persisted reservation
      // supplies the bed identity.
      labels.add(bed);
    }
  }
  labels.addAll(roomReservations.map((reservation) => reservation.bedNumber));
  return labels;
}

void validateCapacityCoversBeds(int capacity, Iterable<String> reservedBeds) {
  if (capacity < 1) throw StateError('Room capacity must be at least one bed.');
  final invalidBeds = reservedBeds
      .where((bed) => canonicalBedLabel(capacity, bed) == null)
      .toSet();
  if (invalidBeds.isNotEmpty) {
    throw StateError(
        'Capacity cannot be reduced; reserved bed(s) ${invalidBeds.join(', ')} would no longer exist.');
  }
}

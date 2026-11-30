import 'package:cloud_firestore/cloud_firestore.dart';

DateTime? parseFirestoreDate(dynamic value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value.trim());
  return null;
}

String firestoreString(Object? value, {String fallback = ''}) =>
    value is String ? value : fallback;

String? firestoreOptionalString(Object? value) =>
    value is String ? value : null;

String firestoreRoomStatus(Object? value) => value == 'available' ||
        value == 'maintenance'
    ? value as String
    : 'unknown';

int firestoreRoomCapacity(Object? value) {
  if (value is num && value.isFinite && value == value.roundToDouble()) {
    return value.toInt();
  }
  if (value is String) return int.tryParse(value.trim()) ?? 0;
  return 0;
}

String firestoreStaffStatus(Object? value) =>
    value == 'active' || value == 'inactive' ? value as String : 'unknown';

String firestoreTenantStatus(Object? value) => const {
      'active',
      'pending',
      'temporary_away',
      'inactive',
      'moved_out',
    }.contains(value)
        ? value as String
        : 'unknown';

String firestoreGuestApplicationStatus(Object? value) =>
    value == 'pending' ||
            value == 'move_in_confirmed' ||
            value == 'converted'
        ? value as String
        : 'unknown';

String firestoreMaintenanceStatus(Object? value) => const {
      'pending',
      'assigned',
      'in_progress',
      'pending_admin_verification',
      'correction_requested',
      'resolved',
    }.contains(value)
        ? value as String
        : 'unknown';

double firestoreNumber(Object? value, {double fallback = 0}) {
  final number = value is num
      ? value.toDouble()
      : value is String
          ? double.tryParse(value.trim())
          : null;
  return number != null && number.isFinite ? number : fallback;
}

double? firestoreOptionalNumber(Object? value) {
  final number = firestoreNumber(value, fallback: double.nan);
  return number.isFinite ? number : null;
}

int firestoreInteger(Object? value, {int fallback = 0}) {
  if (value is num && value.isFinite) return value.toInt();
  if (value is String) return int.tryParse(value.trim()) ?? fallback;
  return fallback;
}

int? firestoreOptionalInteger(Object? value) {
  if (value is num && value.isFinite) return value.toInt();
  if (value is String) return int.tryParse(value.trim());
  return null;
}

/// Reads legacy payment allocations that may have been stored as numeric
/// strings. If an older fully-paid bill has no allocation field, retain the
/// historic status-based fallback used by the backend billing helpers.
double firestorePaidAmount(
  Object? value, {
  required Object? billTotal,
  required Object? status,
}) =>
    firestoreOptionalNumber(value) ??
    (status == 'paid' ? firestoreNumber(billTotal) : 0);

double _num(dynamic v) => firestoreNumber(v);
String _s(dynamic v) => firestoreString(v);

/// Sort newest-first while keeping legacy records without a timestamp.
/// Firestore `orderBy` omits documents when the ordered field is absent.
void sortByOptionalDateDescending<T>(
  List<T> values,
  DateTime? Function(T value) dateOf,
) {
  values.sort((a, b) {
    final aDate = dateOf(a);
    final bDate = dateOf(b);
    if (aDate == null) return bDate == null ? 0 : 1;
    if (bDate == null) return -1;
    return bDate.compareTo(aDate);
  });
}

/// Bed labels: A, B, C ...
List<String> bedLabels(int capacity) => List.generate(
      capacity < 0 ? 0 : capacity,
      (i) => i < 26 ? String.fromCharCode(65 + i) : '${i + 1}',
    );

class AppUser {
  final String uid, username, fullName, role, onboardingStatus;
  final bool mustChangePassword;
  final bool tenantAccessDisabled;
  final String? contactNumber;
  final String? staffId;

  /// Admin's drawn receipt signature (JSON of strokes, see admin/signature_pad.dart).
  final String? signature;
  const AppUser({
    required this.uid,
    required this.username,
    required this.fullName,
    required this.role,
    required this.mustChangePassword,
    this.onboardingStatus = '',
    this.tenantAccessDisabled = false,
    this.contactNumber,
    this.staffId,
    this.signature,
  });

  factory AppUser.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? {};
    return AppUser(
      uid: d.id,
      username: _s(m['username']),
      fullName: _s(m['fullName']),
      role: m['role'] is String ? m['role'] as String : 'tenant',
      mustChangePassword: m['mustChangePassword'] == true,
      onboardingStatus: _s(m['onboardingStatus']),
      tenantAccessDisabled: m['tenantAccessDisabled'] == true,
      contactNumber: firestoreOptionalString(m['contactNumber']),
      staffId: firestoreOptionalString(m['staffId']),
      signature: firestoreOptionalString(m['signature']),
    );
  }

  String get firstName => fullName.trim().split(' ').first;
}

class Room {
  final String id, roomNumber, status;
  final int capacity;
  final double monthlyRate;
  const Room({
    required this.id,
    required this.roomNumber,
    required this.status,
    required this.capacity,
    required this.monthlyRate,
  });

  factory Room.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? {};
    return Room(
      id: d.id,
      roomNumber: _s(m['roomNumber']),
      status: firestoreRoomStatus(m['status']),
      capacity: firestoreRoomCapacity(m['capacity']),
      monthlyRate: _num(m['monthlyRate']),
    );
  }
}

class Tenant {
  final String id, fullName, username, status, onboardingStatus;
  final String? contactNumber, roomId, roomNumber, bedNumber;
  final DateTime? moveInDate;
  final DateTime? movedOutAt;

  /// Address: either picked from PSGC (province/city/barangay/street) or typed
  /// freely (then only [address] is filled).
  final String province, city, barangay, street, address;

  /// Emergency contact.
  final String emergencyName, emergencyRelationship, emergencyNumber;

  const Tenant({
    required this.id,
    required this.fullName,
    required this.username,
    required this.status,
    this.onboardingStatus = '',
    this.contactNumber,
    this.roomId,
    this.roomNumber,
    this.bedNumber,
    this.moveInDate,
    this.movedOutAt,
    this.province = '',
    this.city = '',
    this.barangay = '',
    this.street = '',
    this.address = '',
    this.emergencyName = '',
    this.emergencyRelationship = '',
    this.emergencyNumber = '',
  });

  factory Tenant.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? {};
    return Tenant(
      id: d.id,
      fullName: _s(m['fullName']),
      username: _s(m['username']),
      status: firestoreTenantStatus(m['status']),
      onboardingStatus: _s(m['onboardingStatus']),
      contactNumber: firestoreOptionalString(m['contactNumber']),
      roomId: firestoreOptionalString(m['roomId']),
      roomNumber: firestoreOptionalString(m['roomNumber']),
      bedNumber: firestoreOptionalString(m['bedNumber']),
      moveInDate: parseFirestoreDate(m['moveInDate']),
      movedOutAt: parseFirestoreDate(m['movedOutAt']),
      province: _s(m['province']),
      city: _s(m['city']),
      barangay: _s(m['barangay']),
      street: _s(m['street']),
      address: _s(m['address']),
      emergencyName: _s(m['emergencyName']),
      emergencyRelationship: _s(m['emergencyRelationship']),
      emergencyNumber: _s(m['emergencyNumber']),
    );
  }

  /// A real email can receive a password-reset link (username@dormease.app cannot).
  bool get hasRealEmail =>
      username.contains('@') && !username.endsWith('@dormease.app');

  /// "Zone 3, Luna Weste, Umingan, Pangasinan" (empty when nothing was saved).
  String get addressLine {
    if (address.trim().isNotEmpty) return address.trim();
    return [street, barangay, city, province]
        .where((e) => e.trim().isNotEmpty)
        .join(', ');
  }

  bool get hasEmergency =>
      emergencyName.trim().isNotEmpty || emergencyNumber.trim().isNotEmpty;
}

/// A persisted claim on a room bed. Reservation documents are the write-path
/// lock; they also keep orphaned claims visible so the UI can fail safely.
class BedReservation {
  final String id, roomId, bedNumber, tenantId;

  const BedReservation({
    required this.id,
    required this.roomId,
    required this.bedNumber,
    required this.tenantId,
  });

  factory BedReservation.fromDoc(
      DocumentSnapshot<Map<String, dynamic>> document) {
    final data = document.data() ?? const <String, dynamic>{};
    final roomId = _s(data['roomId']);
    final bedNumber = _s(data['bedNumber']).trim();
    final tenantId = _s(data['tenantId']);
    if (roomId.isEmpty || bedNumber.isEmpty || tenantId.isEmpty) {
      throw StateError(
          'Reservation ${document.id} has incomplete assignment data.');
    }
    if (document.id != '${roomId}_${bedNumber.toLowerCase()}') {
      throw StateError(
          'Reservation ${document.id} does not match its room and bed.');
    }
    return BedReservation(
      id: document.id,
      roomId: roomId,
      bedNumber: bedNumber,
      tenantId: tenantId,
    );
  }
}

/// A prospective tenant's account-free application. The login identifier is
/// captured as [email] but no Auth account exists until an admin confirms move-in.
class GuestApplication {
  final String id;
  final String fullName, email, status, conversionState, onboardingStatus;
  final String contactNumber, address;
  final String emergencyName, emergencyRelationship, emergencyNumber;
  final DateTime? submittedAt, moveInDate;
  final String? convertedTenantId;
  final String? convertedBy;

  const GuestApplication({
    required this.id,
    required this.fullName,
    required this.email,
    required this.status,
    required this.conversionState,
    this.onboardingStatus = '',
    required this.contactNumber,
    required this.address,
    required this.emergencyName,
    required this.emergencyRelationship,
    required this.emergencyNumber,
    this.submittedAt,
    this.moveInDate,
    this.convertedTenantId,
    this.convertedBy,
  });

  factory GuestApplication.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? {};
    return GuestApplication(
      id: d.id,
      fullName: _s(m['fullName']),
      email: _s(m['email']),
      status: firestoreGuestApplicationStatus(m['status']),
      conversionState: m['conversionState'] is String
          ? m['conversionState'] as String
          : 'not_started',
      onboardingStatus: _s(m['onboardingStatus']),
      contactNumber: _s(m['contactNumber']),
      address: _s(m['address']),
      emergencyName: _s(m['emergencyName']),
      emergencyRelationship: _s(m['emergencyRelationship']),
      emergencyNumber: _s(m['emergencyNumber']),
      submittedAt: parseFirestoreDate(m['submittedAt']),
      moveInDate: parseFirestoreDate(m['moveInDate']),
      convertedTenantId: firestoreOptionalString(m['convertedTenantId']),
      convertedBy: firestoreOptionalString(m['convertedBy']),
    );
  }
}

class StaffMember {
  final String id, fullName, position, status;
  final String? phone, authUid, accountEmail;
  final DateTime? hiredDate;
  final bool deletionPending;
  const StaffMember({
    required this.id,
    required this.fullName,
    required this.position,
    required this.status,
    this.phone,
    this.authUid,
    this.accountEmail,
    this.hiredDate,
    this.deletionPending = false,
  });

  factory StaffMember.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? {};
    return StaffMember(
      id: d.id,
      fullName: _s(m['fullName']),
      position: _s(m['position']),
      status: firestoreStaffStatus(m['status']),
      phone: firestoreOptionalString(m['phone']),
      authUid: firestoreOptionalString(m['authUid']),
      accountEmail: firestoreOptionalString(m['accountEmail']),
      hiredDate: parseFirestoreDate(m['hiredDate']),
      deletionPending: m['deletionState'] == 'pending',
    );
  }
}

enum BillState {
  due,
  gracePeriod,
  partiallyPaid,
  overdue,
  overduePartiallyPaid,
  awaiting,
  paid
}

/// A bill is a payments row: it exists first, the tenant only attaches proof to it.
class Bill {
  final String id, tenantId, tenantName, roomNumber, month, status;
  final String? periodStart, periodEnd, billingCycleId;
  final int? billingAnchorDay;
  final double amount, lateFee, rentPaid, lateFeePaid;
  final double? proofAmount;
  final int overdueDays;
  final DateTime dueDate;
  final DateTime? paymentDate, proofSubmittedAt, reminderSentAt;
  final String? paymentMethod,
      proofUrl,
      rejectionReason,
      reminderMessage,
      notes,
      address;
  final bool hasProof;

  /// Official Receipt number (assigned the first time the receipt is opened).
  final int? receiptNo;

  const Bill({
    required this.id,
    required this.tenantId,
    required this.tenantName,
    required this.roomNumber,
    required this.month,
    required this.status,
    this.periodStart,
    this.periodEnd,
    this.billingCycleId,
    this.billingAnchorDay,
    required this.amount,
    required this.lateFee,
    this.rentPaid = 0,
    this.lateFeePaid = 0,
    this.proofAmount,
    this.overdueDays = 0,
    required this.dueDate,
    required this.hasProof,
    this.paymentDate,
    this.proofSubmittedAt,
    this.reminderSentAt,
    this.paymentMethod,
    this.proofUrl,
    this.rejectionReason,
    this.reminderMessage,
    this.notes,
    this.address,
    this.receiptNo,
  });

  factory Bill.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? {};
    return Bill(
      id: d.id,
      tenantId: _s(m['tenantId']),
      tenantName: _s(m['tenantName']),
      roomNumber: _s(m['roomNumber']),
      month: _s(m['month']),
      status: firestoreMaintenanceStatus(m['status']),
      periodStart: firestoreOptionalString(m['periodStart']),
      periodEnd: firestoreOptionalString(m['periodEnd']),
      billingCycleId: firestoreOptionalString(m['billingCycleId']),
      billingAnchorDay: firestoreOptionalInteger(m['billingAnchorDay']),
      amount: _num(m['amount']),
      lateFee: _num(m['lateFee']),
      rentPaid: firestorePaidAmount(
        m['rentPaid'],
        billTotal: m['amount'],
        status: m['status'],
      ),
      lateFeePaid: firestorePaidAmount(
        m['lateFeePaid'],
        billTotal: m['lateFee'],
        status: m['status'],
      ),
      proofAmount: firestoreOptionalNumber(m['proofAmount']),
      overdueDays: firestoreInteger(m['overdueDays']),
      dueDate: parseFirestoreDate(m['dueDate']) ?? DateTime.now(),
      hasProof: m['hasProof'] == true,
      paymentDate: parseFirestoreDate(m['paymentDate']),
      proofSubmittedAt: parseFirestoreDate(m['proofSubmittedAt']),
      reminderSentAt: parseFirestoreDate(m['reminderSentAt']),
      paymentMethod: firestoreOptionalString(m['paymentMethod']),
      proofUrl: firestoreOptionalString(m['proofUrl']),
      rejectionReason: firestoreOptionalString(m['rejectionReason']),
      reminderMessage: firestoreOptionalString(m['reminderMessage']),
      notes: firestoreOptionalString(m['notes']),
      address: firestoreOptionalString(m['address']),
      receiptNo: firestoreOptionalInteger(m['receiptNo']),
    );
  }

  bool get isPaid => status == 'paid';

  /// Matches the state shown across Admin and Tenant screens. The status field
  /// remains available for operations that require an explicitly paid record.
  bool get isSettled => isPaid || outstandingBalance <= 0;

  BillState get state {
    if (isSettled) return BillState.paid;
    if (hasProof) return BillState.awaiting;
    if (overdueDays > 7) {
      return amountPaid > 0
          ? BillState.overduePartiallyPaid
          : BillState.overdue;
    }
    if (amountPaid > 0) return BillState.partiallyPaid;
    if (overdueDays > 0) return BillState.gracePeriod;
    return BillState.due;
  }

  int get daysLate => overdueDays;

  double get amountPaid => rentPaid + lateFeePaid;

  double get rentOutstanding =>
      (amount - rentPaid).clamp(0, double.infinity).toDouble();

  double get lateFeeOutstanding =>
      (lateFee - lateFeePaid).clamp(0, double.infinity).toDouble();

  double get verifiedPaymentAmount => amountPaid;

  double get outstandingBalance => isPaid
      ? 0
      : (rentOutstanding + lateFeeOutstanding)
          .clamp(0, double.infinity)
          .toDouble();
}

/// The bill the resident must act on: the oldest unpaid one.
Bill? openBill(List<Bill> bills) {
  final unpaid = bills.where((b) => !b.isSettled).toList()
    ..sort((a, b) => a.dueDate.compareTo(b.dueDate));
  return unpaid.isEmpty ? null : unpaid.first;
}

String announcementAudienceFromValue(Object? value) =>
    value is String && const {'public', 'tenants', 'guests'}.contains(value)
        ? value
        : 'unspecified';

class Announcement {
  final String id, title, message;
  final String? imageUrl;

  /// 'public' (everyone), 'tenants' (private: logged-in residents only),
  /// 'guests' (visitors only), or 'unspecified' for legacy/invalid values.
  /// Unspecified announcements remain hidden from non-Admin readers until an
  /// Admin explicitly selects an audience.
  final String audience;
  final DateTime? postedAt;
  const Announcement({
    required this.id,
    required this.title,
    required this.message,
    this.audience = 'public',
    this.postedAt,
    this.imageUrl,
  });

  factory Announcement.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? {};
    return Announcement(
      id: d.id,
      title: _s(m['title']),
      message: _s(m['message']),
      audience: announcementAudienceFromValue(m['audience']),
      postedAt: parseFirestoreDate(m['postedAt']),
      imageUrl: m['imageUrl'] is String && (m['imageUrl'] as String).isNotEmpty
          ? m['imageUrl'] as String
          : null,
    );
  }
}

class Maintenance {
  final String id,
      tenantId,
      tenantName,
      roomNumber,
      category,
      description,
      status;
  final String? aiSuggested, photoUrl, assignedTo, assignedName;
  final String? completionNotes, completionPhotoUrl, adminFeedback;
  final DateTime? createdAt, resolvedAt, completionSubmittedAt, workStartedAt;

  /// 'urgent' or 'routine' (resident reports are routine).
  final String priority;

  /// True for work orders logged by staff (not reported through a tenant's app).
  final bool internal;
  const Maintenance({
    required this.id,
    required this.tenantId,
    required this.tenantName,
    required this.roomNumber,
    required this.category,
    required this.description,
    required this.status,
    this.aiSuggested,
    this.photoUrl,
    this.assignedTo,
    this.assignedName,
    this.completionNotes,
    this.completionPhotoUrl,
    this.adminFeedback,
    this.createdAt,
    this.resolvedAt,
    this.completionSubmittedAt,
    this.workStartedAt,
    this.priority = 'routine',
    this.internal = false,
  });

  factory Maintenance.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? {};
    return Maintenance(
      id: d.id,
      tenantId: _s(m['tenantId']),
      tenantName: _s(m['tenantName']),
      roomNumber: _s(m['roomNumber']),
      category: _s(m['category']),
      description: _s(m['description']),
      status: m['status'] is String ? m['status'] as String : 'pending',
      aiSuggested: firestoreOptionalString(m['aiSuggested']),
      photoUrl: firestoreOptionalString(m['photoUrl']),
      assignedTo: firestoreOptionalString(m['assignedTo']),
      assignedName: firestoreOptionalString(m['assignedName']),
      completionNotes: firestoreOptionalString(m['completionNotes']),
      completionPhotoUrl: firestoreOptionalString(m['completionPhotoUrl']),
      adminFeedback: firestoreOptionalString(m['adminFeedback']),
      createdAt: parseFirestoreDate(m['createdAt']),
      resolvedAt: parseFirestoreDate(m['resolvedAt']),
      completionSubmittedAt: parseFirestoreDate(m['completionSubmittedAt']),
      workStartedAt: parseFirestoreDate(m['workStartedAt']),
      priority: m['priority'] == 'urgent' ? 'urgent' : 'routine',
      internal: m['internal'] == true,
    );
  }

  String get ticket =>
      'MR-${id.substring(0, id.length < 5 ? id.length : 5).toUpperCase()}';

  String get statusLabel => switch (status) {
        'pending' => 'Pending',
        'assigned' => 'Assigned',
        'in_progress' => 'In Progress',
        'pending_admin_verification' => 'Awaiting Admin Review',
        'correction_requested' => 'Correction Requested',
        'resolved' => 'Resolved',
        _ => 'Status Unavailable',
      };
}

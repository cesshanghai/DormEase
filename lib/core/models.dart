import 'package:cloud_firestore/cloud_firestore.dart';

DateTime? _dt(dynamic v) => v is Timestamp ? v.toDate() : null;
double _num(dynamic v) => v is num ? v.toDouble() : 0;
String _s(dynamic v) => v is String ? v : '';

/// Bed labels: A, B, C ...
List<String> bedLabels(int capacity) => List.generate(
      capacity < 0 ? 0 : capacity,
      (i) => i < 26 ? String.fromCharCode(65 + i) : '${i + 1}',
    );

class AppUser {
  final String uid, username, fullName, role;
  final bool mustChangePassword;
  final String? contactNumber;

  /// Admin's drawn receipt signature (JSON of strokes, see admin/signature_pad.dart).
  final String? signature;
  const AppUser({
    required this.uid,
    required this.username,
    required this.fullName,
    required this.role,
    required this.mustChangePassword,
    this.contactNumber,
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
      contactNumber: m['contactNumber'] as String?,
      signature: m['signature'] as String?,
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
      status: m['status'] is String ? m['status'] as String : 'available',
      capacity: (m['capacity'] as num?)?.toInt() ?? 1,
      monthlyRate: _num(m['monthlyRate']),
    );
  }
}

class Tenant {
  final String id, fullName, username, status;
  final String? contactNumber, roomId, roomNumber, bedNumber;
  final DateTime? moveInDate;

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
    this.contactNumber,
    this.roomId,
    this.roomNumber,
    this.bedNumber,
    this.moveInDate,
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
      status: m['status'] is String ? m['status'] as String : 'active',
      contactNumber: m['contactNumber'] as String?,
      roomId: m['roomId'] as String?,
      roomNumber: m['roomNumber'] as String?,
      bedNumber: m['bedNumber'] as String?,
      moveInDate: _dt(m['moveInDate']),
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

class StaffMember {
  final String id, fullName, position, status;
  final String? phone;
  final DateTime? hiredDate;
  const StaffMember({
    required this.id,
    required this.fullName,
    required this.position,
    required this.status,
    this.phone,
    this.hiredDate,
  });

  factory StaffMember.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? {};
    return StaffMember(
      id: d.id,
      fullName: _s(m['fullName']),
      position: _s(m['position']),
      status: m['status'] is String ? m['status'] as String : 'active',
      phone: m['phone'] as String?,
      hiredDate: _dt(m['hiredDate']),
    );
  }
}

enum BillState { due, overdue, awaiting, paid }

/// A bill is a payments row: it exists first, the tenant only attaches proof to it.
class Bill {
  final String id, tenantId, tenantName, roomNumber, month, status;
  final double amount, lateFee;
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
    required this.amount,
    required this.lateFee,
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
      status: m['status'] is String ? m['status'] as String : 'pending',
      amount: _num(m['amount']),
      lateFee: _num(m['lateFee']),
      dueDate: _dt(m['dueDate']) ?? DateTime.now(),
      hasProof: m['hasProof'] == true,
      paymentDate: _dt(m['paymentDate']),
      proofSubmittedAt: _dt(m['proofSubmittedAt']),
      reminderSentAt: _dt(m['reminderSentAt']),
      paymentMethod: m['paymentMethod'] as String?,
      proofUrl: m['proofUrl'] as String?,
      rejectionReason: m['rejectionReason'] as String?,
      reminderMessage: m['reminderMessage'] as String?,
      notes: m['notes'] as String?,
      address: m['address'] as String?,
      receiptNo: (m['receiptNo'] as num?)?.toInt(),
    );
  }

  bool get isPaid => status == 'paid';

  /// Due / Overdue / Awaiting verification / Paid
  BillState get state {
    if (isPaid) return BillState.paid;
    if (hasProof) return BillState.awaiting;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return dueDate.isBefore(today) ? BillState.overdue : BillState.due;
  }

  int get daysLate {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final d = DateTime(dueDate.year, dueDate.month, dueDate.day);
    return today.difference(d).inDays;
  }
}

/// The bill the resident must act on: the oldest unpaid one.
Bill? openBill(List<Bill> bills) {
  final unpaid = bills.where((b) => !b.isPaid).toList()
    ..sort((a, b) => a.dueDate.compareTo(b.dueDate));
  return unpaid.isEmpty ? null : unpaid.first;
}

class Announcement {
  final String id, title, message;

  /// 'public' (everyone), 'tenants' (private: logged-in residents only)
  /// or 'guests' (visitors only). Old announcements without it count as public.
  final String audience;
  final DateTime? postedAt;
  const Announcement({
    required this.id,
    required this.title,
    required this.message,
    this.audience = 'public',
    this.postedAt,
  });

  factory Announcement.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? {};
    return Announcement(
      id: d.id,
      title: _s(m['title']),
      message: _s(m['message']),
      audience: m['audience'] is String ? m['audience'] as String : 'public',
      postedAt: _dt(m['postedAt']),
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
  final DateTime? createdAt, resolvedAt;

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
    this.createdAt,
    this.resolvedAt,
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
      aiSuggested: m['aiSuggested'] as String?,
      photoUrl: m['photoUrl'] as String?,
      assignedTo: m['assignedTo'] as String?,
      assignedName: m['assignedName'] as String?,
      createdAt: _dt(m['createdAt']),
      resolvedAt: _dt(m['resolvedAt']),
      priority: m['priority'] == 'urgent' ? 'urgent' : 'routine',
      internal: m['internal'] == true,
    );
  }

  String get ticket =>
      'MR-${id.substring(0, id.length < 5 ? id.length : 5).toUpperCase()}';
}

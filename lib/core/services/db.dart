import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:intl/intl.dart';

import '../models.dart';
import 'auth_service.dart';

/// Thrown when a tenant cannot be deleted because bills already exist for them.
class TenantHasBillsException implements Exception {}

/// Thrown when a manual payment is recorded for a month that is already paid.
class BillAlreadyPaidException implements Exception {}

/// All Firestore access. firestore.rules is what really enforces who may do what,
/// so a modified client cannot bypass the billing rules.
class Db {
  static final FirebaseFirestore _db = FirebaseFirestore.instance;
  static CollectionReference<Map<String, dynamic>> _c(String name) =>
      _db.collection(name);

  // ---------------------------------------------------------------- streams
  static Stream<Tenant?> tenantProfile(String uid) => _c('tenants')
      .doc(uid)
      .snapshots()
      .map((d) => d.exists ? Tenant.fromDoc(d) : null);

  static Stream<List<Bill>> tenantBills(String uid) =>
      _c('bills').where('tenantId', isEqualTo: uid).snapshots().map((s) {
        final list = s.docs.map((d) => Bill.fromDoc(d)).toList();
        list.sort((a, b) => a.dueDate.compareTo(b.dueDate));
        return list;
      });

  static Stream<List<Bill>> allBills() => _c('bills')
      .orderBy('dueDate', descending: true)
      .snapshots()
      .map((s) => s.docs.map((d) => Bill.fromDoc(d)).toList());

  static Stream<List<Room>> rooms() => _c('rooms').snapshots().map((s) {
        final list = s.docs.map((d) => Room.fromDoc(d)).toList();
        list.sort((a, b) => a.roomNumber.compareTo(b.roomNumber));
        return list;
      });

  static Stream<List<Tenant>> tenants() => _c('tenants').snapshots().map((s) {
        final list = s.docs.map((d) => Tenant.fromDoc(d)).toList();
        list.sort((a, b) => a.fullName.compareTo(b.fullName));
        return list;
      });

  static Stream<List<StaffMember>> staff() => _c('staff').snapshots().map((s) {
        final list = s.docs.map((d) => StaffMember.fromDoc(d)).toList();
        list.sort((a, b) => a.fullName.compareTo(b.fullName));
        return list;
      });

  /// Everything, for the admin page.
  static Stream<List<Announcement>> allAnnouncements() => _c('announcements')
      .orderBy('postedAt', descending: true)
      .snapshots()
      .map((s) => s.docs.map((d) => Announcement.fromDoc(d)).toList());

  /// What a logged-in resident sees: Public + Private (not "Guests only").
  static Stream<List<Announcement>> announcements() => allAnnouncements()
      .map((list) => list.where((a) => a.audience != 'guests').toList());

  /// A resident's own reports only (the rules do not let a resident list everyone's).
  static Stream<List<Maintenance>> tenantMaintenance(String uid) =>
      _c('maintenance').where('tenantId', isEqualTo: uid).snapshots().map((s) {
        final list = s.docs.map((d) => Maintenance.fromDoc(d)).toList();
        list.sort((a, b) => (b.createdAt ?? DateTime(2000))
            .compareTo(a.createdAt ?? DateTime(2000)));
        return list;
      });

  static Stream<List<Maintenance>> allMaintenance() => _c('maintenance')
      .orderBy('createdAt', descending: true)
      .snapshots()
      .map((s) => s.docs.map((d) => Maintenance.fromDoc(d)).toList());

  // ------------------------------------------------------- billing (admin)
  /// One bill per Active resident: amount = room rate, Pending, no method, no proof.
  /// Skips residents who move in after that month, and anyone already billed that month.
  static Future<({int created, int skipped})> generateBilling(
      DateTime month, DateTime dueDate) async {
    final monthKey = DateFormat('yyyy-MM').format(month);
    final endOfMonth = DateTime(month.year, month.month + 1, 0, 23, 59, 59);

    final tenants =
        await _c('tenants').where('status', isEqualTo: 'active').get();
    final rooms = await _c('rooms').get();
    final rate = {
      for (final r in rooms.docs)
        r.id: ((r.data()['monthlyRate'] ?? 0) as num).toDouble()
    };
    final existing =
        await _c('bills').where('month', isEqualTo: monthKey).get();
    final billed =
        existing.docs.map((d) => d.data()['tenantId'] as String).toSet();

    final batch = _db.batch();
    var created = 0;
    var skipped = 0;
    for (final t in tenants.docs) {
      final data = t.data();
      final roomId = data['roomId'] as String?;
      final moveIn = (data['moveInDate'] as Timestamp?)?.toDate();
      final movedInLater = moveIn != null && moveIn.isAfter(endOfMonth);
      if (roomId == null ||
          !rate.containsKey(roomId) ||
          billed.contains(t.id) ||
          movedInLater) {
        skipped++;
        continue;
      }
      // Fixed id = tenant + month, so a duplicate bill is impossible.
      batch.set(_c('bills').doc('${t.id}_$monthKey'), {
        'tenantId': t.id,
        'tenantName': data['fullName'],
        'roomNumber': data['roomNumber'] ?? '',
        'month': monthKey,
        'amount': rate[roomId],
        'lateFee': 0,
        'dueDate': Timestamp.fromDate(
            DateTime(dueDate.year, dueDate.month, dueDate.day)),
        'status': 'pending',
        'paymentMethod': null,
        'hasProof': false,
        'proofUrl': null,
        'rejectionReason': null,
        'createdAt': FieldValue.serverTimestamp(),
      });
      created++;
    }
    if (created > 0) await batch.commit();
    return (created: created, skipped: skipped);
  }

  static Future<void> verify(Bill b, String adminUid) =>
      _c('bills').doc(b.id).update({
        'status': 'paid',
        'paymentDate': FieldValue.serverTimestamp(),
        'verifiedBy': adminUid,
        'rejectionReason': null,
      });

  /// Reject: proof cleared, status stays pending, so the bill is back to Due.
  static Future<void> reject(Bill b, String reason) =>
      _c('bills').doc(b.id).update({
        'hasProof': false,
        'proofUrl': null,
        'paymentMethod': null,
        'status': 'pending',
        'rejectionReason': reason,
      });

  /// Cash: marks the resident's EXISTING bill as paid. Never creates a new row.
  static Future<void> recordCash(Bill b, String adminUid) =>
      _c('bills').doc(b.id).update({
        'status': 'paid',
        'paymentMethod': 'Cash',
        'paymentDate': FieldValue.serverTimestamp(),
        'verifiedBy': adminUid,
        'rejectionReason': null,
      });

  /// Front-desk payment. Uses the SAME bill id as Generate Billing (tenant + month),
  /// so it never creates a duplicate: an unpaid bill is marked Paid, a missing one is created as Paid.
  /// Pass [billId] to edit/pay one specific existing bill.
  static Future<void> recordManualPayment({
    required Tenant tenant,
    required double amount,
    required double lateFee,
    required DateTime dueDate,
    required DateTime paymentDate,
    required String method,
    required String address,
    required String notes,
    required String? receiptUrl,
    required String adminUid,
    String? billId,
  }) async {
    final due = DateTime(dueDate.year, dueDate.month, dueDate.day);
    final monthKey = DateFormat('yyyy-MM').format(due);
    final ref = _c('bills').doc(billId ?? '${tenant.id}_$monthKey');
    final snap = await ref.get();

    final data = <String, dynamic>{
      'amount': amount,
      'lateFee': lateFee,
      'dueDate': Timestamp.fromDate(due),
      'status': 'paid',
      'paymentMethod': method,
      'paymentDate': Timestamp.fromDate(
          DateTime(paymentDate.year, paymentDate.month, paymentDate.day)),
      'verifiedBy': adminUid,
      'rejectionReason': null,
      'address': address.trim(),
      'notes': notes.trim(),
      'manual': true,
    };
    if (receiptUrl != null) {
      data['hasProof'] = true;
      data['proofUrl'] = receiptUrl;
    }

    if (snap.exists) {
      if (billId == null && snap.data()?['status'] == 'paid') {
        throw BillAlreadyPaidException();
      }
      await ref.update(data);
    } else {
      await ref.set({
        ...data,
        'tenantId': tenant.id,
        'tenantName': tenant.fullName,
        'roomNumber': tenant.roomNumber ?? '',
        'month': monthKey,
        'hasProof': receiptUrl != null,
        'proofUrl': receiptUrl,
        'createdAt': FieldValue.serverTimestamp(),
      });
    }
  }

  /// Official Receipt number. Assigned once (first time the receipt is opened) from a
  /// counter in `counters/receipt`, so numbers are unique and never change.
  /// To continue from your printed booklet, set `counters/receipt.last` in Firestore.
  static Future<int> ensureReceiptNo(Bill b) async {
    if (b.receiptNo != null) return b.receiptNo!;
    final counter = _c('counters').doc('receipt');
    final bill = _c('bills').doc(b.id);
    return _db.runTransaction<int>((tx) async {
      final billSnap = await tx.get(bill);
      final existing = billSnap.data()?['receiptNo'];
      if (existing is num) return existing.toInt();
      final counterSnap = await tx.get(counter);
      final next = ((counterSnap.data()?['last'] as num?)?.toInt() ?? 0) + 1;
      tx.set(counter, {'last': next});
      tx.update(bill, {'receiptNo': next});
      return next;
    });
  }

  static Future<void> sendReminder(Bill b, String message) =>
      _c('bills').doc(b.id).update({
        'reminderMessage': message,
        'reminderSentAt': FieldValue.serverTimestamp(),
      });

  static Future<void> deleteBill(String id) => _c('bills').doc(id).delete();

  // ---------------------------------------------------------- tenant upload
  /// Attaches the Cloudinary URL to an existing bill. The rules reject this when
  /// there is no open bill, so "Walang kailangang bayaran ngayon" is enforced server-side.
  static Future<void> uploadProof(String billId, String imageUrl) =>
      _c('bills').doc(billId).update({
        'hasProof': true,
        'proofUrl': imageUrl,
        'paymentMethod': 'GCash',
        'proofSubmittedAt': FieldValue.serverTimestamp(),
        'rejectionReason': null,
      });

  // ------------------------------------------------------------ maintenance
  static Future<String> submitMaintenance({
    required Tenant tenant,
    required String category,
    required String? aiSuggested,
    required String description,
    required String photoUrl,
  }) async {
    final ref = _c('maintenance').doc();
    await ref.set({
      'tenantId': tenant.id,
      'tenantName': tenant.fullName,
      'roomNumber': tenant.roomNumber ?? '',
      'category': category,
      'aiSuggested': aiSuggested,
      'description': description,
      'photoUrl': photoUrl,
      'status': 'pending',
      'createdAt': FieldValue.serverTimestamp(),
    });
    return 'MR-${ref.id.substring(0, 5).toUpperCase()}';
  }

  /// Work order logged by the admin (staff observation, walk-in report, scheduled upkeep).
  /// [reporter] == null means "Staff observation (Internal)"; the doc is then filed under the admin's uid.
  static Future<String> logWorkOrder({
    required Room room,
    required Tenant? reporter,
    required String adminUid,
    required String adminName,
    required String category,
    required String priority,
    required String description,
    required String? photoUrl,
    required StaffMember? assignee,
  }) async {
    final ref = _c('maintenance').doc();
    await ref.set({
      'tenantId': reporter?.id ?? adminUid,
      'tenantName': reporter?.fullName ?? adminName,
      'internal': reporter == null,
      'roomNumber': room.roomNumber,
      'category': category,
      'priority': priority,
      'aiSuggested': null,
      'description': description.trim(),
      'photoUrl': photoUrl,
      'status': assignee == null ? 'pending' : 'in_progress',
      'assignedTo': assignee?.id,
      'assignedName': assignee?.fullName,
      'createdAt': FieldValue.serverTimestamp(),
    });
    return 'MR-${ref.id.substring(0, 5).toUpperCase()}';
  }

  static Future<void> assignMaintenance(String id, StaffMember s) =>
      _c('maintenance').doc(id).update({
        'assignedTo': s.id,
        'assignedName': s.fullName,
        'status': 'in_progress',
      });

  static Future<void> resolveMaintenance(String id) =>
      _c('maintenance').doc(id).update({
        'status': 'resolved',
        'resolvedAt': FieldValue.serverTimestamp(),
      });

  static Future<void> deleteMaintenance(String id) =>
      _c('maintenance').doc(id).delete();

  // ------------------------------------------------------- admin management
  /// [audience]: 'public' (everyone), 'tenants' (private) or 'guests' (visitors only).
  static Future<void> addAnnouncement(String title, String message,
          {String audience = 'public'}) =>
      _c('announcements').add({
        'title': title,
        'message': message,
        'audience': audience,
        'postedAt': FieldValue.serverTimestamp(),
      });

  static Future<void> deleteAnnouncement(String id) =>
      _c('announcements').doc(id).delete();

  static Future<void> addRoom({
    required String roomNumber,
    required int capacity,
    required double monthlyRate,
    required String status,
  }) =>
      _c('rooms').add({
        'roomNumber': roomNumber,
        'capacity': capacity,
        'monthlyRate': monthlyRate,
        'status': status,
      });

  /// Edits a room. Tenants keep a copy of the room number, so if it changed
  /// the copies are updated in the same batch.
  static Future<void> updateRoom({
    required String id,
    required String roomNumber,
    required int capacity,
    required double monthlyRate,
    required String status,
  }) async {
    final batch = _db.batch();
    batch.update(_c('rooms').doc(id), {
      'roomNumber': roomNumber,
      'capacity': capacity,
      'monthlyRate': monthlyRate,
      'status': status,
    });
    final tenants = await _c('tenants').where('roomId', isEqualTo: id).get();
    for (final t in tenants.docs) {
      batch.update(t.reference, {'roomNumber': roomNumber});
    }
    await batch.commit();
  }

  static Future<void> deleteRoom(String id) => _c('rooms').doc(id).delete();

  /// "Zone 3, Luna Weste, Umingan, Pangasinan"
  static String buildAddress(
          {String street = '',
          String barangay = '',
          String city = '',
          String province = ''}) =>
      [street, barangay, city, province]
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .join(', ');

  /// Fields shared by "add" and "edit" tenant.
  static Map<String, dynamic> _tenantFields({
    required String fullName,
    required String contactNumber,
    required Room room,
    required String bed,
    required DateTime? moveIn,
    required String status,
    required String province,
    required String city,
    required String barangay,
    required String street,
    required String address,
    required String emergencyName,
    required String emergencyRelationship,
    required String emergencyNumber,
  }) =>
      {
        'fullName': fullName.trim(),
        'contactNumber': contactNumber.trim(),
        'roomId': room.id,
        'roomNumber': room.roomNumber,
        'bedNumber': bed,
        'moveInDate': moveIn == null ? null : Timestamp.fromDate(moveIn),
        'status': status,
        'province': province.trim(),
        'city': city.trim(),
        'barangay': barangay.trim(),
        'street': street.trim(),
        'address': address.trim(),
        'emergencyName': emergencyName.trim(),
        'emergencyRelationship': emergencyRelationship.trim(),
        'emergencyNumber': emergencyNumber.trim(),
      };

  /// Creates the login (without logging the admin out), then the profile documents.
  static Future<void> createTenant({
    required String fullName,
    required String loginId,
    required String password,
    required String contactNumber,
    required Room room,
    required String bed,
    required DateTime? moveIn,
    String status = 'active',
    String province = '',
    String city = '',
    String barangay = '',
    String street = '',
    String address = '',
    String emergencyName = '',
    String emergencyRelationship = '',
    String emergencyNumber = '',
  }) async {
    final uid = await AuthService.createLogin(loginId, password);
    final id = loginId.trim().toLowerCase();
    final batch = _db.batch();
    batch.set(_c('users').doc(uid), {
      'username': id,
      'fullName': fullName.trim(),
      'role': 'tenant',
      'contactNumber': contactNumber.trim(),
      'mustChangePassword': true,
      'createdAt': FieldValue.serverTimestamp(),
    });
    batch.set(_c('tenants').doc(uid), {
      ..._tenantFields(
        fullName: fullName,
        contactNumber: contactNumber,
        room: room,
        bed: bed,
        moveIn: moveIn,
        status: status,
        province: province,
        city: city,
        barangay: barangay,
        street: street,
        address: address,
        emergencyName: emergencyName,
        emergencyRelationship: emergencyRelationship,
        emergencyNumber: emergencyNumber,
      ),
      'username': id,
      'createdAt': FieldValue.serverTimestamp(),
    });
    await batch.commit();
  }

  /// Edit a tenant. The username (the login) cannot be changed.
  static Future<void> updateTenant(
    String id, {
    required String fullName,
    required String contactNumber,
    required Room room,
    required String bed,
    required DateTime? moveIn,
    required String status,
    String province = '',
    String city = '',
    String barangay = '',
    String street = '',
    String address = '',
    String emergencyName = '',
    String emergencyRelationship = '',
    String emergencyNumber = '',
  }) async {
    final batch = _db.batch();
    batch.update(
      _c('tenants').doc(id),
      _tenantFields(
        fullName: fullName,
        contactNumber: contactNumber,
        room: room,
        bed: bed,
        moveIn: moveIn,
        status: status,
        province: province,
        city: city,
        barangay: barangay,
        street: street,
        address: address,
        emergencyName: emergencyName,
        emergencyRelationship: emergencyRelationship,
        emergencyNumber: emergencyNumber,
      ),
    );
    batch.update(_c('users').doc(id),
        {'fullName': fullName.trim(), 'contactNumber': contactNumber.trim()});
    await batch.commit();
  }

  /// Permanently removes a tenant: their sign-in (through the `deleteTenantAccount`
  /// Cloud Function), their bills/payments, their maintenance requests and their profile.
  /// Returns false when the sign-in could not be removed (e.g. the function is not
  /// deployed yet); everything else is still deleted.
  static Future<bool> deleteTenant(String id) async {
    var accountRemoved = true;
    try {
      await FirebaseFunctions.instance
          .httpsCallable('deleteTenantAccount')
          .call<Map<Object?, Object?>>({'tenantId': id});
    } catch (_) {
      accountRemoved = false;
    }

    final refs = <DocumentReference>[];
    for (final col in const ['bills', 'maintenance']) {
      final q = await _c(col).where('tenantId', isEqualTo: id).get();
      refs.addAll(q.docs.map((d) => d.reference));
    }
    refs
      ..add(_c('tenants').doc(id))
      ..add(_c('users').doc(id));

    // A batch holds at most 500 writes.
    for (var i = 0; i < refs.length; i += 400) {
      final batch = _db.batch();
      for (final r in refs.skip(i).take(400)) {
        batch.delete(r);
      }
      await batch.commit();
    }
    return accountRemoved;
  }

  /// Asks the `resetTenantPassword` Cloud Function (see functions/index.js) for a new
  /// temporary password. Only the backend may change another user's password.
  static Future<String> resetTenantPassword(String tenantId) async {
    final res = await FirebaseFunctions.instance
        .httpsCallable('resetTenantPassword')
        .call<Map<Object?, Object?>>({'tenantId': tenantId});
    return res.data['password'] as String;
  }

  // ------------------------------------------------------------ admin account
  static Future<void> updateAdminProfile(String uid,
          {required String fullName, required String contactNumber}) =>
      _c('users').doc(uid).update(
          {'fullName': fullName.trim(), 'contactNumber': contactNumber.trim()});

  /// Saves (or, with null, removes) the drawn signature printed on official receipts.
  static Future<void> setAdminSignature(String uid, String? json) =>
      _c('users').doc(uid).update({'signature': json ?? FieldValue.delete()});

  static Future<void> setTenantStatus(String id, String status) =>
      _c('tenants').doc(id).update({'status': status});

  static Future<void> addStaff({
    required String fullName,
    required String position,
    required String phone,
    required DateTime hiredDate,
  }) =>
      _c('staff').add({
        'fullName': fullName.trim(),
        'position': position.trim(),
        'phone': phone.trim(),
        'status': 'active',
        'hiredDate': Timestamp.fromDate(hiredDate),
        'createdAt': FieldValue.serverTimestamp(),
      });

  static Future<void> setStaffStatus(String id, String status) =>
      _c('staff').doc(id).update({'status': status});

  static Future<void> deleteStaff(String id) => _c('staff').doc(id).delete();
}

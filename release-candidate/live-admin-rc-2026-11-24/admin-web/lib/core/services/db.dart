import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';

import '../models.dart';

/// Thrown when a tenant cannot be deleted because bills already exist for them.
class TenantHasBillsException implements Exception {}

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

  static Stream<List<Bill>> allBills() => _c('bills').snapshots().map((s) {
        final bills = s.docs.map((d) => Bill.fromDoc(d)).toList();
        sortByOptionalDateDescending(bills, (bill) => bill.dueDate);
        return bills;
      });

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

  /// Persisted room-bed claims, including claims whose tenant profile is missing.
  static Stream<List<BedReservation>> bedReservations() =>
      _c('roomBedAssignments')
          .snapshots()
          .map((s) => s.docs.map(BedReservation.fromDoc).toList());

  /// Admin-only stream. Firestore rules deliberately deny guest reads.
  static Stream<List<GuestApplication>> guestApplications() =>
      _c('guestApplications').snapshots().map((s) {
        final applications =
            s.docs.map((d) => GuestApplication.fromDoc(d)).toList();
        sortByOptionalDateDescending(
            applications, (application) => application.submittedAt);
        return applications;
      });

  /// Anonymous submissions go through a callable. The client supplies only an
  /// opaque retry key; the server hashes it into the document ID and validates
  /// all persisted application fields.
  static Future<void> submitGuestApplication({
    required String submissionId,
    required String fullName,
    required String email,
    String contactNumber = '',
    String address = '',
    String emergencyName = '',
    String emergencyRelationship = '',
    String emergencyNumber = '',
  }) async {
    await FirebaseFunctions.instance
        .httpsCallable('submitGuestApplication')
        .call<Map<Object?, Object?>>({
      'submissionId': submissionId,
      'fullName': fullName.trim(),
      'email': email.trim().toLowerCase(),
      'contactNumber': contactNumber.trim(),
      'address': address.trim(),
      'emergencyName': emergencyName.trim(),
      'emergencyRelationship': emergencyRelationship.trim(),
      'emergencyNumber': emergencyNumber.trim(),
    });
  }

  /// Server-side role check, bed revalidation, Auth provisioning, and
  /// application conversion are one idempotent admin workflow.
  static Future<({String tenantId, String email, bool alreadyConverted})>
      convertGuestApplication({
    required String applicationId,
    required String roomId,
    required String bedNumber,
    required String email,
    required DateTime moveInDate,
  }) async {
    final result = await FirebaseFunctions.instance
        .httpsCallable('convertGuestApplication')
        .call<Map<Object?, Object?>>({
      'applicationId': applicationId,
      'roomId': roomId,
      'bedNumber': bedNumber,
      'email': email.trim().toLowerCase(),
      'moveInDate': moveInDate.toIso8601String(),
    });
    return (
      tenantId: result.data['tenantId'] as String,
      email: result.data['email'] as String? ?? email.trim().toLowerCase(),
      alreadyConverted: result.data['alreadyConverted'] == true,
    );
  }

  static Stream<List<StaffMember>> staff() => _c('staff').snapshots().map((s) {
        final list = s.docs.map((d) => StaffMember.fromDoc(d)).toList();
        list.sort((a, b) => a.fullName.compareTo(b.fullName));
        return list;
      });

  static Stream<List<Maintenance>> assignedMaintenance(String staffId) =>
      _c('maintenance')
          .where('assignedTo', isEqualTo: staffId)
          .snapshots()
          .map((s) {
        final list = s.docs.map((d) => Maintenance.fromDoc(d)).toList();
        list.sort((a, b) => (b.createdAt ?? DateTime(2000))
            .compareTo(a.createdAt ?? DateTime(2000)));
        return list;
      });

  /// Everything, for the admin page.
  static Stream<List<Announcement>> allAnnouncements() =>
      _c('announcements').snapshots().map((s) {
        final list = s.docs.map((d) => Announcement.fromDoc(d)).toList();
        list.sort((a, b) {
          if (a.postedAt == null && b.postedAt == null) return 0;
          if (a.postedAt == null) return 1;
          if (b.postedAt == null) return -1;
          return b.postedAt!.compareTo(a.postedAt!);
        });
        return list;
      });

  /// Tenant-safe audiences are filtered in Firestore so Rules can authorize the
  /// query; client-side filtering alone would still download guest-only posts.
  static Stream<List<Announcement>> announcements() => _c('announcements')
      .where('audience', whereIn: const ['public', 'tenants'])
      .snapshots()
      .map((s) {
        final list = s.docs.map((d) => Announcement.fromDoc(d)).toList();
        list.sort((a, b) => (b.postedAt ?? DateTime(2000))
            .compareTo(a.postedAt ?? DateTime(2000)));
        return list;
      });

  /// Staff receive announcements explicitly marked for everyone.
  static Stream<List<Announcement>> publicAnnouncements() => _c('announcements')
          .where('audience', isEqualTo: 'public')
          .snapshots()
          .map(
        (s) {
          final list = s.docs.map((d) => Announcement.fromDoc(d)).toList();
          list.sort((a, b) => (b.postedAt ?? DateTime(2000))
              .compareTo(a.postedAt ?? DateTime(2000)));
          return list;
        },
      );

  /// A resident's own reports only (the rules do not let a resident list everyone's).
  static Stream<List<Maintenance>> tenantMaintenance(String uid) =>
      _c('maintenance').where('tenantId', isEqualTo: uid).snapshots().map((s) {
        final list = s.docs.map((d) => Maintenance.fromDoc(d)).toList();
        list.sort((a, b) => (b.createdAt ?? DateTime(2000))
            .compareTo(a.createdAt ?? DateTime(2000)));
        return list;
      });

  static Stream<List<Maintenance>> allMaintenance() =>
      _c('maintenance').snapshots().map((s) {
        final requests = s.docs.map((d) => Maintenance.fromDoc(d)).toList();
        sortByOptionalDateDescending(requests, (request) => request.createdAt);
        return requests;
      });

  // ------------------------------------------------------- billing (admin)
  /// One bill per Active resident: amount = room rate, Pending, no method, no proof.
  /// Skips residents who move in after that month, and anyone already billed that month.
  static Future<({int created, int skipped})> generateBilling(
      DateTime month, DateTime dueDate) async {
    final result = await FirebaseFunctions.instance
        .httpsCallable('generateBilling')
        .call<Map<Object?, Object?>>({
      'year': month.year,
      'month': month.month,
      'dueDate': dueDate.toIso8601String().substring(0, 10),
    });
    return (
      created: (result.data['created'] as num).toInt(),
      skipped: (result.data['skipped'] as num).toInt(),
    );
  }

  static Future<void> refreshLateFees() async {
    await FirebaseFunctions.instance.httpsCallable('refreshLateFees').call();
  }

  static Future<
          ({int created, int skipped, List<Map<String, String>> exceptions})>
      generateTenantBillingCycles() async {
    final result = await FirebaseFunctions.instance
        .httpsCallable('generateTenantBillingCycles')
        .call<Map<Object?, Object?>>();
    return (
      created: (result.data['created'] as num).toInt(),
      skipped: (result.data['skipped'] as num).toInt(),
      exceptions: ((result.data['exceptionDetails'] as List?) ?? const [])
          .whereType<Map>()
          .map((item) => <String, String>{
                'tenantId': item['tenantId']?.toString() ?? '',
                'tenantName': item['tenantName']?.toString() ?? 'Tenant',
                'reason':
                    item['reason']?.toString() ?? 'Review tenant billing data.',
              })
          .toList(),
    );
  }

  static Future<void> verify(Bill b) async {
    await FirebaseFunctions.instance.httpsCallable('verifyBillPayment').call({
      'billId': b.id,
    });
  }

  static Future<List<Map<String, dynamic>>> billPaymentHistory(
      String billId) async {
    final snapshot = await _c('bills')
        .doc(billId)
        .collection('payments')
        .get();
    final payments =
        snapshot.docs.map((doc) => {'id': doc.id, ...doc.data()}).toList();
    sortByOptionalDateDescending(
      payments,
      (payment) => parseFirestoreDate(payment['recordedAt']),
    );
    return payments;
  }

  /// Reject: proof cleared, status stays pending, so the bill is back to Due.
  static Future<void> reject(Bill b, String reason) async {
    await FirebaseFunctions.instance.httpsCallable('rejectBillPayment').call({
      'billId': b.id,
      'reason': reason.trim(),
    });
  }

  /// Cash: settles the resident's existing outstanding bill through a callable.
  static Future<void> recordCash(Bill b) async {
    await FirebaseFunctions.instance.httpsCallable('recordCashPayment').call({
      'billId': b.id,
      'requestId': FirebaseFirestore.instance
          .collection('bills')
          .doc(b.id)
          .collection('payments')
          .doc()
          .id,
    });
  }

  /// Records an immutable, idempotent front-desk transaction against the bill.
  static Future<void> recordManualPayment({
    required Tenant tenant,
    required double amount,
    required DateTime dueDate,
    required DateTime paymentDate,
    required String method,
    required String transactionId,
    required String address,
    required String notes,
    required String? receiptUrl,
    String? billId,
  }) async {
    await FirebaseFunctions.instance
        .httpsCallable('recordManualPayment')
        .call({
      'tenantId': tenant.id,
      'amount': amount,
      'dueDate': dueDate.toIso8601String().substring(0, 10),
      'paymentDate': paymentDate.toIso8601String().substring(0, 10),
      'method': method,
      'transactionId': transactionId,
      'address': address.trim(),
      'notes': notes.trim(),
      'receiptUrl': receiptUrl,
      'billId': billId,
    });
  }

  /// Official Receipt number. Assigned once (first time the receipt is opened) from a
  /// counter in `counters/receipt`, so numbers are unique and never change.
  /// To continue from your printed booklet, set `counters/receipt.last` in Firestore.
  static Future<int> ensureReceiptNo(Bill b) async {
    if (b.receiptNo != null) return b.receiptNo!;
    final result = await FirebaseFunctions.instance
        .httpsCallable('allocateReceiptNumber')
        .call<Map<Object?, Object?>>({'billId': b.id});
    return (result.data['receiptNo'] as num).toInt();
  }

  static Future<void> sendReminder(Bill b, String message) =>
      _c('bills').doc(b.id).update({
        'reminderMessage': message,
        'reminderSentAt': FieldValue.serverTimestamp(),
      });

  static Future<void> deleteBill(String id) async {
    await FirebaseFunctions.instance.httpsCallable('deleteBill').call({
      'billId': id,
    });
  }

  // ---------------------------------------------------------- tenant upload
  /// Attaches the Cloudinary URL to an existing bill. The rules reject this when
  /// there is no open bill, so "Walang kailangang bayaran ngayon" is enforced server-side.
  static Future<void> uploadProof(
          String billId, String imageUrl, double amount) =>
      _c('bills').doc(billId).update({
        'hasProof': true,
        'proofUrl': imageUrl,
        'proofAmount': amount,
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
    required String category,
    required String priority,
    required String description,
    required String? photoUrl,
    required StaffMember? assignee,
  }) async {
    final response = await FirebaseFunctions.instance
        .httpsCallable('createAdminWorkOrder')
        .call<Map<String, dynamic>>({
      'roomId': room.id,
      'tenantId': reporter?.id,
      'category': category,
      'priority': priority,
      'description': description.trim(),
      'photoUrl': photoUrl,
      'staffId': assignee?.id,
    });
    return response.data['ticket'] as String;
  }

  static Future<void> assignMaintenance(String id, StaffMember s) async {
    await FirebaseFunctions.instance.httpsCallable('assignMaintenance').call({
      'jobId': id,
      'staffId': s.id,
    });
  }

  static Future<void> linkStaffAccount(String staffId, String email) async {
    await FirebaseFunctions.instance
        .httpsCallable('linkStaffAccount')
        .call({'staffId': staffId, 'email': email.trim().toLowerCase()});
  }

  static Future<void> startAssignedMaintenance(String jobId) async {
    await FirebaseFunctions.instance
        .httpsCallable('startAssignedMaintenance')
        .call({'jobId': jobId});
  }

  static Future<void> submitMaintenanceCompletion({
    required String jobId,
    required String notes,
    required String photoUrl,
  }) async {
    await FirebaseFunctions.instance
        .httpsCallable('submitMaintenanceCompletion')
        .call({'jobId': jobId, 'notes': notes.trim(), 'photoUrl': photoUrl});
  }

  static Future<void> reviewMaintenanceCompletion({
    required String jobId,
    required String decision,
    String feedback = '',
  }) async {
    await FirebaseFunctions.instance
        .httpsCallable('reviewMaintenanceCompletion')
        .call({'jobId': jobId, 'decision': decision, 'feedback': feedback});
  }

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
          {String audience = 'public', String? imageUrl}) =>
      _c('announcements').add({
        'title': title,
        'message': message,
        'audience': audience,
        if (imageUrl != null) 'imageUrl': imageUrl,
        'postedAt': FieldValue.serverTimestamp(),
      });

  static Future<void> updateAnnouncement(
          String id, String title, String message,
          {required String audience, String? imageUrl}) =>
      _c('announcements').doc(id).update({
        'title': title,
        'message': message,
        'audience': audience,
        'imageUrl': imageUrl,
      });

  static Future<void> deleteAnnouncement(String id) =>
      _c('announcements').doc(id).delete();

  static Future<void> addRoom({
    required String roomNumber,
    required int capacity,
    required double monthlyRate,
    required String status,
  }) async {
    await FirebaseFunctions.instance.httpsCallable('manageRoom').call({
      'action': 'create',
      'roomNumber': roomNumber,
      'capacity': capacity,
      'monthlyRate': monthlyRate,
      'status': status,
    });
  }

  /// Edits a room through the Admin callable, including occupancy/capacity checks.
  static Future<void> updateRoom({
    required String id,
    required String roomNumber,
    required int capacity,
    required double monthlyRate,
    required String status,
  }) async {
    await FirebaseFunctions.instance.httpsCallable('manageRoom').call({
      'action': 'update',
      'roomId': id,
      'roomNumber': roomNumber,
      'capacity': capacity,
      'monthlyRate': monthlyRate,
      'status': status,
    });
  }

  static Future<void> deleteRoom(String id) async {
    await FirebaseFunctions.instance.httpsCallable('manageRoom').call({
      'action': 'delete',
      'roomId': id,
    });
  }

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

  /// Creates tenant authentication and Firestore records through the Admin callable.
  static Future<String> createTenant({
    required String fullName,
    required String loginId,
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
    final response = await FirebaseFunctions.instance
        .httpsCallable('manageTenant')
        .call<Map<Object?, Object?>>({
      'action': 'create',
      'fullName': fullName,
      'loginId': loginId,
      'contactNumber': contactNumber,
      'roomId': room.id,
      'bedNumber': bed,
      'moveInDate': moveIn?.toIso8601String(),
      'status': status,
      'province': province,
      'city': city,
      'barangay': barangay,
      'street': street,
      'address': address,
      'emergencyName': emergencyName,
      'emergencyRelationship': emergencyRelationship,
      'emergencyNumber': emergencyNumber,
    });
    return response.data['tenantId'] as String;
  }

  static Future<({String email, String? requestId, String status})>
      requestTenantOnboardingEmail(String tenantId) async {
    final response = await FirebaseFunctions.instance
        .httpsCallable('requestTenantOnboardingEmail')
        .call<Map<Object?, Object?>>({'tenantId': tenantId});
    return (
      email: response.data['email'] as String,
      requestId: response.data['requestId'] as String?,
      status: response.data['status'] as String,
    );
  }

  static Future<void> recordTenantOnboardingEmail({
    required String tenantId,
    required String requestId,
    required bool sent,
  }) async {
    await FirebaseFunctions.instance
        .httpsCallable('recordTenantOnboardingEmail')
        .call({
      'tenantId': tenantId,
      'requestId': requestId,
      'outcome': sent ? 'sent' : 'failed',
    });
  }

  /// Updates tenant profile and assignment in one Admin-authoritative transaction.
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
    await FirebaseFunctions.instance.httpsCallable('manageTenant').call({
      'action': 'update',
      'tenantId': id,
      'fullName': fullName,
      'contactNumber': contactNumber,
      'roomId': room.id,
      'bedNumber': bed,
      'moveInDate': moveIn?.toIso8601String(),
      'status': status,
      'province': province,
      'city': city,
      'barangay': barangay,
      'street': street,
      'address': address,
      'emergencyName': emergencyName,
      'emergencyRelationship': emergencyRelationship,
      'emergencyNumber': emergencyNumber,
    });
  }

  /// Permanently removes a tenant only through the Admin-authorized callable.
  /// Tenants with billing or maintenance history must be moved out instead.
  static Future<bool> deleteTenant(String id) async {
    final response = await FirebaseFunctions.instance
        .httpsCallable('manageTenant')
        .call<Map<Object?, Object?>>({'action': 'delete', 'tenantId': id});
    return response.data['accountRemoved'] == true;
  }

  static Future<String> resetTenantPassword(String tenantId) async {
    final res = await FirebaseFunctions.instance
        .httpsCallable('resetTenantPassword')
        .call<Map<Object?, Object?>>({'tenantId': tenantId});
    return res.data['password'] as String;
  }

  /// Runs an Admin-authorized, atomic tenant lifecycle transition.
  static Future<void> transitionTenantLifecycle({
    required String tenantId,
    required String action,
  }) async {
    await FirebaseFunctions.instance
        .httpsCallable('transitionTenantLifecycle')
        .call<Map<Object?, Object?>>({'tenantId': tenantId, 'action': action});
  }

  /// Explicit Admin repair for malformed legacy lifecycle values. The backend
  /// revalidates the tenant's move-in date and bed reservation transactionally.
  static Future<String> repairLegacyTenantStatus({
    required String tenantId,
    required String targetStatus,
  }) async {
    final response = await FirebaseFunctions.instance
        .httpsCallable('repairLegacyTenantStatus')
        .call<Map<Object?, Object?>>({
      'tenantId': tenantId,
      'targetStatus': targetStatus,
    });
    final status = response.data['status'];
    if (status is! String) {
      throw StateError('Tenant status repair returned an invalid response.');
    }
    return status;
  }

  // ------------------------------------------------------------ admin account
  static Future<void> updateAdminProfile(String uid,
          {required String fullName, required String contactNumber}) =>
      _c('users').doc(uid).update(
          {'fullName': fullName.trim(), 'contactNumber': contactNumber.trim()});

  /// Saves (or, with null, removes) the drawn signature printed on official receipts.
  static Future<void> setAdminSignature(String uid, String? json) =>
      _c('users').doc(uid).update({'signature': json ?? FieldValue.delete()});

  static Future<void> setTenantStatus(String id, String status) async {
    final tenant = await _c('tenants').doc(id).get();
    if (!tenant.exists) throw StateError('Tenant not found.');
    final current = firestoreOptionalString(tenant.data()?['status']);
    final action = switch (status) {
      'active' when current == 'pending' => 'activate',
      'active' when current == 'temporary_away' => 'return_to_active',
      'active' when current == 'active' => null,
      'temporary_away' when current == 'active' => 'temporary_away',
      'temporary_away' when current == 'temporary_away' => null,
      'moved_out' when current == 'active' || current == 'temporary_away' =>
        'move_out',
      'moved_out' when current == 'moved_out' => null,
      'inactive' =>
        throw StateError('Use the explicit Process Move-Out action instead.'),
      _ => throw StateError('This tenant lifecycle transition is not allowed.'),
    };
    if (action != null) {
      await transitionTenantLifecycle(tenantId: id, action: action);
    }
  }

  static Future<String> addStaff({
    required String fullName,
    required String position,
    required String phone,
    required DateTime hiredDate,
  }) async {
    final result = await FirebaseFunctions.instance
        .httpsCallable('createStaffProfile')
        .call<Map<String, dynamic>>({
      'fullName': fullName.trim(),
      'position': position.trim(),
      'phone': phone.trim(),
      'hiredDate': hiredDate.toIso8601String(),
    });
    return result.data['staffId'] as String;
  }

  static Future<void> provisionStaffAccount({
    required String staffId,
    required String email,
  }) async {
    await FirebaseFunctions.instance
        .httpsCallable('provisionStaffAccount')
        .call({
      'staffId': staffId,
      'email': email.trim().toLowerCase(),
    });
  }

  static Future<void> updateStaff({
    required String id,
    required String fullName,
    required String position,
    required String phone,
    required String status,
    DateTime? hiredDate,
  }) async {
    await FirebaseFunctions.instance.httpsCallable('updateStaffProfile').call({
      'staffId': id,
      'fullName': fullName.trim(),
      'position': position.trim(),
      'phone': phone.trim(),
      'status': status,
      if (hiredDate != null) 'hiredDate': hiredDate.toIso8601String(),
    });
  }

  static Future<void> setStaffStatus(String id, String status) async {
    final staff = await _c('staff').doc(id).get();
    final data = staff.data();
    if (data == null) throw StateError('Staff record not found.');
    final hiredDate = parseFirestoreDate(data['hiredDate']);
    await updateStaff(
      id: id,
      fullName: firestoreString(data['fullName']),
      position: firestoreString(data['position']),
      phone: firestoreString(data['phone']),
      status: status,
      hiredDate: hiredDate,
    );
  }

  static Future<void> deleteStaff(String id) async {
    await FirebaseFunctions.instance
        .httpsCallable('deleteStaffAccount')
        .call({'staffId': id});
  }
}

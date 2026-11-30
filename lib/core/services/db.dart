import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';

import '../bedspace.dart';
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

  /// Reads a room document for authenticated accommodation views. Bed reservations
  /// remain Admin-only.
  static Stream<Room?> room(String id) => _c('rooms')
      .doc(id)
      .snapshots()
      .map((document) => document.exists ? Room.fromDoc(document) : null);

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

  static Stream<List<Bedspace>> bedspaces() =>
      _c('bedspaces').snapshots().map((snapshot) {
        final spaces = snapshot.docs
            .map((doc) => Bedspace.fromMap(id: doc.id, data: doc.data()))
            .toList();
        spaces.sort((a, b) {
          final room = a.roomNumber.compareTo(b.roomNumber);
          if (room != 0) return room;
          final bunk = a.bunkNumber.compareTo(b.bunkNumber);
          if (bunk != 0) return bunk;
          return a.position.index.compareTo(b.position.index);
        });
        return spaces;
      });

  static Stream<List<Bedspace>> roomBedspaces(String roomId) =>
      _c('bedspaces').where('roomId', isEqualTo: roomId).snapshots().map(
            (snapshot) => snapshot.docs
                .map((doc) => Bedspace.fromMap(id: doc.id, data: doc.data()))
                .toList()
              ..sort((a, b) {
                final bunk = a.bunkNumber.compareTo(b.bunkNumber);
                return bunk != 0
                    ? bunk
                    : a.position.index.compareTo(b.position.index);
              }),
          );

  /// Admin-only stream. Firestore rules deliberately deny guest reads.
  static Stream<List<GuestApplication>> guestApplications() =>
      _c('guestApplications').snapshots().map((s) {
        final applications =
            s.docs.map((d) => GuestApplication.fromDoc(d)).toList();
        sortByOptionalDateDescending(
            applications, (application) => application.submittedAt);
        return applications;
      });

  static Future<GuestApplication?> guestApplication(
      String applicationId) async {
    final document = await _c('guestApplications').doc(applicationId).get();
    return document.exists ? GuestApplication.fromDoc(document) : null;
  }

  /// Anonymous submissions go through a callable. The server validates the
  /// applicant payload and hashes the opaque retry key into the document ID.
  static Future<void> submitGuestApplication({
    required String submissionId,
    required String firstName,
    required String lastName,
    String middleName = '',
    required String gender,
    required String dateOfBirth,
    required String email,
    required String contactNumber,
    required String province,
    required String city,
    required String barangay,
    String street = '',
    required String emergencyName,
    required String emergencyRelationship,
    required String emergencyNumber,
    required String preferredRoomId,
    required String preferredPosition,
    required bool acceptedRules,
    required String acceptedRulesVersion,
  }) async {
    await FirebaseFunctions.instance
        .httpsCallable('submitGuestApplication')
        .call<Map<Object?, Object?>>({
      'submissionId': submissionId,
      'firstName': firstName.trim(),
      'lastName': lastName.trim(),
      'middleName': middleName.trim(),
      'gender': gender,
      'dateOfBirth': dateOfBirth,
      'email': email.trim().toLowerCase(),
      'contactNumber': contactNumber.trim(),
      'province': province.trim(),
      'city': city.trim(),
      'barangay': barangay.trim(),
      'street': street.trim(),
      'emergencyName': emergencyName.trim(),
      'emergencyRelationship': emergencyRelationship.trim(),
      'emergencyNumber': emergencyNumber.trim(),
      'preferredRoomId': preferredRoomId,
      'preferredPosition': preferredPosition,
      'acceptedRules': acceptedRules,
      'acceptedRulesVersion': acceptedRulesVersion,
    });
  }

  static Future<Map<String, Object?>> approveGuestApplication({
    required String applicationId,
    required String roomId,
    required String bedspaceId,
    required String intendedMoveInDate,
  }) async {
    final result = await FirebaseFunctions.instance
        .httpsCallable('approveGuestApplication')
        .call<Map<Object?, Object?>>({
      'applicationId': applicationId,
      'roomId': roomId,
      'bedspaceId': bedspaceId,
      'intendedMoveInDate': intendedMoveInDate,
    });
    return result.data.map((key, value) => MapEntry(key.toString(), value));
  }

  static Future<void> refreshGuestApplicationExpiry(
      String applicationId) async {
    await FirebaseFunctions.instance
        .httpsCallable('refreshGuestApplicationExpiry')
        .call<Map<Object?, Object?>>({'applicationId': applicationId});
  }

  static Future<Map<String, Object?>> createGuestApplicationConfirmationLink(
      String applicationId) async {
    final result = await FirebaseFunctions.instance
        .httpsCallable('createGuestApplicationConfirmationLink')
        .call<Map<Object?, Object?>>({'applicationId': applicationId});
    final token = result.data['confirmationToken'];
    if (token is! String || token.isEmpty) {
      throw StateError('The server did not return a confirmation link token.');
    }
    return {
      'token': token,
      'reusedExistingLink': result.data['reusedExistingLink'] == true,
      'replacedExistingToken': result.data['replacedExistingToken'] == true,
    };
  }

  static Future<Map<String, Object?>> retryGuestApplicationConfirmationEmail(
      String applicationId,
      {bool resend = false}) async {
    final result = await FirebaseFunctions.instance
        .httpsCallable('retryGuestApplicationConfirmationEmail')
        .call<Map<Object?, Object?>>({
      'applicationId': applicationId,
      if (resend) 'resend': true,
    });
    return {
      'status': result.data['status'] is String
          ? result.data['status'] as String
          : 'failed',
      'failureReason': result.data['failureReason'] is String
          ? result.data['failureReason'] as String
          : null,
      'testOverrideUsed': result.data['testOverrideUsed'] == true,
      'resendUnavailable': result.data['resendUnavailable'] == true,
    };
  }

  static Future<Map<String, Object?>> getGuestApplicationConfirmation({
    required String applicationId,
    required String token,
  }) async {
    final result = await FirebaseFunctions.instance
        .httpsCallable('getGuestApplicationConfirmation')
        .call<Map<Object?, Object?>>(
            {'applicationId': applicationId, 'token': token});
    return result.data.map((key, value) => MapEntry(key.toString(), value));
  }

  static Future<Map<String, Object?>> confirmGuestApplication({
    required String applicationId,
    required String token,
    required String intendedMoveInDate,
  }) async {
    final result = await FirebaseFunctions.instance
        .httpsCallable('confirmGuestApplication')
        .call<Map<Object?, Object?>>({
      'applicationId': applicationId,
      'token': token,
      'intendedMoveInDate': intendedMoveInDate,
    });
    return result.data.map((key, value) => MapEntry(key.toString(), value));
  }

  /// Server-side role check, bed revalidation, Auth provisioning, and
  /// application conversion are one idempotent admin workflow.
  static Future<
      ({
        String tenantId,
        String email,
        bool alreadyConverted,
        String status,
      })> convertGuestApplication({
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
      status: result.data['status'] as String? ?? 'active',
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

  /// Reads assignments for the caller's linked active Staff profile. The
  /// backend derives the Staff ID from Auth so query authorization cannot be
  /// influenced by a client-supplied identifier.
  static Future<List<Maintenance>> myAssignedMaintenance() async {
    final result = await FirebaseFunctions.instance
        .httpsCallable('getMyAssignedMaintenance')
        .call<Map<Object?, Object?>>();
    final rawJobs = result.data['jobs'];
    if (rawJobs is! List) {
      throw StateError('The assigned-work response was invalid.');
    }
    final jobs = <Maintenance>[];
    for (final raw in rawJobs) {
      if (raw is! Map || raw['id'] is! String) {
        throw StateError('An assigned-work record was invalid.');
      }
      jobs.add(Maintenance.fromData(
        raw['id'] as String,
        {for (final entry in raw.entries) entry.key.toString(): entry.value},
      ));
    }
    jobs.sort((a, b) => (b.createdAt ?? DateTime(2000))
        .compareTo(a.createdAt ?? DateTime(2000)));
    return jobs;
  }

  /// Returns only the authenticated Staff member's validated profile. The
  /// callable derives the UID from Auth and does not accept a client Staff ID.
  static Future<Map<String, dynamic>> myStaffProfile() async {
    final result = await FirebaseFunctions.instance
        .httpsCallable('verifyStaffPortalAccess')
        .call<Map<Object?, Object?>>();
    final raw = result.data['staff'];
    if (result.data['authorized'] != true || raw is! Map) {
      throw StateError('Your Staff profile could not be verified.');
    }
    return {
      for (final entry in raw.entries) entry.key.toString(): entry.value,
    };
  }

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

  /// Server-authored operational events for the Admin dashboard.
  static Stream<List<Map<String, dynamic>>> adminActivity() {
    late final StreamController<List<Map<String, dynamic>>> controller;
    Timer? timer;
    var inFlight = false;
    Future<void> refresh() async {
      if (inFlight || controller.isClosed) return;
      inFlight = true;
      try {
        final response = await FirebaseFunctions.instance
            .httpsCallable('getRecentAdminActivity')
            .call<Map<Object?, Object?>>();
        final rawEvents = response.data['events'];
        final events = rawEvents is List
            ? rawEvents
                .whereType<Map>()
                .map((event) => Map<String, dynamic>.from(event))
                .toList()
            : <Map<String, dynamic>>[];
        if (!controller.isClosed) controller.add(events);
      } catch (error, stackTrace) {
        if (!controller.isClosed) controller.addError(error, stackTrace);
      } finally {
        inFlight = false;
      }
    }

    controller = StreamController<List<Map<String, dynamic>>>(
      onListen: () {
        unawaited(refresh());
        timer = Timer.periodic(const Duration(seconds: 15), (_) {
          unawaited(refresh());
        });
      },
      onCancel: () => timer?.cancel(),
    );
    return controller.stream;
  }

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

  static Future<Map<String, Object?>> previewTenantBillingCycles(
      String targetMonth) async {
    final result = await FirebaseFunctions.instance
        .httpsCallable('previewTenantBillingCycles')
        .call<Map<Object?, Object?>>({'targetMonth': targetMonth}).timeout(
            const Duration(seconds: 60));
    return Map<String, Object?>.from(result.data);
  }

  static Future<Map<String, Object?>> generateTenantBillingCycles({
    required String targetMonth,
    required String previewFingerprint,
  }) async {
    final result = await FirebaseFunctions.instance
        .httpsCallable('generateTenantBillingCycles')
        .call<Map<Object?, Object?>>({
      'targetMonth': targetMonth,
      'previewFingerprint': previewFingerprint,
    }).timeout(const Duration(seconds: 60));
    return Map<String, Object?>.from(result.data);
  }

  static Future<void> verify(Bill b) async {
    final payload = <String, dynamic>{'billId': b.id};
    if (b.proofUrl != null) payload['expectedProofUrl'] = b.proofUrl;
    if (b.proofAmount != null) payload['expectedProofAmount'] = b.proofAmount;
    if (b.proofSubmittedAt != null) {
      payload['expectedProofSubmittedAtMillis'] =
          b.proofSubmittedAt!.millisecondsSinceEpoch;
    }
    await FirebaseFunctions.instance.httpsCallable('verifyBillPayment').call({
      ...payload,
    });
  }

  static Future<List<Map<String, dynamic>>> billPaymentHistory(
      String billId) async {
    final snapshot = await _c('bills').doc(billId).collection('payments').get();
    final payments =
        snapshot.docs.map((doc) => {'id': doc.id, ...doc.data()}).toList();
    sortByOptionalDateDescending(
      payments,
      (payment) => parseFirestoreDate(payment['recordedAt']),
    );
    return payments;
  }

  /// Rejects the currently displayed proof without changing prior allocations.
  static Future<void> reject(Bill b, String reason) async {
    final payload = <String, dynamic>{
      'billId': b.id,
      'reason': reason.trim(),
    };
    if (b.proofUrl != null) payload['expectedProofUrl'] = b.proofUrl;
    if (b.proofAmount != null) payload['expectedProofAmount'] = b.proofAmount;
    if (b.proofSubmittedAt != null) {
      payload['expectedProofSubmittedAtMillis'] =
          b.proofSubmittedAt!.millisecondsSinceEpoch;
    }
    await FirebaseFunctions.instance.httpsCallable('rejectBillPayment').call({
      ...payload,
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
    await FirebaseFunctions.instance.httpsCallable('recordManualPayment').call({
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

  static Future<bool> deleteBill(String id) async {
    final result = await FirebaseFunctions.instance
        .httpsCallable('deleteBill')
        .call<Map<Object?, Object?>>({
      'billId': id,
    }).timeout(const Duration(seconds: 60));
    return result.data['deleted'] == true;
  }

  static Future<({bool cancelled, bool alreadyCancelled})> cancelBill(
      String id, String reason) async {
    final result = await FirebaseFunctions.instance
        .httpsCallable('cancelBill')
        .call<Map<Object?, Object?>>({'billId': id, 'reason': reason}).timeout(
            const Duration(seconds: 60));
    return (
      cancelled: result.data['cancelled'] == true,
      alreadyCancelled: result.data['alreadyCancelled'] == true,
    );
  }

  // ---------------------------------------------------------- tenant upload
  /// Checks bill ownership, status, and balance in an authenticated server transaction
  /// before uploading an image. The submit callable repeats these checks atomically.
  static Future<void> validatePaymentProof(
    String billId,
    double amount,
  ) async {
    await FirebaseFunctions.instance
        .httpsCallable('submitTenantPaymentProof')
        .call({'billId': billId, 'amount': amount});
  }

  static Future<void> uploadProof(
      String billId, String imageUrl, double amount) async {
    await FirebaseFunctions.instance
        .httpsCallable('submitTenantPaymentProof')
        .call({
      'billId': billId,
      'amount': amount,
      'proofUrl': imageUrl,
    });
  }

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

  static Future<
      ({
        String staffId,
        String uid,
        String email,
        bool alreadyLinked,
      })> linkStaffAccount(String staffId, String email) async {
    final normalizedEmail = email.trim().toLowerCase();
    final result = await FirebaseFunctions.instance
        .httpsCallable('linkStaffAccount')
        .call<Map<Object?, Object?>>({
      'staffId': staffId,
      'email': normalizedEmail,
    });
    final data = result.data;
    return (
      staffId: data['staffId'] as String? ?? staffId,
      uid: data['uid'] as String? ?? '',
      email: data['email'] as String? ?? normalizedEmail,
      alreadyLinked: data['alreadyLinked'] == true,
    );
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
    String description = '',
    List<String> amenities = const [],
    String? coverImageUrl,
    List<String> galleryImageUrls = const [],
  }) async {
    await FirebaseFunctions.instance.httpsCallable('manageRoom').call({
      'action': 'create',
      'roomNumber': roomNumber,
      'capacity': capacity,
      'monthlyRate': monthlyRate,
      'status': status,
      'description': description,
      'amenities': amenities,
      'coverImageUrl': coverImageUrl,
      'galleryImageUrls': galleryImageUrls,
    });
  }

  /// Edits a room through the Admin callable, including occupancy/capacity checks.
  static Future<void> updateRoom({
    required String id,
    required String roomNumber,
    required int capacity,
    required double monthlyRate,
    required String status,
    String? description,
    List<String>? amenities,
    String? coverImageUrl,
    List<String>? galleryImageUrls,
  }) async {
    await FirebaseFunctions.instance.httpsCallable('manageRoom').call({
      'action': 'update',
      'roomId': id,
      'roomNumber': roomNumber,
      'capacity': capacity,
      'monthlyRate': monthlyRate,
      'status': status,
      if (description != null) 'description': description,
      if (amenities != null) 'amenities': amenities,
      if (coverImageUrl != null || galleryImageUrls != null)
        'coverImageUrl': coverImageUrl,
      if (galleryImageUrls != null) 'galleryImageUrls': galleryImageUrls,
    });
  }

  static Future<void> deleteRoom(String id) async {
    await FirebaseFunctions.instance.httpsCallable('manageRoom').call({
      'action': 'delete',
      'roomId': id,
    });
  }

  static Future<({int initialized, int updated})> initializeRoomBedspaces(
      String roomId) async {
    final result = await FirebaseFunctions.instance
        .httpsCallable('initializeRoomBedspaces')
        .call<Map<Object?, Object?>>({'roomId': roomId});
    final initialized = result.data['initialized'];
    final updated = result.data['updated'];
    if (initialized is! int || updated is! int) {
      throw StateError('Bedspace initialization returned an invalid response.');
    }
    return (initialized: initialized, updated: updated);
  }

  /// Reconciles the specifically approved Room 4/A orphan and completes Room 4
  /// inventory in one Admin-authorized backend transaction.
  static Future<Map<String, Object?>> reconcileRoom4Inventory() async {
    final result = await FirebaseFunctions.instance
        .httpsCallable('reconcileRoom4Inventory')
        .call<Map<Object?, Object?>>(<String, Object?>{});
    return {
      for (final entry in result.data.entries)
        if (entry.key is String) entry.key as String: entry.value,
    };
  }

  static Future<void> setBedspaceAvailability({
    required String roomId,
    required String bedspaceId,
    required bool unavailable,
    String? reason,
  }) async {
    await FirebaseFunctions.instance
        .httpsCallable('setBedspaceAvailability')
        .call({
      'roomId': roomId,
      'bedspaceId': bedspaceId,
      'action': unavailable ? 'mark_unavailable' : 'restore',
      if (unavailable) 'reason': reason,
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

  static Future<
      ({
        String staffId,
        String uid,
        String email,
        bool alreadyLinked,
        bool accountCreated,
      })> provisionStaffAccount({
    required String staffId,
    required String email,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    final result = await FirebaseFunctions.instance
        .httpsCallable('provisionStaffAccount')
        .call<Map<Object?, Object?>>({
      'staffId': staffId,
      'email': normalizedEmail,
    });
    final data = result.data;
    return (
      staffId: data['staffId'] as String? ?? staffId,
      uid: data['uid'] as String? ?? '',
      email: data['email'] as String? ?? normalizedEmail,
      alreadyLinked: data['alreadyLinked'] == true,
      accountCreated: data['accountCreated'] == true,
    );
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

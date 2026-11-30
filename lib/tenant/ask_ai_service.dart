import '../core/models.dart';
import '../core/widgets.dart';
import 'dorm_rules.dart';

/// Session-local language and follow-up context for the Tenant assistant.
/// Answers are grounded in data passed from the authenticated Tenant streams;
/// this class does not perform privileged reads or take actions.
class AskAiSession {
  static const suggestions = [
    'What is my name?',
    'May bill na ba ako?',
    'How much is my rent per month?',
    'Am I a good payer?',
    'What is the status of my latest report?',
    'What is the latest announcement?',
    'Paano mag-report ng sira?',
  ];

  _Language? _preferredLanguage;
  bool _shortAnswers = false;
  _Intent? _lastIntent;

  void reset() {
    _preferredLanguage = null;
    _shortAnswers = false;
    _lastIntent = null;
  }

  String answer(
    String question, {
    required AppUser user,
    Tenant? tenant,
    Room? room,
    required List<Bill> bills,
    List<Maintenance> maintenance = const [],
    List<Announcement> announcements = const [],
    bool billingDataUnavailable = false,
    bool roomDataUnavailable = false,
    bool roomDataLoading = false,
    bool maintenanceDataUnavailable = false,
    bool maintenanceDataLoading = false,
    bool announcementsDataUnavailable = false,
    bool announcementsDataLoading = false,
  }) {
    final q = _normalize(question);
    if (q.isEmpty) return _say(_Language.english, 'Please type a question.');

    final requestedLanguage = _requestedLanguage(q);
    if (requestedLanguage != null) _preferredLanguage = requestedLanguage;
    if (_asksForShortAnswer(q)) _shortAnswers = true;
    if (_asksForDetailedAnswer(q)) _shortAnswers = false;

    final language = _preferredLanguage ?? _detectLanguage(q);
    if (_isPreferenceOnly(q)) {
      if (_asksForShortAnswer(q)) {
        return _say(language, 'Got it. I will keep answers brief.',
            'Sige. Gagawin kong maikli ang mga sagot ko.');
      }
      if (_asksForDetailedAnswer(q)) {
        return _say(language, 'Understood. I will include more detail.',
            'Sige. Magbibigay ako ng mas detalyadong sagot.');
      }
      return _say(
        language,
        language == _Language.english
            ? 'Sure, I will reply in English from now on.'
            : 'Sige, sasagot ako sa Filipino mula ngayon.',
      );
    }

    if (user.role != 'tenant' ||
        (tenant != null && tenant.id != user.uid)) {
      return _say(
        language,
        'This assistant can only answer using the signed-in Tenant account.',
        'Makakasagot lang ang assistant gamit ang account ng Tenant na kasalukuyang naka-sign in.',
      );
    }

    final clauses = _splitQuestions(q);
    final answers = <String>[];
    for (final clause in clauses.take(3)) {
      final intent = _classify(clause, followUp: _lastIntent);
      if (intent == null) continue;
      _lastIntent = intent;
      final response = _answerIntent(
        clause,
        intent,
        language,
        user: user,
        tenant: tenant,
        room: room,
        bills: bills,
        maintenance: maintenance,
        announcements: announcements,
        billingDataUnavailable: billingDataUnavailable,
        roomDataUnavailable: roomDataUnavailable,
        roomDataLoading: roomDataLoading,
        maintenanceDataUnavailable: maintenanceDataUnavailable,
        maintenanceDataLoading: maintenanceDataLoading,
        announcementsDataUnavailable: announcementsDataUnavailable,
        announcementsDataLoading: announcementsDataLoading,
      );
      if (!answers.contains(response)) answers.add(response);
    }

    if (answers.isEmpty) {
      final rule = DormRules.match(q);
      if (rule != null) {
        return _shorten(language == _Language.english ? rule.en : rule.tl);
      }
      final appAnswer = _appGuidance(q, language);
      if (appAnswer != null) return _shorten(appAnswer);
      return _shorten(_say(
        language,
        'I can answer questions using your DormEase profile, bills, payment records, maintenance reports, tenant announcements, and dorm rules. I cannot see other residents’ records or make account changes. Please rephrase your question or contact the front desk for something outside that information.',
        'Makakasagot ako gamit ang DormEase profile, bills, payment records, maintenance reports, anunsyo para sa tenants, at dorm rules mo. Hindi ko nakikita ang records ng ibang residente at hindi ako makakapagbago ng account. Paki-rephrase ang tanong o kontakin ang front desk para sa ibang impormasyon.',
      ));
    }
    final combined = answers.join('\n\n');
    return _shorten(combined);
  }

  String _answerIntent(
    String q,
    _Intent intent,
    _Language language, {
    required AppUser user,
    required Tenant? tenant,
    required Room? room,
    required List<Bill> bills,
    required List<Maintenance> maintenance,
    required List<Announcement> announcements,
    required bool billingDataUnavailable,
    required bool roomDataUnavailable,
    required bool roomDataLoading,
    required bool maintenanceDataUnavailable,
    required bool maintenanceDataLoading,
    required bool announcementsDataUnavailable,
    required bool announcementsDataLoading,
  }) {
    final isFilipino = language == _Language.filipino;
    final activeBills = bills
        .where((bill) => bill.hasKnownPaymentStatus && !bill.isCancelled)
        .toList();
    activeBills.sort((a, b) => a.dueDate.compareTo(b.dueDate));
    final unpaidBills = activeBills.where((bill) => !bill.isSettled).toList();

    switch (intent) {
      case _Intent.identity:
        final name = tenant?.fullName.trim().isNotEmpty == true
            ? tenant!.fullName.trim()
            : user.fullName.trim();
        if (name.isEmpty || name.toLowerCase() == 'unknown') {
          return _say(language,
              'Your name is not available in the profile currently loaded.');
        }
        return _say(language, 'Your profile name is $name.',
            'Ang pangalan mo sa profile ay $name.');

      case _Intent.profileStatus:
        if (tenant == null || tenant.id != user.uid) {
          return _say(language,
            'Your Tenant profile status is not available for the signed-in account.',
            'Hindi available ang status ng Tenant profile para sa account na naka-sign in.',
          );
        }
        return _say(language,
          'Your Tenant profile status is ${tenant.status.replaceAll('_', ' ')}${tenant.onboardingStatus.isEmpty ? '' : ' (onboarding: ${tenant.onboardingStatus.replaceAll('_', ' ')}).'}',
          'Ang status ng Tenant profile mo ay ${tenant.status.replaceAll('_', ' ')}${tenant.onboardingStatus.isEmpty ? '' : ' (onboarding: ${tenant.onboardingStatus.replaceAll('_', ' ')}).'}',
        );

      case _Intent.room:
        final currentTenant = tenant;
        if (currentTenant == null ||
            currentTenant.roomId == null ||
            currentTenant.roomId!.trim().isEmpty) {
          return _say(language, 'No room is currently assigned to your profile.',
              'Walang kasalukuyang kwartong naka-assign sa profile mo.');
        }
        final roomNumber = currentTenant.roomNumber?.trim() ?? '';
        final bed = currentTenant.bedNumber?.trim() ?? '';
        final assignment = [
          if (roomNumber.isNotEmpty) 'Room $roomNumber',
          if (bed.isNotEmpty) 'Bed $bed',
        ].join(', ');
        if (assignment.isEmpty) {
          return _say(language,
              'Your room assignment is still loading or is missing from your profile.');
        }
        if (roomDataLoading) {
          return _say(language, 'Your assignment is $assignment. I am still loading room details.',
              'Naka-assign ka sa $assignment. Kinukuha ko pa ang detalye ng kwarto.');
        }
        if (roomDataUnavailable) {
          return _say(language, 'Your assignment is $assignment, but room details could not be loaded.',
              'Naka-assign ka sa $assignment, pero hindi ma-load ang detalye ng kwarto.');
        }
        if (room == null || room.id != currentTenant.roomId) {
          return _say(language, 'Your assignment is $assignment. No additional room details are available.',
              'Naka-assign ka sa $assignment. Wala pang ibang detalye ng kwarto.');
        }
        final rate = room.monthlyRate > 0
            ? ' Monthly room rate: ${money(room.monthlyRate)}.'
            : '';
        final description = room.description.trim().isNotEmpty
            ? ' ${room.description.trim()}'
            : '';
        final capacity = room.capacity > 0
            ? ' Room capacity: ${room.capacity}.'
            : '';
        final amenities = room.amenities.isEmpty
            ? ''
            : ' Amenities: ${room.amenities.join(', ')}.';
        return _say(language,
            'Your assignment is $assignment.$rate$capacity$description$amenities',
            'Naka-assign ka sa $assignment.$rate$capacity$description$amenities');

      case _Intent.billAvailability:
        if (billingDataUnavailable) return _billingUnavailable(language);
        if (unpaidBills.isEmpty) {
          final hasUnknown = bills.any((bill) =>
              !bill.isCancelled && !bill.hasKnownPaymentStatus);
          if (activeBills.any((bill) => bill.isSettled)) {
            return _say(language,
              'You have no unpaid bill in the records currently loaded. Your recorded bills are paid.${hasUnknown ? ' One bill still needs Admin review.' : ''}',
              'Wala kang unpaid bill sa kasalukuyang records. Bayad na ang mga naitalang bill mo.${hasUnknown ? ' May isang bill na kailangan pang suriin ng Admin.' : ''}',
            );
          }
          return _say(language,
              hasUnknown
                  ? 'I cannot confirm whether you have an available bill because a bill record needs Admin review.'
                  : 'There is no active bill record in your account right now.',
              hasUnknown
                  ? 'Hindi ko makukumpirma kung may available kang bill dahil may record na kailangan pang suriin ng Admin.'
                  : 'Walang active na bill record sa account mo ngayon.');
        }
        final bill = unpaidBills.first;
        final more = unpaidBills.length == 1
            ? ''
            : isFilipino
                ? ' May ${unpaidBills.length - 1} pang unpaid bill.'
                : ' You also have ${unpaidBills.length - 1} other unpaid bill(s).';
        return _say(language,
          'Yes. You have ${unpaidBills.length} unpaid bill(s). The next recorded bill is for ${bill.month}: ${money(bill.outstandingBalance)} outstanding, due ${fmtDate(bill.dueDate)} (${_billStatus(bill)}).$more',
          'Oo. May ${unpaidBills.length} kang unpaid bill. Ang susunod na bill ay para sa ${bill.month}: ${money(bill.outstandingBalance)} ang balanse at due sa ${fmtDate(bill.dueDate)} (${_billStatus(bill)}).$more',
        );

      case _Intent.dueDate:
        if (billingDataUnavailable) return _billingUnavailable(language);
        final futureUnpaid = unpaidBills
            .where((bill) => _dateOnly(bill.dueDate).isAfter(_dateOnly(DateTime.now())))
            .toList();
        final candidates = futureUnpaid.isNotEmpty ? futureUnpaid : unpaidBills;
        if (candidates.isEmpty) {
          return _say(language,
            activeBills.any((bill) => bill.isSettled)
                ? 'I do not see an unpaid bill or a future bill due date in the records currently loaded.'
                : 'There is no bill due date recorded in your account right now.',
            activeBills.any((bill) => bill.isSettled)
                ? 'Wala akong nakikitang unpaid bill o susunod na due date sa kasalukuyang records.'
                : 'Walang due date ng bill na nakatala sa account mo ngayon.',
          );
        }
        final due = candidates.first;
        final overdue = due.state == BillState.overdue ||
            due.state == BillState.overduePartiallyPaid;
        return _say(language,
          'The nearest unpaid bill in your account is for ${due.month}, due ${fmtDate(due.dueDate)}. ${money(due.outstandingBalance)} remains${overdue ? ' and it is overdue' : ''}.',
          'Ang pinakamalapit na unpaid bill sa account mo ay para sa ${due.month}, due sa ${fmtDate(due.dueDate)}. ${money(due.outstandingBalance)} ang natitira${overdue ? ' at overdue na ito' : ''}.',
        );

      case _Intent.monthlyRent:
        if (billingDataUnavailable && roomDataUnavailable) {
          return _say(language,
              'I cannot verify your monthly rent because your bill and room information are unavailable. Please retry Home or contact the Admin.');
        }
        final latestBill = activeBills.isEmpty ? null : activeBills.last;
        final assignedRoom = tenant != null &&
                tenant.id == user.uid &&
                room?.id == tenant.roomId
            ? room
            : null;
        final roomRate = assignedRoom?.monthlyRate ?? 0;
        final amount = roomRate > 0
            ? roomRate
            : latestBill?.amount;
        if (amount == null || amount <= 0) {
          if (roomDataLoading) {
            return _say(language, 'I am still loading your room rate.');
          }
          return _say(language,
            'I do not have a current room rate or bill amount to verify your monthly rent. Please check History > Payments or contact the Admin.',
            'Wala akong kasalukuyang room rate o bill amount para makumpirma ang buwanang upa mo. Tingnan ang History > Payments o kontakin ang Admin.',
          );
        }
        return _say(language,
          'Your recorded monthly rent is ${money(amount)}. Late fees and older balances are separate; check History > Payments for the amount currently due.',
          'Ang naitalang buwanang upa mo ay ${money(amount)}. Hiwalay dito ang late fee at dating balanse; tingnan ang History > Payments para sa kasalukuyang dapat bayaran.',
        );

      case _Intent.outstanding:
        if (billingDataUnavailable) return _billingUnavailable(language);
        final amount = unpaidBills.fold<double>(
            0, (total, bill) => total + bill.outstandingBalance);
        if (unpaidBills.isEmpty) {
          return _say(language,
            bills.any((bill) => !bill.isCancelled && !bill.hasKnownPaymentStatus)
                ? 'I cannot confirm your total due because a bill needs Admin review.'
                : 'You have no confirmed outstanding balance in the records currently loaded.',
            bills.any((bill) => !bill.isCancelled && !bill.hasKnownPaymentStatus)
                ? 'Hindi ko makukumpirma ang total dahil may bill na kailangan pang suriin ng Admin.'
                : 'Wala kang kumpirmadong natitirang balanse sa kasalukuyang records.',
          );
        }
        return _say(language,
          'Your recorded outstanding balance is ${money(amount)} across ${unpaidBills.length} unpaid bill(s). This total uses only bills with a recognized payment status.',
          'Ang naitalang outstanding balance mo ay ${money(amount)} sa ${unpaidBills.length} unpaid bill. Kasama lang dito ang mga bill na may kinikilalang payment status.',
        );

      case _Intent.lateFees:
        if (billingDataUnavailable) return _billingUnavailable(language);
        final amount = unpaidBills.fold<double>(
            0, (total, bill) => total + bill.lateFeeOutstanding);
        if (amount <= 0) {
          return _say(language,
            'No outstanding late fee is recorded on your active bills right now.',
            'Walang outstanding na late fee sa active bills mo ngayon.',
          );
        }
        return _say(language,
          'Your active bills show ${money(amount)} in outstanding late fees. This is included in the bill balance shown in History > Payments.',
          'May ${money(amount)} na outstanding late fee sa active bills mo. Kasama ito sa bill balance sa History > Payments.',
        );

      case _Intent.paymentCount:
        if (billingDataUnavailable) return _billingUnavailable(language);
        final count = activeBills.where((bill) => bill.isSettled).length;
        return _say(language,
          'I can see $count fully paid bill record(s). This is a count of paid billing periods, not individual payment transactions.',
          'Nakikita ko ang $count na fully paid bill record. Bilang ito ng billing period na bayad na, hindi ng bawat transaction.',
        );

      case _Intent.payerAssessment:
        if (billingDataUnavailable) return _billingUnavailable(language);
        final settled = activeBills.where((bill) => bill.isSettled).toList();
        final needsReview = bills.any((bill) =>
            !bill.isCancelled && !bill.hasKnownPaymentStatus);
        if (settled.isEmpty) {
          return _say(language,
            'I do not have enough completed bill history to assess your payment record yet. I will not label you a good or late payer without records.',
            'Wala pang sapat na completed bill history para masuri ang payment record mo. Hindi kita tatawaging good o late payer kung kulang ang records.',
          );
        }
        var onTime = 0;
        var late = 0;
        var unknownDate = 0;
        for (final bill in settled) {
          final paidAt = bill.paymentDate;
          if (paidAt == null) {
            unknownDate++;
          } else if (!_dateOnly(paidAt).isAfter(_dateOnly(bill.dueDate))) {
            onTime++;
          } else {
            late++;
          }
        }
        final today = _dateOnly(DateTime.now());
        final overdue = unpaidBills.where((bill) =>
            _dateOnly(bill.dueDate).isBefore(today) ||
            bill.state == BillState.overdue ||
            bill.state == BillState.overduePartiallyPaid).length;
        final criterion = isFilipino
            ? 'Batayan: fully paid bills, payment date kumpara sa due date, at kasalukuyang overdue balance.'
            : 'Criteria: fully paid bills, payment date compared with due date, and current overdue balances.';
        if (needsReview) {
          return _say(language,
            'I can verify ${settled.length} fully paid bill record(s), but at least one other bill needs Admin review. I cannot give an overall payer rating until that record is resolved. $criterion',
            'May ${settled.length} fully paid bill record akong mave-verify, pero may isa pang bill na kailangan ng Admin review. Hindi muna ako magbibigay ng pangkalahatang rating hangga’t hindi ito nareresolba. $criterion',
          );
        }
        if (unknownDate > 0) {
          return _say(language,
            'I can verify ${settled.length} fully paid bill record(s): $onTime were on time and $late were late. $unknownDate record(s) do not include a payment date, so I cannot reliably assess consistency. $criterion',
            'May ${settled.length} fully paid bill record akong nakikita: $onTime ang on time at $late ang late. Walang payment date ang $unknownDate record kaya hindi ko masusuri nang maaasahan ang consistency. $criterion',
          );
        }
        if (late == 0 && overdue == 0) {
          return _say(language,
            'Based on the ${settled.length} fully paid bill record(s) available, your recorded payments were on time and no bill is currently overdue. By that limited record-based measure, your payment record is good. $criterion',
            'Batay sa ${settled.length} fully paid bill record, on time ang mga naitalang bayad at wala kang kasalukuyang overdue bill. Maganda ang payment record mo ayon sa limitadong batayang ito. $criterion',
          );
        }
        return _say(language,
          'I can verify ${settled.length} fully paid bill record(s): $onTime were on time and $late were late. You also have $overdue currently overdue bill(s). Review History > Payments for the balances. $criterion',
          'May ${settled.length} fully paid bill record: $onTime ang on time at $late ang late. May $overdue ka ring kasalukuyang overdue bill. Tingnan ang History > Payments para sa mga balanse. $criterion',
        );

      case _Intent.lastPayment:
      case _Intent.paymentVerification:
        if (billingDataUnavailable) return _billingUnavailable(language);
        final withPaymentDate = activeBills
            .where((bill) => bill.paymentDate != null && bill.amountPaid > 0)
            .toList()
          ..sort((a, b) => b.paymentDate!.compareTo(a.paymentDate!));
        final proofBills = bills
            .where((bill) => bill.proofSubmittedAt != null)
            .toList()
          ..sort((a, b) => b.proofSubmittedAt!.compareTo(a.proofSubmittedAt!));
        if (intent == _Intent.paymentVerification && proofBills.isNotEmpty) {
          final proof = proofBills.first;
          final proofTime = proof.proofSubmittedAt!;
          final verifiedAfterProof = proof.paymentDate != null &&
              !proof.paymentDate!.isBefore(proofTime);
          if (proof.state == BillState.awaiting && !verifiedAfterProof) {
            return _say(language,
              'Your latest submitted proof for ${proof.month} is awaiting Admin verification. It is not counted as paid yet.',
              'Hinihintay pa ang verification ng Admin sa pinakahuling proof mo para sa ${proof.month}. Hindi pa ito counted bilang bayad.',
            );
          }
          if ((proof.rejectionReason?.trim().isNotEmpty ?? false) &&
              !proof.hasProof &&
              !verifiedAfterProof) {
            return _say(language,
              'Your latest payment proof for ${proof.month} was rejected. Check the Admin reason in History > Payments before submitting a new proof.',
              'Na-reject ang pinakahuling payment proof mo para sa ${proof.month}. Tingnan ang dahilan ng Admin sa History > Payments bago magsumite ulit.',
            );
          }
          if (verifiedAfterProof || proof.isSettled) {
            return _say(language,
              'The latest proof record for ${proof.month} has a verified payment date of ${fmtDate(proof.paymentDate ?? proof.proofSubmittedAt!)}. Check History > Payments for the amount and full bill status.',
              'May verified payment date na ${fmtDate(proof.paymentDate ?? proof.proofSubmittedAt!)} ang pinakahuling proof record para sa ${proof.month}. Tingnan ang History > Payments para sa halaga at buong status.',
            );
          }
        }
        if (withPaymentDate.isEmpty) {
          return _say(language,
            'I do not see a verified payment date in the billing records currently loaded.',
            'Wala akong nakikitang verified payment date sa kasalukuyang billing records.',
          );
        }
        final latest = withPaymentDate.first;
        return _say(language,
          'Your latest recorded payment is for ${latest.month}, dated ${fmtDate(latest.paymentDate!)}. ${money(latest.amountPaid)} is verified for that bill${latest.paymentMethod?.trim().isNotEmpty == true ? ' via ${latest.paymentMethod!.trim()}' : ''}. ${latest.outstandingBalance > 0 ? '${money(latest.outstandingBalance)} remains due.' : 'The bill is fully paid.'}',
          'Ang pinakahuling naitalang bayad mo ay para sa ${latest.month}, noong ${fmtDate(latest.paymentDate!)}. ${money(latest.amountPaid)} ang verified para sa bill na iyon${latest.paymentMethod?.trim().isNotEmpty == true ? ' gamit ang ${latest.paymentMethod!.trim()}' : ''}. ${latest.outstandingBalance > 0 ? '${money(latest.outstandingBalance)} pa ang balanse.' : 'Bayad na nang buo ang bill.'}',
        );

      case _Intent.maintenanceCount:
      case _Intent.maintenanceStatus:
        if (maintenanceDataLoading) {
          return _say(language, 'I am still loading your maintenance reports.',
              'Kinukuha ko pa ang maintenance reports mo.');
        }
        if (maintenanceDataUnavailable) {
          return _say(language,
            'Your maintenance reports could not be loaded, so I cannot confirm their status right now.',
            'Hindi ma-load ang maintenance reports mo kaya hindi ko makukumpirma ang status ngayon.',
          );
        }
        final reports = [...maintenance]
          ..sort((a, b) => (b.createdAt ?? DateTime(2000))
              .compareTo(a.createdAt ?? DateTime(2000)));
        if (intent == _Intent.maintenanceCount) {
          final active = reports.where((item) => item.status != 'resolved').length;
          return _say(language,
            'You have ${reports.length} report(s) in your history, and $active are not marked resolved.',
            'May ${reports.length} report sa history mo at $active ang hindi pa marked resolved.',
          );
        }
        if (reports.isEmpty) {
          return _say(language, 'There are no maintenance reports in your account yet.',
              'Wala pang maintenance report sa account mo.');
        }
        final ticket = RegExp(r'mr-[a-z0-9]+', caseSensitive: false)
            .firstMatch(q)
            ?.group(0);
        final selected = ticket == null
            ? reports.first
            : reports.where((item) =>
                item.ticket.toLowerCase() == ticket.toLowerCase()).firstOrNull;
        if (selected == null) {
          return _say(language,
            'I could not find report $ticket in your own report history. You can check ticket numbers in History > Reports.',
            'Hindi ko makita ang report na $ticket sa sarili mong report history. Tingnan ang ticket number sa History > Reports.',
          );
        }
        final update = selected.adminFeedback?.trim().isNotEmpty == true
            ? selected.adminFeedback!.trim()
            : selected.completionNotes?.trim().isNotEmpty == true
                ? selected.completionNotes!.trim()
                : null;
        final staff = selected.assignedName?.trim().isNotEmpty == true
            ? selected.assignedName!.trim()
            : null;
        return _say(language,
          '${selected.ticket} (${selected.category}) is ${selected.statusLabel.toLowerCase()}${selected.createdAt == null ? '' : ', reported ${fmtDate(selected.createdAt!)}'}${staff == null ? '' : ', assigned to $staff'}${update == null ? '' : '. Latest update: $update'}.',
          '${selected.ticket} (${selected.category}) ay ${selected.statusLabel.toLowerCase()}${selected.createdAt == null ? '' : ', ini-report noong ${fmtDate(selected.createdAt!)}'}${staff == null ? '' : ', naka-assign kay $staff'}${update == null ? '' : '. Pinakahuling update: $update'}.',
        );

      case _Intent.latestAnnouncement:
      case _Intent.announcementList:
        if (announcementsDataLoading) {
          return _say(language, 'I am still loading announcements for Tenants.',
              'Kinukuha ko pa ang mga anunsyo para sa Tenants.');
        }
        if (announcementsDataUnavailable) {
          return _say(language,
            'Tenant announcements could not be loaded right now. Please retry Home > Announcements.',
            'Hindi ma-load ngayon ang mga anunsyo para sa Tenants. I-retry ang Home > Announcements.',
          );
        }
        if (announcements.isEmpty) {
          return _say(language, 'There are no announcements available to your account right now.',
              'Walang anunsyong available sa account mo ngayon.');
        }
        final latest = [...announcements]
          ..sort((a, b) => (b.postedAt ?? DateTime(2000))
              .compareTo(a.postedAt ?? DateTime(2000)));
        final item = latest.first;
        return _say(language,
          'Latest announcement: “${item.title}.” ${item.message}${item.postedAt == null ? '' : ' Posted ${fmtDate(item.postedAt!)}.'}',
          'Pinakabagong anunsyo: “${item.title}.” ${item.message}${item.postedAt == null ? '' : ' Inilathala noong ${fmtDate(item.postedAt!)}.'}',
        );

      case _Intent.rules:
      case _Intent.guidance:
        break;

      case _Intent.unsupported:
        return _say(language,
          'I can only provide information from your own Tenant account. I cannot look up another resident’s private records.',
          'Makakapagbigay lang ako ng impormasyon mula sa sarili mong Tenant account. Hindi ko puwedeng tingnan ang pribadong records ng ibang residente.',
        );
    }

    final rule = DormRules.match(q);
    if (rule != null) return isFilipino ? rule.tl : rule.en;
    return _appGuidance(q, language) ??
        _say(language,
          'I can answer questions using your DormEase profile, bills, payment records, maintenance reports, tenant announcements, and dorm rules. I cannot see other residents’ records or make account changes. Please rephrase your question or contact the front desk for something outside that information.',
          'Makakasagot ako gamit ang DormEase profile, bills, payment records, maintenance reports, anunsyo para sa tenants, at dorm rules mo. Hindi ko nakikita ang records ng ibang residente at hindi ako makakapagbago ng account. Paki-rephrase ang tanong o kontakin ang front desk para sa ibang impormasyon.',
        );
  }

  String? _appGuidance(String q, _Language language) {
    bool has(List<String> terms) => terms.any(q.contains);
    if (has(['payment history', 'payment records', 'view payments', 'history of payments'])) {
      return _say(language,
        'Open History and choose Payments to review your bill periods, submitted proofs, verified amounts, and payment dates.',
        'Buksan ang History at piliin ang Payments para makita ang bills, mga ipinasa mong proof, verified na halaga, at petsa ng bayad.',
      );
    }
    if (has(['how do i pay', 'how to pay', 'gcash', 'upload proof', 'paano magbayad', 'resibo'])) {
      return _say(language,
        'Open Home or History > Payments, choose an eligible bill, and tap Upload Proof. Enter the amount you actually paid and attach its receipt. A proof remains pending until Admin verifies it; this assistant cannot mark a payment as paid.',
        'Buksan ang Home o History > Payments, pumili ng eligible na bill, at pindutin ang Upload Proof. Ilagay ang totoong halagang binayad at i-attach ang resibo. Pending ang proof hanggang ma-verify ng Admin; hindi kayang markahan ng assistant na bayad ang bill.',
      );
    }
    if (has(['report issue', 'report a problem', 'maintenance', 'sira', 'repair'])) {
      return _say(language,
        'Tap Report at the bottom of Home to open the maintenance form for your assigned room. Your submitted reports and status updates are under History > Reports.',
        'Pindutin ang Report sa ibaba ng Home para buksan ang maintenance form para sa naka-assign mong kwarto. Nasa History > Reports ang mga report at status update mo.',
      );
    }
    if (has(['password', 'forgot password', 'change password', 'nakalimutan password'])) {
      return _say(language,
        'Use Profile > Change password while signed in. If you cannot sign in, use Forgot password on the sign-in screen to request a reset email.',
        'Gamitin ang Profile > Change password habang naka-sign in. Kung hindi ka makapag-sign in, pindutin ang Forgot password sa login screen para humingi ng reset email.',
      );
    }
    if (has(['notification', 'notifications', 'reminder'])) {
      return _say(language,
        'Open the notification bell on Home to review bill, maintenance, and announcement updates available to your account.',
        'Buksan ang notification bell sa Home para makita ang bill, maintenance, at announcement updates para sa account mo.',
      );
    }
    if (has(['contact', 'admin', 'front desk', 'help', 'tulong', 'kausapin'])) {
      return _say(language,
          'For an account correction or a request that changes a record, contact the dorm Admin or front desk. I can only explain the information shown in your account.');
    }
    return null;
  }

  _Intent? _classify(String q, {_Intent? followUp}) {
    bool has(List<String> terms) => terms.any(q.contains);
    if (RegExp(r'^(how much|magkano|hm)$').hasMatch(q)) {
      if (followUp == _Intent.monthlyRent) return _Intent.monthlyRent;
      if (followUp == _Intent.lateFees) return _Intent.lateFees;
      if (followUp == _Intent.billAvailability ||
          followUp == _Intent.dueDate ||
          followUp == _Intent.outstanding) {
        return _Intent.outstanding;
      }
    }
    if (RegExp(r'^(status|update|any update)$').hasMatch(q) &&
        (followUp == _Intent.maintenanceStatus ||
            followUp == _Intent.maintenanceCount)) {
      return _Intent.maintenanceStatus;
    }
    if (has(['another tenant', 'other tenant', 'someone else payment', 'other person balance'])) {
      return _Intent.unsupported;
    }
    if (has(['my name', 'what is my name', 'what is my full name', 'pangalan ko', 'ano pangalan ko', 'sino ako'])) return _Intent.identity;
    if (has(['my tenant status', 'my account status', 'status ng tenant', 'status ng account', 'active ba account', 'tenant status'])) return _Intent.profileStatus;
    if (has(['good payer', 'on time payer', 'on-time payer', 'consistent payer', 'consistent ba ako magbayad'])) return _Intent.payerAssessment;
    if (has(['how many payments', 'payments have i made', 'how many bills have i paid', 'ilang bayad', 'ilang bill ang bayad', 'completed payment'])) return _Intent.paymentCount;
    if (has(['late fee', 'late fees', 'penalty', 'penalties', 'multa', 'may penalty', 'may late'])) return _Intent.lateFees;
    if (has(['last payment', 'latest payment', 'recent payment', 'huling bayad', 'pinakahuling bayad'])) return _Intent.lastPayment;
    if (has(['verified', 'verification', 'awaiting admin', 'pending proof', 'payment proof', 'submitted proof', 'na-verify', 'verified na ba'])) return _Intent.paymentVerification;
    if (has(['maintenance report', 'report status', 'status of my report', 'status ng report', 'issue resolved', 'has my issue', 'resolved na ba', 'maintenance request'])) {
      return _Intent.maintenanceStatus;
    }
    if (has(['how many report', 'active report', 'ilang report', 'reports do i have'])) return _Intent.maintenanceCount;
    if (has(['announcement', 'announcements', 'latest notice', 'may anunsyo', 'may announcement', 'abiso'])) return _Intent.latestAnnouncement;
    if (has(['monthly rent', 'rent per month', 'per month', 'each month', 'every month', 'bawat buwan', 'kada buwan']) &&
        has(['how much', 'amount', 'rate', 'magkano', 'hm', 'rent', 'upa'])) {
      return _Intent.monthlyRent;
    }
    if (has(['how much do i owe', 'outstanding', 'balance', 'magkano utang', 'magkano balance', 'natitira', 'dapat bayaran'])) return _Intent.outstanding;
    if (has(['when is my next billing', 'next billing', 'when is my bill due', 'when is rent due', 'due date', 'kailan due', 'kelan due', 'kailan ang bayad', 'kelan ang bayad', 'due ng rent', 'when is the due'])) return _Intent.dueDate;
    if (q == 'when' || q == 'when?' || q == 'kailan' || q == 'kelan') {
      if (followUp == _Intent.billAvailability || followUp == _Intent.outstanding || followUp == _Intent.dueDate) return _Intent.dueDate;
    }
    if (has(['do i have a bill', 'do i have any bill', 'unpaid bill', 'available bill', 'avail bill', 'meron na ba akong bill', 'may bill na ba ako', 'may bill ba ako', 'may utang pa ba', 'bill ko']) ||
        (has(['bill']) && has(['avail', 'available', 'meron', 'may', 'unpaid', 'pending']))) {
      return _Intent.billAvailability;
    }
    if (has(['rent', 'upa', 'how much']) && has(['how much', 'magkano', 'rate'])) return _Intent.monthlyRent;
    if (has(['room', 'bed', 'bunk', 'kwarto', 'kuwarto', 'kama', 'assignment'])) return _Intent.room;
    if (has(['rules', 'policy', 'patakaran', 'bawal', 'allowed ba', 'visitors', 'bisita', 'gate', 'quiet hour', 'late payment'])) return _Intent.rules;
    if (has(['how do i', 'where can i', 'paano', 'saan', 'help me'])) return _Intent.guidance;
    return null;
  }

  String _shorten(String value) {
    if (!_shortAnswers || value.length < 170) return value;
    final first = value.split(RegExp(r'(?<=[.!?])\s+')).first;
    return first.length < value.length ? first : value;
  }

  static String _normalize(String value) => value
      .toLowerCase()
      .replaceAll('’', "'")
      .replaceAll(RegExp(r'[^a-z0-9ñáéíóúü\s?/-]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static List<String> _splitQuestions(String value) => value
      .split(RegExp(r'\?+|\b(?:and also|also|and|at saka|tapos)\b'))
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty)
      .toList();

  static _Language _detectLanguage(String q) => RegExp(
        r'\b(ano|paano|magkano|bayad|kailan|kelan|ba|ko|ako|nasaan|sira|upa|babayaran|saan|bakit|pwede|puwede|meron|mayroon|wala|naman|yung|ang|ng|sa|may|kada|buwan|utang|kwarto|kuwarto|kama)\b',
      ).hasMatch(q)
          ? _Language.filipino
          : _Language.english;

  static _Language? _requestedLanguage(String q) {
    final requestsEnglish = q.contains('english') || q.contains('in english');
    final requestsFilipino = q.contains('tagalog') || q.contains('filipino');
    if (!requestsEnglish && !requestsFilipino) return null;
    if (q.contains('ayoko tagalog') || q.contains('english')) {
      return _Language.english;
    }
    return _Language.filipino;
  }

  static bool _asksForShortAnswer(String q) =>
      q.contains('short answer') || q.contains('keep it short') || q.contains('maikli') || q.contains('short lang');
  static bool _asksForDetailedAnswer(String q) =>
      q.contains('more detail') || q.contains('explain fully') || q.contains('detalyado');

  static bool _isPreferenceOnly(String q) {
    final leftover = q
        .replaceAll(RegExp(r'\b(english|tagalog|filipino|in english|in tagalog|speak|answer|please|nga|naman|ayoko|gusto ko|short answer|keep it short|maikli|short lang|more detail|explain fully|detalyado|lang|sa)\b'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return leftover.isEmpty;
  }

  static String _say(_Language language, String english, [String? filipino]) =>
      language == _Language.english ? english : (filipino ?? english);

  static String _billingUnavailable(_Language language) => _say(
        language,
        'Your billing information is unavailable, so I cannot verify bill amounts or status right now. Please retry History > Payments.',
        'Hindi available ang billing information kaya hindi ko makukumpirma ang halaga o status ng bill ngayon. I-retry ang History > Payments.',
      );

  static DateTime _dateOnly(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  static String _billStatus(Bill bill) => switch (bill.state) {
        BillState.cancelled => 'cancelled',
        BillState.needsReview => 'needs Admin review',
        BillState.upcoming => 'upcoming',
        BillState.due => 'due',
        BillState.gracePeriod => 'in grace period',
        BillState.partiallyPaid => 'partially paid',
        BillState.overdue => 'overdue',
        BillState.overduePartiallyPaid => 'partially paid and overdue',
        BillState.awaiting => 'awaiting payment verification',
        BillState.paid => 'paid',
      };
}

/// Backwards-compatible stateless entry point used by focused unit tests.
/// Chat UI should keep an [AskAiSession] instance to preserve conversation
/// preferences and follow-up context.
class AskAiService {
  static const suggestions = AskAiSession.suggestions;

  static String answer(
    String question, {
    required AppUser user,
    Tenant? tenant,
    Room? room,
    required List<Bill> bills,
    List<Maintenance> maintenance = const [],
    List<Announcement> announcements = const [],
    bool billingDataUnavailable = false,
    bool roomDataUnavailable = false,
    bool roomDataLoading = false,
    bool maintenanceDataUnavailable = false,
    bool maintenanceDataLoading = false,
    bool announcementsDataUnavailable = false,
    bool announcementsDataLoading = false,
  }) =>
      AskAiSession().answer(
        question,
        user: user,
        tenant: tenant,
        room: room,
        bills: bills,
        maintenance: maintenance,
        announcements: announcements,
        billingDataUnavailable: billingDataUnavailable,
        roomDataUnavailable: roomDataUnavailable,
        roomDataLoading: roomDataLoading,
        maintenanceDataUnavailable: maintenanceDataUnavailable,
        maintenanceDataLoading: maintenanceDataLoading,
        announcementsDataUnavailable: announcementsDataUnavailable,
        announcementsDataLoading: announcementsDataLoading,
      );
}

enum _Language { english, filipino }

enum _Intent {
  identity,
  profileStatus,
  room,
  billAvailability,
  dueDate,
  monthlyRent,
  outstanding,
  lateFees,
  paymentCount,
  payerAssessment,
  lastPayment,
  paymentVerification,
  maintenanceCount,
  maintenanceStatus,
  latestAnnouncement,
  announcementList,
  rules,
  guidance,
  unsupported,
}

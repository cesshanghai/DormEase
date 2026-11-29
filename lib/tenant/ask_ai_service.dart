import '../core/models.dart';
import '../core/services/classifier.dart';
import '../core/widgets.dart';
import 'dorm_rules.dart';
import 'tenant_utils.dart';

/// Answers a resident's questions from her own data (bill, room) and the
/// dorm's Rules and Regulations (see dorm_rules.dart). It is keyword-based and works offline, in English and Filipino.
///
/// To use a real AI (Gemini, etc.) later, replace [answer] with a call to your
/// server. Never put the AI key inside the app.
class AskAiService {
  static const suggestions = [
    'How much is my rent?',
    'How do I pay?',
    'Where can I see my payment history?',
    'Late payment penalty',
    'Gate and quiet hours',
    'What are the rules?',
    'Paano mag-report ng sira?',
  ];

  static final _tagalog = RegExp(
      r'\b(ano|paano|magkano|bayad|kailan|ba|po|ko|ako|nasaan|sira|tulo|salamat|kwarto|kuwarto|gripo|ilaw|upa|babayaran|saan|bakit|ganon|ganun|bawal|pwede|puwede|meron|mayroon|wala|mga|naman|lang|kasi|yung|ang|ng|sa|may|ito|iyan|ba)\b');

  static String answer(String question,
      {required AppUser user,
      Tenant? tenant,
      required List<Bill> bills,
      bool billingDataUnavailable = false}) {
    final q = question.toLowerCase().trim();
    final tl = _tagalog.hasMatch(q);
    String t(String en, String fil) => tl ? fil : en;
    bool has(List<String> words) => words.any(q.contains);

    if (has([
          'hello',
          'hi ',
          'hey',
          'kumusta',
          'good morning',
          'good evening'
        ]) ||
        q == 'hi') {
      return t(
          'Hi ${user.firstName}! Ask me about your rent, your room, or how to report a problem.',
          'Hi ${user.firstName}! Itanong mo sa akin ang tungkol sa upa, kwarto, o kung paano mag-report ng sira.');
    }

    if (has(['thank', 'salamat'])) {
      return t(
          "You're welcome! Anything else?", 'Walang anuman! May iba pa ba?');
    }

    // Tenant-facing feature guidance. Personal facts below still come only
    // from the authenticated tenant profile and bills supplied by the app.
    if (has(
        ['payment history', 'recent payments', 'past payments', 'history'])) {
      if (billingDataUnavailable) {
        return t(
          'Your payment history could not be loaded right now. Open History > Payments and tap Retry. I will not guess or show a balance until your account data loads.',
          'Hindi ma-load ngayon ang payment history mo. Buksan ang History > Payments at pindutin ang Retry. Hindi ako manghuhula o magpapakita ng balanse hangga’t hindi naglo-load ang datos.',
        );
      }
      return t(
        'Open the History tab and choose Payments. It shows your bills, submitted proof, verified payments, and remaining balances. I can only help with information available in your own account.',
        'Buksan ang History tab at piliin ang Payments. Makikita roon ang iyong mga bill, payment proof, verified payments, at natitirang balanse. Impormasyon lang mula sa sarili mong account ang maibabahagi ko.',
      );
    }
    if (has([
      'awaiting verification',
      'still pending',
      'payment pending',
      'verify my payment'
    ])) {
      if (billingDataUnavailable) {
        return t(
          'Your bill information could not be loaded, so I cannot confirm a proof status. Refresh History > Payments or contact the dorm Admin if the problem continues.',
          'Hindi na-load ang impormasyon ng bill mo kaya hindi ko makukumpirma ang status ng proof. I-refresh ang History > Payments o kontakin ang dorm Admin kung magpatuloy ang problema.',
        );
      }
      final awaiting = bills.where((bill) => bill.state == BillState.awaiting);
      if (awaiting.isNotEmpty) {
        return t(
          'Your payment proof is submitted and is awaiting Admin verification. It is not counted as paid until it is verified. You can check its status in History > Payments.',
          'Naipasa na ang payment proof mo at hinihintay ang verification ng Admin. Hindi pa ito ibinabawas bilang bayad hangga’t hindi nave-verify. Tingnan ang status sa History > Payments.',
        );
      }
      return t(
        'I do not see a bill awaiting verification in the billing information currently loaded for your account. Refresh your bill history; if you recently submitted proof, contact the dorm Admin if it still does not appear.',
        'Wala akong nakikitang bill na naghihintay ng verification sa kasalukuyang billing information ng account mo. I-refresh ang bill history; kung nagsumite ka kamakailan ng proof at hindi pa rin ito lumalabas, kontakin ang dorm Admin.',
      );
    }
    if (has([
      'rejected payment',
      'payment rejected',
      'proof rejected',
      'rejected proof'
    ])) {
      final rejected = bills.where((bill) =>
          (bill.rejectionReason?.trim().isNotEmpty ?? false) && !bill.hasProof);
      return rejected.isNotEmpty
          ? t(
              'Your latest rejected proof includes an Admin reason in History > Payments. Review that note, then open the eligible bill and submit a new proof. A submitted proof does not mark the bill paid.',
              'May dahilan mula sa Admin para sa rejected proof sa History > Payments. Basahin ito, pagkatapos buksan ang eligible na bill at magsumite ng bagong proof. Hindi awtomatikong bayad ang bill kapag nagsumite ng proof.',
            )
          : t(
              'I do not see a rejected payment proof in the billing information currently loaded for your account. Check History > Payments for the latest status.',
              'Wala akong nakikitang rejected na proof sa kasalukuyang billing information ng account mo. Tingnan ang pinakabagong status sa History > Payments.',
            );
    }
    if (has([
      'pending move-in',
      'move in date',
      'move-in date',
      'when do i move'
    ])) {
      final date = tenant?.scheduledMoveInDate ?? tenant?.moveInDate;
      if (tenant?.status == 'pending') {
        return date == null
            ? t(
                'Your account is marked Pending, but no scheduled move-in date is available in your profile. Please contact the dorm Admin.',
                'Pending ang status ng account mo, pero walang nakatakdang move-in date sa profile mo. Makipag-ugnayan sa dorm Admin.',
              )
            : t(
                'Your account is Pending, with a scheduled move-in date of ${fmtDate(date)}. Pending means your move-in is scheduled; it is not an unapproved application. Contact the dorm Admin if the date has passed and your status has not updated.',
                'Pending ang account mo at nakatakda ang move-in sa ${fmtDate(date)}. Ibig sabihin nito ay naka-schedule ang paglipat mo, hindi na hindi naaprubahan ang application. Kontakin ang dorm Admin kung lumipas na ang petsa pero hindi nagbago ang status.',
              );
      }
      return t(
        'Your current account status is ${tenant?.status ?? 'unavailable'}. For a move-in schedule or correction, contact the dorm Admin.',
        'Ang kasalukuyang status ng account mo ay ${tenant?.status ?? 'hindi available'}. Para sa iskedyul o pagwawasto ng move-in, kontakin ang dorm Admin.',
      );
    }
    if (has(['notification', 'notifications', 'reminder'])) {
      return t(
        'Open the notifications bell on Home to review bill reminders and available account notices. Announcements are under Home > Announcements.',
        'Buksan ang bell ng notifications sa Home para makita ang mga bill reminder at notice para sa account mo. Nasa Home > Announcements ang mga anunsyo.',
      );
    }
    if (has(['move out', 'move-out', 'leave the dorm', 'end my stay'])) {
      return t(
        'Please contact the dorm Admin to process a move-out. Temporary absence does not end your tenancy or release your assigned bed.',
        'Makipag-ugnayan sa dorm Admin para iproseso ang move-out. Hindi tinatapos ng pansamantalang pag-alis ang tenancy mo o binibitawan ang naka-assign mong kama.',
      );
    }
    if (has([
      'another tenant',
      'other tenant',
      'someone else payment',
      'other person balance'
    ])) {
      return t(
        'No. DormEase keeps payment and personal information private to each tenant account. I can only discuss information loaded for your own account.',
        'Hindi. Pribado sa bawat tenant account ang payment at personal na impormasyon. Sarili mong account lang ang maaari kong talakayin.',
      );
    }
    if (has([
      'maintenance status',
      'request status',
      'track my report',
      'report progress'
    ])) {
      return t(
        'Open History > Reports to review your maintenance requests and their latest status. If a report is missing or its status looks wrong, contact the dorm Admin.',
        'Buksan ang History > Reports para makita ang maintenance request at pinakabagong status nito. Kung nawawala ang report o mali ang status, kontakin ang dorm Admin.',
      );
    }

    // ---- "do I pay if I damage something?" (before the rent branch grabs "bayad")
    final asksCost = has([
      'bayad',
      'babayaran',
      'magbayad',
      'pay',
      'cost',
      'gastos',
      'hati',
      'split',
      'charge',
      'responsible',
      'liable'
    ]);
    final mentionsDamage = has([
      'nasira',
      'masira',
      'sinira',
      'nabasag',
      'damage',
      'broke',
      'broken',
      'pinsala'
    ]);
    if (asksCost && mentionsDamage) {
      return tl ? DormRules.damageCost.tl : DormRules.damageCost.en;
    }

    // ---- how to pay (check before "rent" so "how do I pay my rent" lands here)
    if (has([
      'how do i pay',
      'how to pay',
      'gcash',
      'proof',
      'upload',
      'paano magbayad',
      'paano bayaran',
      'resibo',
      'receipt'
    ])) {
      return t(
          'After paying through your accepted method, open Home and tap "Upload Proof". Enter the amount paid and attach a clear receipt image from your camera or gallery. The proof stays pending until Admin verifies it; a partial payment can leave a balance due.',
          'Pagkatapos magbayad gamit ang tinatanggap na paraan, buksan ang Home at pindutin ang "Upload Proof". Ilagay ang halagang binayad at mag-attach ng malinaw na resibo mula sa camera o gallery. Pending ang proof hanggang ma-verify ng Admin; maaaring may matirang balanse kung partial ang bayad.');
    }

    // ---- other rooms / transfers: the app cannot see other rooms' beds
    if (has([
      'available room',
      'another room',
      'other room',
      'vacant',
      'vacancy',
      'free bed',
      'empty bed',
      'change room',
      'transfer',
      'bakante',
      'ibang kwarto',
      'ibang kuwarto',
      'lipat ng kwarto',
      'palit ng kwarto'
    ])) {
      return t(
          "I can't see which rooms have free beds. Please ask the front desk if there is a vacancy or if you can transfer rooms.",
          'Hindi ko makita kung aling kwarto ang may bakanteng kama. Magtanong sa front desk kung may bakante o kung pwede kang lumipat ng kwarto.');
    }

    // ---- dorm rules and regulations (deposit, penalties, utilities, house rules)
    final rule = DormRules.match(q);
    if (rule != null) return tl ? rule.tl : rule.en;

    // ---- rent / bill
    if (has([
      'rent',
      'bill',
      'due',
      'balance',
      'magkano',
      'upa',
      'babayaran',
      'bayad',
      'kailan'
    ])) {
      if (billingDataUnavailable) {
        return t(
          'Your billing information could not be loaded, so I cannot confirm your amount or due date. Retry History > Payments before relying on a balance.',
          'Hindi na-load ang billing information mo kaya hindi ko makukumpirma ang halaga o due date. I-retry ang History > Payments bago umasa sa balanse.',
        );
      }
      final open = openBill(bills);
      if (open == null) {
        return bills.isEmpty
            ? t('You have no bill yet. Your admin will generate your monthly bill.',
                'Wala ka pang bill. Gagawa ang admin ng monthly bill mo.')
            : t('You have no unpaid bill. Thank you for paying on time!',
                'Wala kang hindi pa nababayarang bill. Salamat sa pagbabayad!');
      }
      if (open.state == BillState.needsReview) {
        return t(
          'This bill has an unsupported status. Its balance cannot be confirmed here; contact the dorm admin before paying.',
          'Hindi makumpirma ang status ng bill na ito. Makipag-ugnayan muna sa dorm admin bago magbayad.',
        );
      }
      final extra = open.lateFeeOutstanding > 0
          ? ' (${money(open.lateFeeOutstanding)} late fees outstanding)'
          : '';
      final status = switch (open.state) {
        BillState.cancelled => t(
            'This bill was cancelled by the Admin and is not payable.',
            'Kinansela ng admin ang bill na ito at hindi na ito babayaran.'),
        BillState.upcoming => t(
            'This bill is upcoming and is due ${fmtDate(open.dueDate)}.',
            'Paparating pa lang ang bill na ito at due sa ${fmtDate(open.dueDate)}.'),
        BillState.needsReview => t(
            'This bill needs Admin review before payment.',
            'Kailangan munang suriin ng admin ang bill na ito.'),
        BillState.awaiting => t(
            'Your proof is waiting for the admin to verify.',
            'Hinihintay pa ang verification ng admin sa proof mo.'),
        BillState.overdue => t('It is ${open.daysLate} day(s) overdue.',
            'Lampas na ito ng ${open.daysLate} araw.'),
        BillState.overduePartiallyPaid => t(
            'It is ${open.daysLate} day(s) overdue with ${money(open.outstandingBalance)} still outstanding.',
            'Lampas na ito ng ${open.daysLate} araw at ${money(open.outstandingBalance)} pa ang balanse.'),
        BillState.gracePeriod => t(
            'Your bill is in the 7-day grace period. No late fee applies yet.',
            'Nasa 7-araw na palugit pa ang bill mo. Wala pang late fee.'),
        BillState.partiallyPaid => t(
            '${money(open.outstandingBalance)} remains after your partial payment.',
            '${money(open.outstandingBalance)} pa ang natitira pagkatapos ng partial payment.'),
        _ =>
          t('Please pay before the due date.', 'Magbayad bago ang due date.'),
      };
      return t(
          'Your open bill has ${money(open.rentOutstanding)} rent remaining$extra. Total outstanding is ${money(open.outstandingBalance)}, due ${fmtDate(open.dueDate)}. $status',
          'May natitirang upa na ${money(open.rentOutstanding)}$extra. Kabuuang balanse ay ${money(open.outstandingBalance)}, due sa ${fmtDate(open.dueDate)}. $status');
    }

    // ---- report a problem
    final category = q.length >= 4 ? detectCategory(q) : null;
    if (has([
          'report',
          'issue',
          'problem',
          'broken',
          'repair',
          'maintenance',
          'sira',
          'ayos',
          'tulo'
        ]) ||
        category != null) {
      final guess = category == null
          ? ''
          : t(' It sounds like a $category issue.',
              ' Mukhang $category issue ito.');
      return t(
          'Tap the QR button at the bottom, scan the QR code on your room door, then add a photo and a short description.$guess',
          'Pindutin ang QR button sa ibaba, i-scan ang QR code sa pinto ng kwarto, tapos mag-add ng litrato at maikling paliwanag.$guess');
    }

    // ---- room
    if (has(['room', 'bed', 'kwarto', 'kuwarto', 'kama'])) {
      if (tenant?.roomId == null) {
        return t(
            'You are not assigned to a room yet. Please ask the front desk.',
            'Wala ka pang naka-assign na kwarto. Magtanong sa front desk.');
      }
      final bed =
          (tenant!.bedNumber ?? '').isEmpty ? '' : ', Bed ${tenant.bedNumber}';
      return t('You are in ${roomLabel(tenant.roomNumber)}$bed.',
          'Nasa ${roomLabel(tenant.roomNumber)}$bed ka.');
    }

    // ---- password
    if (has(['password', 'forgot', 'nakalimutan', 'login', 'sign in'])) {
      return t(
          'Go to Profile > Change password. If you forgot it, tap "Forgot password?" on the sign-in screen and we will email you a reset link.',
          'Pumunta sa Profile > Change password. Kung nakalimutan mo, pindutin ang "Forgot password?" sa sign-in screen at magpapadala kami ng reset link sa email mo.');
    }

    // ---- announcements / contact
    if (has(['announcement', 'balita', 'abiso'])) {
      return t('Open Home and tap "Announcements" to see the latest notices.',
          'Buksan ang Home at pindutin ang "Announcements" para makita ang mga abiso.');
    }
    if (has(['contact', 'admin', 'front desk', 'help', 'tulong', 'kausapin'])) {
      return t(
          'For anything I cannot answer, please talk to the dorm front desk or your administrator.',
          'Para sa hindi ko masagot, makipag-usap sa front desk o sa admin ng dorm.');
    }

    if (q.length < 20 && has(['bakit', 'why', 'ganon', 'ganun'])) {
      return t(
          'Could you tell me which rule or topic you mean? For example: "late payment penalty", "gate hours", or "visitors".',
          'Alin pong patakaran o paksa ang tinutukoy mo? Halimbawa: "penalty sa late", "oras ng gate", o "bisita".');
    }

    return t(
        "I'm not sure about that. I can help with your rent, how to pay, your room, and reporting a problem. For anything else, please ask the front desk.",
        'Hindi ako sigurado diyan. Matutulungan kita sa upa, kung paano magbayad, sa kwarto mo, at sa pag-report ng sira. Para sa iba, magtanong sa front desk.');
  }
}

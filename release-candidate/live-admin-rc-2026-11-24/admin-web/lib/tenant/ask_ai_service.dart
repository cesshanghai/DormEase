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
    'Late payment penalty',
    'Gate and quiet hours',
    'What are the rules?',
    'Paano mag-report ng sira?',
  ];

  static final _tagalog = RegExp(
      r'\b(ano|paano|magkano|bayad|kailan|ba|po|ko|ako|nasaan|sira|tulo|salamat|kwarto|kuwarto|gripo|ilaw|upa|babayaran|saan|bakit|ganon|ganun|bawal|pwede|puwede|meron|mayroon|wala|mga|naman|lang|kasi|yung|ang|ng|sa|may|ito|iyan|ba)\b');

  static String answer(String question,
      {required AppUser user, Tenant? tenant, required List<Bill> bills}) {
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
          'Pay your rent through GCash, then open Home and tap "Upload Proof". Attach the screenshot and sign. The admin will verify it and your bill becomes Paid.',
          'Magbayad sa GCash, tapos buksan ang Home at pindutin ang "Upload Proof". I-attach ang screenshot at pumirma. I-ve-verify ito ng admin at magiging Paid ang bill mo.');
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
      final open = openBill(bills);
      if (open == null) {
        return bills.isEmpty
            ? t('You have no bill yet. Your admin will generate your monthly bill.',
                'Wala ka pang bill. Gagawa ang admin ng monthly bill mo.')
            : t('You have no unpaid bill. Thank you for paying on time!',
                'Wala kang hindi pa nababayarang bill. Salamat sa pagbabayad!');
      }
      final extra = open.lateFeeOutstanding > 0
          ? ' (${money(open.lateFeeOutstanding)} late fees outstanding)' : '';
      final status = switch (open.state) {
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

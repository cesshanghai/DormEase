/// Narciso-Domingo Commercial Building - Rules and Regulations,
/// written as answers the Ask AI can give. Keep the wording in sync with the
/// printed rules; if the rules change, edit the entries below.
class DormRule {
  final List<String> keys; // lowercase words/phrases that trigger this answer
  final String en, tl;
  const DormRule(this.keys, this.en, this.tl);
}

class DormRules {
  /// The first rule whose keyword appears in [q] (lowercase). More specific rules come first.
  static DormRule? match(String q) {
    for (final r in _rules) {
      if (r.keys.any(q.contains)) return r;
    }
    return null;
  }

  /// "Do I have to pay if I damage something?" (asked about cost, not about reporting).
  static const damageCost = DormRule(
    [],
    'If something is damaged, you may be charged for the repair or replacement.\n'
        '- Report the damage to management right away using the Report button on Home.\n'
        '- If the person responsible will not admit it, the total cost is split equally among all roommates.\n'
        '- Your security deposit cannot be used to pay for current damages.\n'
        '- If total damages go over 50% of your security deposit, an Eviction Notice is issued and you must settle everything within 14 days.',
    'Kapag may nasirang gamit, maaari kang singilin sa pagpapaayos o pagpapalit nito.\n'
        '- I-report agad sa management ang sira gamit ang Report button sa Home.\n'
        '- Kung walang umaamin kung sino ang may gawa, hahatiin nang pantay sa lahat ng roommates ang kabuuang gastos.\n'
        '- Hindi pwedeng gamitin ang security deposit mo pambayad sa kasalukuyang sira.\n'
        '- Kapag lampas 50% ng security deposit ang kabuuang sira, maglalabas ng Eviction Notice at kailangan mong bayaran ang lahat sa loob ng 14 na araw.',
  );

  static const _rules = <DormRule>[
    // ------------------------------------------------------------ eviction
    DormRule(
      ['evict', 'eviction', 'paalisin', 'palayasin', 'warning letter'],
      'Eviction rules:\n'
          '- If you still have an unpaid balance and penalties on the first consecutive 15-day collection day, management issues a formal Eviction Warning Letter.\n'
          '- If damages go over 50% of your security deposit, an immediate Eviction Notice is issued. You must settle everything within 14 calendar days (weekends and holidays included), or you will be evicted.\n'
          '- If your balance is more than your deposit, management may hold your personal property before taking legal action.',
      'Tungkol sa eviction:\n'
          '- Kung may balance at penalty ka pa rin sa unang 15-day na collection day, magpapadala ang management ng formal Eviction Warning Letter.\n'
          '- Kung lampas 50% ng security deposit mo ang sira, agad na maglalabas ng Eviction Notice. Kailangan mong bayaran ang lahat sa loob ng 14 na araw (kasama ang weekends at holidays), kundi ay mapapaalis ka.\n'
          '- Kung mas malaki ang balance mo kaysa sa deposit, maaaring hawakan ng management ang mga gamit mo bago magsampa ng kaso.',
    ),

    // ------------------------------------------------- move-out / deposit
    DormRule(
      [
        'move out',
        'move-out',
        'moveout',
        'lease',
        'termination',
        'terminate',
        'cancel',
        'umalis',
        'lilipat',
        'lumipat'
      ],
      'Moving out:\n'
          '- You must give a formal one-month move-out notice. If you do not, half (1/2) of your security deposit is deducted automatically.\n'
          '- If you give a lease termination notice during a short-term stay of 9 months or less, the whole security deposit is forfeited.\n'
          '- Cancelling before your scheduled move-in also forfeits the entire deposit.',
      'Kapag aalis na:\n'
          '- Kailangan ang formal na one-month move-out notice. Kapag wala, awtomatikong ibabawas ang kalahati (1/2) ng security deposit mo.\n'
          '- Kapag nag-notice ka ng pagtatapos ng lease sa loob ng 9 na buwan o mas maikli, mawawala ang buong deposit.\n'
          '- Kapag nag-cancel ka bago ang scheduled move-in, mawawala rin ang buong deposit.',
    ),
    DormRule(
      ['deposit', 'refund', 'forfeit', 'ibabalik'],
      'Security deposit rules:\n'
          '- It is only for your final move-out. You cannot use it to pay monthly rent or current damages.\n'
          '- The whole deposit is forfeited if you cancel before your move-in date, or if you give a lease termination notice within 9 months or less of staying.\n'
          '- Half (1/2) is deducted if you do not give a formal one-month move-out notice.\n'
          '- If damages exceed 50% of the deposit, an Eviction Notice is issued.',
      'Tungkol sa security deposit:\n'
          '- Para lang ito sa huling pag-alis mo. Hindi ito pwedeng gamitin pambayad ng upa o ng kasalukuyang sira.\n'
          '- Mawawala ang buong deposit kapag nag-cancel ka bago ang move-in, o nag-notice ng termination sa loob ng 9 na buwan o mas maikli.\n'
          '- Kalahati (1/2) ang ibabawas kapag hindi ka nagbigay ng formal one-month move-out notice.\n'
          '- Kapag lampas 50% ng deposit ang sira, maglalabas ng Eviction Notice.',
    ),

    // ------------------------------------------------ rent rules / penalties
    DormRule(
      [
        'rent increase',
        'increase',
        'rent adjustment',
        'adjust',
        'tataas',
        'taas ng upa',
        'taas ng rent'
      ],
      'Management may adjust the monthly rent depending on the economy, inflation, or rising costs. If the rent goes up, you must add to your security deposit so it matches the new rate. Any change is announced at least 30 days before it takes effect.',
      'Maaaring baguhin ng management ang monthly rent depende sa ekonomiya, inflation, o pagtaas ng gastos. Kapag tumaas ang upa, kailangan mong dagdagan ang security deposit para tumapat sa bagong rate. Ipapaalam ito nang hindi bababa sa 30 araw bago ipatupad.',
    ),
    DormRule(
      [
        'penalt',
        'late fee',
        'late pay',
        'pay late',
        'paid late',
        'multa',
        'overdue',
        'nahuli',
        'huli sa bayad',
        'delay'
      ],
      'Late payment of rent:\n'
          '- Rent is due on the last day of every month. Base rent is ₱1,500 per month (your room\'s rate is shown on Home).\n'
          '- Even a 1-day delay is late. Days 1-15 overdue: a ₱100 penalty is added on the 15th of the next month (₱1,600 total).\n'
          '- End of the next month (cutoff): another ₱50 is added (₱150 penalty in all), so the overdue month becomes ₱1,650. With the current month\'s ₱1,500, the Grand Total Due is ₱3,150.\n'
          '- Late payers are collected every 15 days. If you still cannot settle on the first 15-day collection day, you get a formal Eviction Warning Letter.',
      'Pag-late sa bayad ng upa:\n'
          '- Due ang upa sa huling araw ng buwan. Ang base rent ay ₱1,500 kada buwan (nasa Home ang rate ng kwarto mo).\n'
          '- Kahit 1 araw na delay ay late na. Day 1-15 overdue: may ₱100 na penalty na idadagdag sa ika-15 ng susunod na buwan (₱1,600 lahat).\n'
          '- Sa katapusan ng susunod na buwan (cutoff): may dagdag na ₱50 (₱150 na ang kabuuang penalty), kaya ₱1,650 ang buwang overdue. Kasama ang ₱1,500 ng kasalukuyang buwan, ang Grand Total ay ₱3,150.\n'
          '- Kapag late, kokolektahin ka tuwing 15 araw. Kapag hindi ka pa rin nakabayad sa unang 15-day na collection day, bibigyan ka ng formal Eviction Warning Letter.',
    ),
    DormRule(
      [
        'collection',
        'collect',
        'kolekta',
        'schedule of payment',
        'on-time payer',
        'on time payer'
      ],
      'Collection schedule: on-time payers are collected once a month, at the end of the month. Late payers are collected every 15 days until the balance is settled.',
      'Iskedyul ng koleksyon: ang mga on-time magbayad ay kinokolekta isang beses kada buwan, sa katapusan ng buwan. Ang mga late ay kinokolekta tuwing 15 araw hanggang mabayaran ang balance.',
    ),

    // ------------------------------------------------------------ utilities
    DormRule(
      [
        'utilit',
        'submeter',
        'sub-meter',
        'electric bill',
        'electricity',
        'water bill',
        'kuryente bill',
        'bill sa kuryente',
        'bill sa tubig',
        'meralco'
      ],
      'Utilities (electricity and water):\n'
          '- Each room has its own electric submeter. The total bill is split equally among everyone in the room at the end of each month.\n'
          '- You may use any appliance if all your roommates agree.\n'
          '- A utility bill is due within 7 days after the billing date.\n'
          '- If unpaid by the 15th, a ₱50 penalty is added. If still unpaid by the end of the month (cutoff), another ₱50 is added.',
      'Utilities (kuryente at tubig):\n'
          '- May sariling electric submeter ang bawat kwarto. Hahatiin nang pantay ang kabuuang bill sa lahat ng nasa kwarto sa katapusan ng buwan.\n'
          '- Pwede kang gumamit ng kahit anong appliance basta pumayag ang mga ka-roommate mo.\n'
          '- Due ang utility bill sa loob ng 7 araw pagkatapos ng billing date.\n'
          '- Kapag hindi nabayaran sa ika-15, may ₱50 na penalty. Kapag hindi pa rin nabayaran sa katapusan ng buwan (cutoff), may dagdag pang ₱50.',
    ),

    // ------------------------------------------------------- house rules
    DormRule(
      [
        'gate',
        'curfew',
        'quiet hour',
        'quite hour',
        'quiet',
        'noise',
        'ingay',
        'closing time',
        'what time',
        'oras ng uwi',
        'umuwi ng gabi',
        'uwi ng gabi',
        'oras ng gate'
      ],
      'Gate and quiet hours: the gate is locked at 10:00 PM and opens at 6:00 AM. Please keep absolute silence between those hours.',
      'Oras ng gate at katahimikan: nakasara ang gate ng 10:00 PM at bubukas ng 6:00 AM. Dapat ay lubos na tahimik sa pagitan ng mga oras na iyon.',
    ),
    DormRule(
      ['visit', 'bisita', 'guest', 'family member', 'boyfriend', 'friend over'],
      'Visiting policy: only immediate family members may visit. They must show proof of relationship or a valid ID and sign the logbook before entering. Visits are only allowed from 6:00 AM to 6:00 PM.',
      'Patakaran sa bisita: immediate family members lang ang pwedeng bumisita. Kailangan nilang magpakita ng patunay ng relasyon o valid ID at pumirma sa logbook bago pumasok. Mula 6:00 AM hanggang 6:00 PM lang ang bisita.',
    ),
    DormRule(
      [
        'damage',
        'refuse to admit',
        'who pays for',
        'sino magbabayad',
        'nasirang gamit',
        'nasira ko',
        'nasira akong',
        'sinira ko',
        'nabasag ko',
        'i broke',
        'i damaged'
      ],
      'Damage reports: report any room damage or maintenance problem to management right away using the Report button on Home. If something is damaged and the person responsible will not admit it, the full repair or replacement cost is split equally among all roommates.',
      'Tungkol sa sira: i-report agad sa management ang anumang sira o problema sa kwarto gamit ang Report button sa Home. Kung may nasirang gamit at hindi umaamin ang may gawa, hahatiin nang pantay ang buong gastos sa pagpapaayos o pagpapalit sa lahat ng roommates.',
    ),
    DormRule(
      ['inspection', 'inspect', 'weekly check', 'check ng kwarto'],
      'Weekly inspections: management may inspect your room every week to check how clean and well-kept the bedroom, kitchen, and bathroom are.',
      'Weekly inspection: maaaring suriin ng management ang kwarto mo kada linggo para tingnan ang linis at kondisyon ng bedroom, kusina, at banyo.',
    ),
    DormRule(
      ['kitchen', 'kusina', 'dishes', 'hugasan'],
      'Kitchen: throw all leftover food and scraps in the trash bin before washing dishes.',
      'Kusina: itapon sa basurahan ang lahat ng tira at tirang pagkain bago maghugas ng pinggan.',
    ),
    DormRule(
      [
        'bathroom',
        'comfort room',
        'banyo',
        'toilet rule',
        'flush',
        'sanitary',
        'napkin',
        'sachet',
        'fallen hair'
      ],
      'Bathroom (comfort room): do not flush sanitary pads, napkins, tissues, wipes, or trash down the toilet. After bathing, clean up plastic sachets and fallen hair from the floor and drain.',
      'Banyo (comfort room): huwag i-flush ang sanitary pads, napkins, tissue, wipes, o basura sa inidoro. Pagkatapos maligo, linisin at itapon ang mga plastic na sachet at buhok sa sahig at drain.',
    ),
    DormRule(
      [
        'vandal',
        'poke hole',
        'drive nail',
        'pako',
        'stick items',
        'sticker',
        'wall',
        'ceiling',
        'pader'
      ],
      'Bedroom: vandalism is strictly prohibited. Do not poke holes, drive nails, or stick items onto cabinets, walls, or ceilings. You are responsible for your cabinet and door keys.',
      'Bedroom: mahigpit na bawal ang vandalism. Huwag butasin, pakuan, o dikitan ng kung anu-ano ang cabinet, pader, o kisame. Ikaw ang responsable sa susi ng cabinet at pinto mo.',
    ),
    DormRule(
      ['laundry', 'labada', 'maglaba', 'basin'],
      'Laundry area: clean it after use and flush away leftover soap from the floor. Throw your trash in the bin and return all metal rods and basins to their original places.',
      'Laundry area: linisin pagkatapos gamitin at i-flush ang natirang sabon sa sahig. Itapon ang basura sa basurahan at ibalik ang lahat ng metal rods at palanggana sa dating lugar.',
    ),
    DormRule(
      ['trash', 'garbage', 'basura', 'bins', 'waste'],
      'Trash management: all trash bins must be lined with plastic bags. Throw away your garbage every day, especially kitchen waste, to prevent bugs and insects.',
      'Pamamahala ng basura: lahat ng basurahan ay dapat may plastic na lining. Itapon ang basura araw-araw, lalo na ang basura sa kusina, para iwas insekto.',
    ),
    DormRule(
      ['key', 'susi', 'door policy', 'slam'],
      'Door and key policy: return the room key to management right after opening your door. Close your door gently so it does not slam, to protect your privacy and belongings.',
      'Patakaran sa pinto at susi: ibalik sa management ang susi ng kwarto agad pagkatapos buksan ang pinto. Isara nang dahan-dahan ang pinto para hindi ito lumagabog, at para protektado ang privacy at mga gamit mo.',
    ),
    DormRule(
      ['cctv', 'surveillance', 'security policy', 'camera sa dorm'],
      'Security: the property is under 24/7 CCTV surveillance for your safety.',
      'Seguridad: 24/7 na may CCTV ang buong lugar para sa kaligtasan mo.',
    ),
    DormRule(
      [
        'smok',
        'yosi',
        'sigarilyo',
        'vape',
        'liquor',
        'alak',
        'beer',
        'inom',
        'drinking'
      ],
      'Strict ban: smoking and drinking liquor are strictly prohibited inside the premises.',
      'Mahigpit na bawal: bawal ang paninigarilyo at pag-inom ng alak sa loob ng lugar.',
    ),
    DormRule(
      [
        'appliance',
        'unplug',
        'circuit breaker',
        'breaker',
        'clip fan',
        'safety',
        'ligtas',
        'charger'
      ],
      'Safety: unplug all appliances, chargers, and cords when not in use or when leaving the room. The last person leaving for the weekend must turn off the main circuit breaker. Clip fans are allowed but must be used safely.',
      'Kaligtasan: i-unplug ang lahat ng appliance, charger, at kable kapag hindi ginagamit o aalis ng kwarto. Ang huling aalis para sa weekend ay dapat patayin ang main circuit breaker. Pwede ang clip fan basta ligtas ang paggamit.',
    ),
    DormRule(
      [
        'vacation',
        'pre-departure',
        'predeparture',
        'departure',
        'bakasyon',
        'uuwi',
        'leaving for'
      ],
      'Before leaving for vacation: deeply clean and organize your room for the mandatory management inspection. Pack your belongings securely inside boxes and place them on top of your bed. Anything left loose or unorganized will be thrown away by management.',
      'Bago umuwi para sa bakasyon: linisin nang mabuti at ayusin ang kwarto para sa mandatory inspection ng management. I-pack nang maayos ang mga gamit sa kahon at ilagay sa ibabaw ng kama. Anumang naiwang kalat o hindi organisado ay itatapon ng management.',
    ),

    // ----------------------------------------------------------- overview
    DormRule(
      [
        'rules',
        'regulation',
        'policy',
        'policies',
        'patakaran',
        'alituntunin',
        'bawal',
        'not allowed',
        'allowed ba'
      ],
      'Main dorm rules:\n'
          '- Gate locked 10:00 PM, opens 6:00 AM; keep quiet in between.\n'
          '- Only immediate family may visit, 6:00 AM to 6:00 PM, with ID and logbook.\n'
          '- Rent is due on the last day of the month; late payments add penalties.\n'
          '- Utilities are split equally per room and are due within 7 days.\n'
          '- No smoking or liquor. Unplug appliances when not in use.\n'
          '- Keep the kitchen, bathroom, laundry, and bedroom clean; no vandalism.\n'
          '- Report damage right away; weekly inspections apply.\n'
          'Ask me about any of these for the details (for example "late payment penalty" or "visitors").',
      'Mga pangunahing patakaran:\n'
          '- Sarado ang gate ng 10:00 PM, bukas ng 6:00 AM; tahimik sa pagitan.\n'
          '- Immediate family lang ang pwedeng bumisita, 6:00 AM hanggang 6:00 PM, may ID at logbook.\n'
          '- Due ang upa sa huling araw ng buwan; may penalty ang late.\n'
          '- Hahatiin nang pantay sa bawat kwarto ang utilities at due sa loob ng 7 araw.\n'
          '- Bawal manigarilyo at uminom ng alak. I-unplug ang appliances kapag hindi ginagamit.\n'
          '- Panatilihing malinis ang kusina, banyo, laundry, at bedroom; bawal ang vandalism.\n'
          '- I-report agad ang sira; may weekly inspection.\n'
          'Itanong mo sa akin ang alinman dito para sa detalye (halimbawa "penalty sa late" o "bisita").',
    ),
  ];

  /// Existing source text shown to prospective tenants. Keep the version label
  /// aligned with the server-side accepted-rules contract.
  static const applicationVersion = 'dormease_rules_current_v1';
  static const applicationRules = <DormRule>[damageCost, ..._rules];
}

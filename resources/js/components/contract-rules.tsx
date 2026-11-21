/**
 * The dormitory's printed Rules and Regulations + Boarding House Reminders.
 * One source of truth: shown to applicants on the online form and printed on the contract.
 */

export interface RuleItem {
    label?: string;
    text: string;
    sub?: RuleItem[];
}

export interface RuleBlock {
    title: string;
    items: RuleItem[];
}

export const BUILDING_NAME = 'NARCISO-DOMINGO COMMERCIAL BUILDING';
export const BUILDING_ADDRESS = 'Brgy. San Vicente, Urdaneta City, Pangasinan';

/** Page 1 of the contract */
export const RULES: RuleBlock[] = [
    {
        title: '1. SECURITY DEPOSIT POLICY',
        items: [
            {
                text: 'The entire security deposit amount shall be automatically forfeited if the tenant canceled before the scheduled move-in and also the security deposit shall be forfeited if you give a lease termination notice during a short-term stay of nine (9) months or less.',
            },
            {
                text: 'The security deposit is strictly reserved for your final move-out. You cannot use it to pay monthly rent or current damages.',
            },
            {
                text: 'One-half (1/2) of the deposit will be automatically deducted if you fail to give a formal one-month move-out notice.',
            },
            {
                text: 'If damages to the property exceed fifty percent (50%) up to the total value of the security deposit, an immediate Eviction Notice will be issued. You must fully settle all financial obligations within fourteen (14) calendar days, starting from the day the notice is received, inclusive of weekends and holidays. Failure to settle the balance within this timeframe will result in immediate eviction. Furthermore, the management reserves the right to strictly hold your personal property if the balance exceeds the total security deposit before pursuing legal action to recover any outstanding balances, especially if your guardians fail to cooperate with the final warning letter sent to settle the obligations.',
            },
        ],
    },
    {
        title: '2. MONTHLY RENT COLLECTION AND LATE PENALTIES POLICY',
        items: [
            {
                text: 'Monthly rent must be paid in full on or before your agreed due date. Even a one (1) day delay is strictly considered late and will automatically incur a ₱100.00 penalty.',
            },
            {
                label: 'Collection Schedule',
                text: 'Management collects payments based on your behavior:',
                sub: [
                    { label: 'On-Time Payers', text: 'Collected once a month (at the end of the month).' },
                    {
                        label: 'Late Payers',
                        text: 'If a balance remains after the due date, management will strictly collect payment every fifteen (15) days.',
                    },
                ],
            },
            {
                text: 'If you fail to settle your outstanding balance and penalties on the first (1st) consecutive fifteen (15) collection day, management will immediately issue a formal Eviction Warning Letter.',
            },
        ],
    },
    {
        title: 'MONTHLY RENT LATE PAYMENT RULES (Collection days are every 15 day & at the end of the month)',
        items: [
            { label: 'Due Date', text: 'The last day of every calendar month.' },
            { label: 'Base Rent', text: '₱1,500.00 per month.' },
            {
                label: 'Day 1 to 15 Overdue',
                text: 'A ₱100.00 penalty is added on the 15th of the next month. Total to pay is ₱1,600.00.',
            },
            {
                label: 'End of Next Month (Cutoff)',
                text: 'An additional ₱50.00 penalty is added to the overdue month (bringing the total penalty to ₱150.00). This results in a total of ₱1,650.00 for the overdue month. When combined with the current month’s rent of ₱1,500.00, the Grand Total Due is ₱3,150.00.',
            },
        ],
    },
    {
        title: '3. UTILITIES (ELECTRICITY & WATER BILL) POLICY',
        items: [
            {
                text: 'Each room has its own electric submeter to track exact monthly consumption. You may use any appliances, provided all roommates agree. The total submeter bill is split equally among all occupants of the room at the end of each month.',
            },
        ],
    },
    {
        title: 'UTILITIES BILL LATE PAYMENT RULES',
        items: [
            {
                label: 'Due Date',
                text: 'Bills are due within 7 days after the billing date (for example: a bill issued at the end of September is due by October 1 to 7).',
            },
            {
                label: 'First Penalty (October 15)',
                text: 'If you do not pay by October 15 (approx. 15 days into the month), a ₱50.00 penalty is added.',
            },
            {
                label: 'Cutoff Deadline (October 30)',
                text: 'If you still do not pay by the end of that month, an additional ₱50.00 penalty is added.',
            },
        ],
    },
];

/** Page 2 of the contract, above the Tenant Information Sheet */
export const REMINDERS: RuleItem[] = [
    {
        label: 'Gate Schedule & Quiet Hours',
        text: 'The gate is strictly locked at 10:00 PM and opens at 6:00 AM. Absolute silence must be observed between these hours.',
    },
    {
        label: 'Visiting Policy',
        text: 'Only immediate family members are permitted to visit. Family must present proof of relationship or a valid ID, and sign the logbook before entry. Visits are only allowed between 6:00 AM and 6:00 PM.',
    },
    {
        label: 'Damage Reports',
        text: 'You must report any room damage or maintenance problems to management immediately. If a property item is damaged by an occupant who refuses to admit fault, the total cost of the repair or replacement will be split equally among all roommates.',
    },
    {
        label: 'Weekly Inspections',
        text: 'Management reserves the right to conduct weekly room inspections to check the condition and cleanliness of the bedroom, kitchen, and bathroom.',
        sub: [
            { label: 'Kitchen', text: 'Throw all leftover food and scraps into the trash bin before washing dishes.' },
            {
                label: 'Bathroom (Comfort Room)',
                text: 'Do not flush sanitary pads, napkins, tissues, wipes, or trash down the toilet. Clean up and throw away plastic sachets and fallen hair from the floor and drain after bathing.',
            },
            {
                label: 'Bedroom',
                text: 'Vandalism is strictly prohibited. Do not poke holes, drive nails, or stick items onto the cabinets, walls, or ceilings. You are responsible for your cabinet & door keys.',
            },
            {
                label: 'Laundry Area',
                text: 'Clean the area after use by flushing away leftover soap from the floor. Throw your trash in the bin and return all metal rods and basins to their original places.',
            },
            {
                label: 'Trash Management',
                text: 'All trash bins must line with plastic bags. Discard your garbage daily, especially kitchen waste, to prevent bugs and insects.',
            },
        ],
    },
    {
        label: 'Door and Key Policy',
        text: 'Return the room key to management immediately after opening your door. Close your door to prevent it from slamming, and to protect your privacy and things.',
    },
    { label: 'Security Policy', text: 'The property is under 24/7 CCTV surveillance for your safety and security.' },
    { label: 'Strict Ban', text: 'Smoking and drinking liquor are strictly prohibited inside the premises.' },
    {
        label: 'Safety',
        text: 'Unplug all appliances, chargers, and cords when not in use or when leaving the room. The last person leaving for the weekend must turn off the main circuit breaker.',
    },
    { text: 'Clip fans are allowed but must be used safely.' },
    {
        label: 'Pre-Departure Inspection',
        text: 'Before leaving for vacation, your room must be deeply cleaned and organized for a mandatory management inspection. Pack all personal belongings securely inside boxes and place them on top of your bed. Any items left unorganized or loose will be automatically thrown away by management.',
    },
    {
        label: 'Rent Adjustments',
        text: 'Management reserves the right to adjust the monthly rental rate depending on economic situations, inflation, or rising operating costs. If the monthly rent increases, you must pay an additional amount to top up their security deposit so that it matches the new monthly rental rate. Any changes to the rental price will be communicated to the tenants at least 30 days before taking effect.',
    },
];

function Item({ item, size }: { item: RuleItem; size: string }) {
    return (
        <li className="leading-snug">
            {item.label && <strong>{item.label}: </strong>}
            {item.text}
            {item.sub && (
                <ul className="mt-1 ml-4 list-[square] space-y-1">
                    {item.sub.map((s, i) => (
                        <Item key={i} item={s} size={size} />
                    ))}
                </ul>
            )}
        </li>
    );
}

export function RuleList({ items, size = 'text-[13px]' }: { items: RuleItem[]; size?: string }) {
    return (
        <ul className={`ml-5 list-[disc] space-y-1.5 ${size}`}>
            {items.map((item, i) => (
                <Item key={i} item={item} size={size} />
            ))}
        </ul>
    );
}

export function RuleBlocks({ size = 'text-[13px]' }: { size?: string }) {
    return (
        <div className="space-y-4">
            {RULES.map((block) => (
                <section key={block.title}>
                    <h3 className={`font-bold mb-1.5 ${size}`}>{block.title}</h3>
                    <RuleList items={block.items} size={size} />
                </section>
            ))}
        </div>
    );
}

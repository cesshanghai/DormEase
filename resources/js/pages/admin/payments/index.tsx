import AdminLayout from '@/layouts/admin-layout';
import { Head, router, useForm } from '@inertiajs/react';
import {
    AlertTriangle,
    Banknote,
    Calendar,
    CalendarPlus,
    Check,
    CheckCircle2,
    Droplets,
    FileText,
    Pencil,
    Plus,
    Printer,
    Receipt,
    Search,
    Send,
    ShieldAlert,
    Smartphone,
    Trash2,
    Upload,
    X,
    XCircle,
    Zap,
} from 'lucide-react';
import { FormEventHandler, ReactNode, useEffect, useState } from 'react';

type PayType = 'rent' | 'electricity' | 'water';

interface UtilityBill {
    payment_id: number;
    tenant_id: number;
    type: PayType;
    description: string | null;
    amount: string;
    due_date: string;
}

interface UtilityRoom {
    room_id: number;
    room_number: string;
    residents: number;
}

interface TenantOption {
    tenant_id: number;
    name: string;
    room: string;
    address?: string | null;
}

interface Payment {
    payment_id: number;
    tenant_id: number;
    type?: PayType;
    description?: string | null;
    amount: string;
    late_fee?: string | null;
    /** Late fee that applies today to an unpaid bill (worked out by the server, not saved). */
    late_fee_due?: number;
    due_date: string;
    payment_date: string | null;
    payment_method: string | null;
    status: 'pending' | 'paid' | 'overdue' | 'rejected';
    proof_image_url: string | null;
    rejection_reason: string | null;
    notes: string | null;
    tenant_signature?: string | null;
    tenant: {
        room: { room_number: string } | null;
        user: { full_name: string; contact_number: string | null; username: string };
        address?: string | null;
    };
}

interface UnpaidTenant {
    tenant_id: number;
    name: string;
    contact_number: string | null;
    room: string | null;
    amount: string;
    due_date: string;
    late_fee_due?: number;
    payment_id: number | null; // null = no bill created yet
    has_proof: boolean;
}

interface Props {
    payments: { data: Payment[]; total: number; links: { url: string | null; label: string; active: boolean }[] };
    tenants: TenantOption[];
    unpaid?: UnpaidTenant[] | Record<string, UnpaidTenant>;
    utilityBills?: UtilityBill[];
    utilityRooms?: UtilityRoom[];
    activeResidents?: number;
    filters: { search?: string; status?: string; month?: string };
    currentMonth: string;
    summary: {
        total_collected: number;
        monthly_target: number;
        target_pct: number;
        pending_verification: number;
        pending_count: number;
        overdue_amount: number;
        overdue_fees?: number;
        overdue_count: number;
        paid_late_count?: number;
        paid_late_amount?: number;
    };
    authorizedSignature?: string | null;
    status?: string | null;
}

const statusStyle: Record<string, string> = {
    paid: 'bg-emerald-50 text-emerald-600',
    pending: 'bg-amber-50 text-amber-600',
    overdue: 'bg-rose-50 text-rose-600',
    rejected: 'bg-neutral-100 text-neutral-500',
};

/**
 * Status pill: the dot and the label always stay on one line, even in a narrow column.
 * The dot takes the text color (bg-current), so it matches Paid / Overdue / Pending automatically.
 */
function StatusBadge({ cls, children }: { cls: string; children: ReactNode }) {
    return (
        <span className={`inline-flex items-center gap-1.5 whitespace-nowrap rounded-full px-2.5 py-1 text-xs capitalize ${cls}`}>
            <span className="h-1.5 w-1.5 shrink-0 rounded-full bg-current" />
            {children}
        </span>
    );
}

/** Same rule as App\Support\Billing::lateFee(): grace until the 5th, then 100 (up to 15 days), then 150. */
const GRACE_DAYS = 4; // through the 5th for a bill due on the 1st
const lateFeeFor = (daysLate: number) => (daysLate <= GRACE_DAYS ? 0 : daysLate <= 15 ? 100 : 150);
const graceEndLabel = (due: string) => {
    const d = new Date(due);
    d.setUTCDate(d.getUTCDate() + GRACE_DAYS);
    return d.toLocaleDateString('en-US', { month: 'short', day: 'numeric', timeZone: 'UTC' });
};

const TYPE_LABEL: Record<PayType, string> = { rent: 'Rent', electricity: 'Electricity', water: 'Water' };
const TYPE_STYLE: Record<PayType, string> = {
    rent: 'bg-neutral-100 text-neutral-500',
    electricity: 'bg-amber-50 text-amber-600',
    water: 'bg-sky-50 text-sky-600',
};

/** Same rule as App\Support\Billing::utilityLateFee(): +50 after the 15th, +50 more after the 30th. */
const utcDay = (d: string) => {
    const [y, m, day] = d.slice(0, 10).split('-').map(Number);
    return Date.UTC(y, m - 1, day);
};
const utilityLateFee = (due: string, paid: string) => {
    const [y, m] = due.slice(0, 10).split('-').map(Number);
    const dim = new Date(Date.UTC(y, m, 0)).getUTCDate();
    const first = Math.max(utcDay(due), Date.UTC(y, m - 1, 15));
    const second = Math.max(utcDay(due), Date.UTC(y, m - 1, Math.min(30, dim)));
    const p = utcDay(paid);
    return (p > first ? 50 : 0) + (p > second ? 50 : 0);
};

const money = (n: number) => `₱${n.toLocaleString('en-PH', { minimumFractionDigits: 2 })}`;
const initials = (name: string) => name.split(' ').filter(Boolean).slice(0, 2).map((p) => p[0]).join('').toUpperCase();
const fmtDate = (d: string) => new Date(d).toLocaleDateString('en-US', { month: 'short', day: '2-digit', year: 'numeric' });

// Only two statuses: Paid and Pending (anything not paid).
// "Late" is not a status. It is just an unpaid bill whose due date has passed.
const DAY = 86400000;
const toDay = (d: string) => new Date(d.slice(0, 10)).getTime();
const todayMs = () => toDay(new Date().toLocaleDateString('en-CA')); // local date, YYYY-MM-DD
const daysLateUnpaid = (due: string) => Math.max(0, Math.round((todayMs() - toDay(due)) / DAY));
const daysUntilDue = (due: string) => Math.round((toDay(due) - todayMs()) / DAY);

// How many days after the due date the payment was actually made (0 = on time).
const daysPaidLate = (paymentDate: string | null, dueDate: string): number => {
    if (!paymentDate) return 0;
    const ms = new Date(paymentDate.slice(0, 10)).getTime() - new Date(dueDate.slice(0, 10)).getTime();
    return Math.max(0, Math.round(ms / 86400000));
};

type ModalState =
    | { type: 'record'; tenantId?: string; dueDate?: string }
    | { type: 'remind'; payment: Payment }
    | { type: 'reject'; payment: Payment }
    | { type: 'verify'; payment: Payment }
    | { type: 'generate' }
    | { type: 'utility' }
    | { type: 'proof'; payment: Payment }
    | { type: 'edit'; payment: Payment }
    | { type: 'delete'; payment: Payment }
    | { type: 'receipt'; payment: Payment }
    | null;

export default function PaymentsIndex({ payments, tenants, unpaid, utilityBills = [], utilityRooms = [], activeResidents = 0, filters, currentMonth, summary, authorizedSignature, status }: Props) {
    const [search, setSearch] = useState(filters.search ?? '');
    const [statusFilter, setStatusFilter] = useState(filters.status ?? 'all');
    const [month, setMonth] = useState(currentMonth);
    const [modal, setModal] = useState<ModalState>(null);
    const [billMonth, setBillMonth] = useState(currentMonth);
    const [billDue, setBillDue] = useState(`${currentMonth}-01`);

    const applyFilters = (s: string, st: string, m: string) => {
        router.get('/admin/payments', { search: s || undefined, status: st !== 'all' ? st : undefined, month: m }, {
            preserveState: true,
            replace: true,
        });
    };

    const monthLabel = new Date(`${month}-01`).toLocaleDateString('en-US', { month: 'long', year: 'numeric' });

    // Unpaid tenants with no bill yet: shown as "pending" rows in the table.
    // Laravel sends an object (not an array) when a collection keeps its keys after filter(); handle both.
    const unpaidList: UnpaidTenant[] = Array.isArray(unpaid) ? unpaid : Object.values(unpaid ?? {});
    const q = search.trim().toLowerCase();
    const noBillRows = unpaidList
        .filter((u) => u.payment_id === null)
        .filter(
            (u) =>
                statusFilter === 'all' ||
                (statusFilter === 'due' && daysLateUnpaid(u.due_date) <= 0) ||
                (statusFilter === 'overdue' && daysLateUnpaid(u.due_date) > 0),
        )
        .filter((u) => !q || u.name.toLowerCase().includes(q) || (u.room ?? '').toLowerCase().includes(q))
        .sort((a, b) => toDay(a.due_date) - toDay(b.due_date));

    const visiblePayments = payments.data;
    const shownCount = visiblePayments.length + noBillRows.length;

    // Pick up tenant signatures / proofs automatically (every 10s while the tab is visible).
    useEffect(() => {
        const id = setInterval(() => {
            if (document.visibilityState === 'visible') {
                router.reload({ only: ['payments', 'summary', 'authorizedSignature', 'unpaid'] });
            }
        }, 10000);
        return () => clearInterval(id);
    }, []);

    return (
        <AdminLayout breadcrumb="Payments">
            <Head title="Payments Management" />

            <div
                className="rounded-2xl p-8 text-white mb-6 flex items-center justify-between"
                style={{ background: 'linear-gradient(120deg, #4a1226 0%, #862846 100%)' }}
            >
                <div>
                    <p className="text-xs text-white/60 uppercase tracking-wide mb-2">Tenant Inventory</p>
                    <h1 className="text-2xl font-semibold mb-1">Payments Management</h1>
                    <p className="text-white/70 text-sm max-w-sm">
                        Track tenant rental collections, verify payment receipts, and reconcile accounts.
                    </p>
                </div>
                <button
                    onClick={() => setModal({ type: 'record' })}
                    className="flex items-center gap-1.5 px-4 py-2.5 rounded-lg bg-white text-[#7a2440] text-sm font-medium shrink-0"
                >
                    <Plus className="w-4 h-4" /> Record Manual Payment
                </button>
            </div>

            {/* Monthly billing: creates one bill per Active resident */}
            <div className="mb-6 flex flex-wrap items-center justify-between gap-4 rounded-xl border border-neutral-200 bg-white p-5">
                <div className="flex items-center gap-3">
                    <div className="flex h-10 w-10 items-center justify-center rounded-full bg-rose-50 text-[#862846]">
                        <CalendarPlus className="h-5 w-5" />
                    </div>
                    <div>
                        <p className="text-sm font-semibold text-neutral-900">Monthly Billing</p>
                        <p className="text-xs text-neutral-500">Creates one bill for every Active resident. Residents who already have a bill that month are skipped.</p>
                    </div>
                </div>
                <div className="grid grid-cols-1 items-end gap-3 sm:flex sm:flex-wrap">
                    <label className="min-w-0 text-xs font-medium text-neutral-600">
                        Billing month
                        <input
                            type="month"
                            value={billMonth}
                            onChange={(e) => {
                                setBillMonth(e.target.value);
                                if (e.target.value) setBillDue(`${e.target.value}-01`);
                            }}
                            className="mt-1 block w-full min-w-0 sm:w-auto rounded-lg border border-neutral-300 px-3 py-2 text-sm text-neutral-900 focus:outline-none focus:ring-2 focus:ring-[#862846]"
                        />
                    </label>
                    <label className="min-w-0 text-xs font-medium text-neutral-600">
                        Due date
                        <input
                            type="date"
                            value={billDue}
                            onChange={(e) => setBillDue(e.target.value)}
                            className="mt-1 block w-full min-w-0 sm:w-auto rounded-lg border border-neutral-300 px-3 py-2 text-sm text-neutral-900 focus:outline-none focus:ring-2 focus:ring-[#862846]"
                        />
                    </label>
                    <button
                        onClick={() => setModal({ type: 'generate' })}
                        disabled={!billMonth || !billDue}
                        className="flex items-center justify-center gap-1.5 rounded-lg bg-[#862846] px-4 py-2.5 text-sm font-medium text-white hover:bg-[#6f1f3a] disabled:opacity-50"
                    >
                        <CalendarPlus className="h-4 w-4" /> Generate Billing
                    </button>
                    <button
                        onClick={() => setModal({ type: 'utility' })}
                        className="flex items-center justify-center gap-1.5 rounded-lg border border-[#862846] bg-white px-4 py-2.5 text-sm font-medium text-[#862846] hover:bg-rose-50"
                    >
                        <Zap className="h-4 w-4" /> Utility Bill
                    </button>
                </div>
            </div>

            {status && <div className="mb-4 rounded-lg bg-emerald-50 text-emerald-700 text-sm px-4 py-2.5">{status}</div>}

            <div className="grid grid-cols-1 md:grid-cols-4 gap-4 mb-6">
                <div className="bg-white rounded-xl border border-neutral-200 p-5">
                    <p className="text-xs text-neutral-400 uppercase tracking-wide mb-1">Total Collected</p>
                    <p className="text-2xl font-semibold text-neutral-900">{money(summary.total_collected)}</p>
                    <div className="mt-2">
                        <div className="h-1.5 rounded-full bg-neutral-100 overflow-hidden">
                            <div className="h-full bg-[#862846]" style={{ width: `${summary.target_pct}%` }} />
                        </div>
                        <p className="text-xs text-neutral-400 mt-1">Monthly Target {summary.target_pct}%</p>
                    </div>
                </div>
                <div className="bg-white rounded-xl border border-neutral-200 p-5">
                    <p className="text-xs text-neutral-400 uppercase tracking-wide mb-1">Awaiting Verification</p>
                    <p className="text-2xl font-semibold text-neutral-900">{money(summary.pending_verification)}</p>
                    <span className="inline-block mt-2 text-xs px-2 py-1 rounded-full bg-amber-50 text-amber-600">
                        ● {summary.pending_count} awaiting verification
                    </span>
                </div>
                <div className="bg-white rounded-xl border border-neutral-200 p-5">
                    <p className="text-xs text-neutral-400 uppercase tracking-wide mb-1">Late Payments</p>
                    <p className="text-2xl font-semibold text-neutral-900">
                        {money(summary.overdue_amount + (summary.paid_late_amount ?? 0))}
                    </p>
                    <div className="mt-2 flex flex-wrap gap-1.5">
                        <span className="inline-block text-xs px-2 py-1 rounded-full bg-rose-50 text-rose-600">
                            ● {summary.overdue_count} unpaid past due{summary.overdue_amount > 0 ? ` · ${money(summary.overdue_amount)}` : ''}
                        </span>
                        <span className="inline-block text-xs px-2 py-1 rounded-full bg-amber-50 text-amber-600">
                            ● {summary.paid_late_count ?? 0} paid late{(summary.paid_late_amount ?? 0) > 0 ? ` · ${money(summary.paid_late_amount ?? 0)}` : ''}
                        </span>
                    </div>
                    {(summary.overdue_fees ?? 0) > 0 && (
                        <p className="mt-1.5 text-[10px] text-rose-600">Includes {money(summary.overdue_fees ?? 0)} in late fees so far</p>
                    )}
                </div>
                <div className="bg-white rounded-xl border border-neutral-200 p-5">
                    <p className="text-xs text-neutral-400 uppercase tracking-wide mb-1">Billing Period</p>
                    <p className="text-2xl font-semibold text-neutral-900">{monthLabel}</p>
                    <p className="text-xs text-neutral-400 mt-2">Showing records due this month</p>
                </div>
            </div>

            <div className="flex flex-wrap items-center gap-3 mb-4">
                <div className="relative flex-1 min-w-[220px] max-w-md">
                    <Search className="absolute left-3 top-1/2 -translate-y-1/2 w-4 h-4 text-neutral-400" />
                    <input
                        value={search}
                        onChange={(e) => setSearch(e.target.value)}
                        onKeyDown={(e) => e.key === 'Enter' && applyFilters(search, statusFilter, month)}
                        placeholder="Search by tenant or room..."
                        className="w-full pl-9 pr-3 py-2 rounded-lg border border-neutral-300 bg-white text-sm focus:outline-none focus:ring-2 focus:ring-[#862846]"
                    />
                </div>
                <select
                    value={statusFilter}
                    onChange={(e) => {
                        setStatusFilter(e.target.value);
                        applyFilters(search, e.target.value, month);
                    }}
                    className="px-3 py-2 rounded-lg border border-neutral-300 bg-white text-sm"
                >
                    <option value="all">All Statuses</option>
                    <option value="due">Due</option>
                    <option value="overdue">Overdue</option>
                    <option value="awaiting">Awaiting verification</option>
                    <option value="paid">Paid</option>
                    <option value="paid_late">Paid late</option>
                </select>
                <div className="relative">
                    <Calendar className="absolute left-3 top-1/2 -translate-y-1/2 w-4 h-4 text-neutral-400 pointer-events-none" />
                    <input
                        type="month"
                        value={month}
                        onChange={(e) => {
                            setMonth(e.target.value);
                            applyFilters(search, statusFilter, e.target.value);
                        }}
                        className="pl-9 pr-3 py-2 rounded-lg border border-neutral-300 bg-white text-sm"
                    />
                </div>
            </div>

            <div className="bg-white rounded-2xl border border-neutral-200 overflow-hidden">
                <div className="overflow-x-auto">
                    <table className="w-full text-sm">
                        <thead>
                            <tr className="text-left text-xs text-neutral-400 uppercase tracking-wide bg-neutral-50">
                                <th className="px-5 py-3 font-medium">Tenants</th>
                                <th className="px-5 py-3 font-medium">Room</th>
                                <th className="px-5 py-3 font-medium">Amount</th>
                                <th className="px-5 py-3 font-medium">Method</th>
                                <th className="px-5 py-3 font-medium">Due Date</th>
                                <th className="px-5 py-3 font-medium">Status</th>
                                <th className="px-5 py-3 font-medium">Proof</th>
                                <th className="px-5 py-3 font-medium text-right">Actions</th>
                            </tr>
                        </thead>
                        <tbody className="divide-y divide-neutral-100">
                            {/* Unpaid tenants with no bill yet */}
                            {noBillRows.map((u) => {
                                const late = daysLateUnpaid(u.due_date);
                                const until = daysUntilDue(u.due_date);
                                const fee = Number(u.late_fee_due ?? 0);
                                return (
                                    <tr key={`nobill-${u.tenant_id}`} className="bg-rose-50/30">
                                        <td className="px-5 py-4">
                                            <div className="flex items-center gap-3">
                                                <div className="w-9 h-9 rounded-full bg-rose-100 text-[#862846] flex items-center justify-center text-xs font-semibold">
                                                    {initials(u.name)}
                                                </div>
                                                <div>
                                                    <p className="font-medium text-neutral-900">{u.name}</p>
                                                    <p className="text-xs text-neutral-400">{u.contact_number ?? '—'}</p>
                                                </div>
                                            </div>
                                        </td>
                                        <td className="px-5 py-4 text-neutral-600">{u.room ?? '—'}</td>
                                        <td className="px-5 py-4 text-neutral-900 font-medium">
                                            {money(Number(u.amount) + fee)}
                                            {fee > 0 && (
                                                <p className="text-[10px] font-normal text-rose-600">
                                                    {money(Number(u.amount))} + {money(fee)} late fee
                                                </p>
                                            )}
                                        </td>
                                        <td className="px-5 py-4 text-neutral-400">—</td>
                                        <td className="px-5 py-4 text-neutral-600">{fmtDate(u.due_date)}</td>
                                        <td className="px-5 py-4">
                                            <StatusBadge cls={statusStyle.pending}>pending</StatusBadge>
                                            {late > 0 ? (
                                                <p className="mt-1 text-[10px] font-medium text-rose-600">
                                                    {late} day{late > 1 ? 's' : ''} late
                                                </p>
                                            ) : (
                                                <p className="mt-1 text-[10px] text-neutral-400">
                                                    {until === 0 ? 'Due today' : `Due in ${until} day${until > 1 ? 's' : ''}`}
                                                </p>
                                            )}
                                        </td>
                                        <td className="px-5 py-4">
                                            <span className="text-xs text-neutral-400">No bill yet</span>
                                        </td>
                                        <td className="px-5 py-4">
                                            <div className="flex items-center justify-end gap-1.5">
                                                <span className="text-xs text-neutral-400">Generate billing first</span>
                                            </div>
                                        </td>
                                    </tr>
                                );
                            })}

                            {visiblePayments.map((p) => {
                                const lateFee = Number(p.late_fee ?? 0);
                                const paid = p.status === 'paid';
                                // Late fee that has built up on an unpaid bill so far (0 once paid).
                                const accrued = paid ? 0 : Number(p.late_fee_due ?? 0);
                                const lateDays = paid ? 0 : daysLateUnpaid(p.due_date);
                                const untilDue = daysUntilDue(p.due_date);
                                // Bill label: Due / Awaiting verification / Overdue / Paid
                                const label = paid ? 'paid' : p.proof_image_url ? 'awaiting verification' : lateDays > 0 ? 'overdue' : 'due';
                                const labelCls = paid
                                    ? statusStyle.paid
                                    : p.proof_image_url
                                      ? 'bg-sky-50 text-sky-600'
                                      : lateDays > 0
                                        ? statusStyle.overdue
                                        : statusStyle.pending;
                                return (
                                    <tr key={p.payment_id}>
                                        <td className="px-5 py-4">
                                            <div className="flex items-center gap-3">
                                                <div className="w-9 h-9 rounded-full bg-rose-100 text-[#862846] flex items-center justify-center text-xs font-semibold">
                                                    {initials(p.tenant.user.full_name)}
                                                </div>
                                                <div>
                                                    <p className="font-medium text-neutral-900">{p.tenant.user.full_name}</p>
                                                    <p className="text-xs text-neutral-400">{p.tenant.user.contact_number ?? '—'}</p>
                                                    {p.type && p.type !== 'rent' && (
                                                        <span className={`mt-0.5 inline-block rounded-full px-2 py-0.5 text-[10px] ${TYPE_STYLE[p.type]}`}>
                                                            {p.description ?? TYPE_LABEL[p.type]}
                                                        </span>
                                                    )}
                                                </div>
                                            </div>
                                        </td>
                                        <td className="px-5 py-4 text-neutral-600">{p.tenant.room?.room_number ?? '—'}</td>
                                        <td className="px-5 py-4 text-neutral-900 font-medium">
                                            {money(Number(p.amount) + accrued)}
                                            {accrued > 0 && (
                                                <p className="text-[10px] font-normal text-rose-600">
                                                    {money(Number(p.amount))} + {money(accrued)} late fee
                                                </p>
                                            )}
                                            {lateFee > 0 && (
                                                <p className="text-[10px] font-normal text-amber-600">incl. {money(lateFee)} late fee</p>
                                            )}
                                        </td>
                                        <td className="px-5 py-4">
                                            {p.payment_method ? (
                                                <span className="text-xs px-2.5 py-1 rounded-md bg-neutral-100 text-neutral-700">
                                                    {p.payment_method}
                                                </span>
                                            ) : (
                                                <span className="text-xs text-neutral-400">—</span>
                                            )}
                                        </td>
                                        <td className="px-5 py-4 text-neutral-600">{fmtDate(p.due_date)}</td>
                                        <td className="px-5 py-4">
                                            <StatusBadge cls={labelCls}>{label}</StatusBadge>
                                            {paid ? (
                                                (() => {
                                                    const late = daysPaidLate(p.payment_date, p.due_date);
                                                    return late > 0 ? (
                                                        <p className="mt-1 text-[10px] font-medium text-amber-600">
                                                            Paid late · {late} day{late > 1 ? 's' : ''}
                                                        </p>
                                                    ) : (
                                                        <p className="mt-1 text-[10px] text-emerald-600">Paid on time</p>
                                                    );
                                                })()
                                            ) : lateDays > 0 ? (
                                                <p className="mt-1 text-[10px] font-medium text-rose-600">
                                                    {lateDays} day{lateDays > 1 ? 's' : ''} late
                                                </p>
                                            ) : (
                                                <p className="mt-1 text-[10px] text-neutral-400">
                                                    {untilDue === 0 ? 'Due today' : `Due in ${untilDue} day${untilDue > 1 ? 's' : ''}`}
                                                </p>
                                            )}
                                        </td>
                                        <td className="px-5 py-4">
                                            {p.status === 'paid' ? (
                                                <button
                                                    onClick={() => setModal({ type: 'receipt', payment: p })}
                                                    className="flex items-center gap-1.5 text-xs font-medium text-[#862846] hover:underline"
                                                >
                                                    <Receipt className="w-3.5 h-3.5" /> View Receipt
                                                </button>
                                            ) : p.proof_image_url ? (
                                                <button
                                                    onClick={() => setModal({ type: 'proof', payment: p })}
                                                    className="flex items-center gap-1.5 text-xs text-neutral-600 hover:text-[#862846]"
                                                >
                                                    <FileText className="w-3.5 h-3.5" /> Review Proof
                                                </button>
                                            ) : (
                                                <span className="text-xs text-neutral-400">No receipt submitted</span>
                                            )}
                                        </td>
                                        <td className="px-5 py-4">
                                            <div className="flex items-center justify-end gap-1.5">
                                                {!paid && p.status === 'pending' && p.proof_image_url && (
                                                    <>
                                                        <button
                                                            title="Verify payment"
                                                            onClick={() => setModal({ type: 'verify', payment: p })}
                                                            className="p-1.5 rounded-md hover:bg-emerald-50 text-emerald-600"
                                                        >
                                                            <Check className="w-4 h-4" />
                                                        </button>
                                                        <button
                                                            title="Reject payment"
                                                            onClick={() => setModal({ type: 'reject', payment: p })}
                                                            className="p-1.5 rounded-md hover:bg-rose-50 text-rose-500"
                                                        >
                                                            <XCircle className="w-4 h-4" />
                                                        </button>
                                                    </>
                                                )}
                                                {!paid && lateDays > 0 && (
                                                    <button
                                                        title="Send reminder"
                                                        onClick={() => setModal({ type: 'remind', payment: p })}
                                                        className="p-1.5 rounded-md hover:bg-amber-50 text-amber-600"
                                                    >
                                                        <Send className="w-4 h-4" />
                                                    </button>
                                                )}
                                                <button
                                                    title="Edit"
                                                    onClick={() => setModal({ type: 'edit', payment: p })}
                                                    className="p-1.5 rounded-md hover:bg-neutral-100 text-neutral-500"
                                                >
                                                    <Pencil className="w-4 h-4" />
                                                </button>
                                                <button
                                                    title="Delete"
                                                    onClick={() => setModal({ type: 'delete', payment: p })}
                                                    className="p-1.5 rounded-md hover:bg-rose-50 text-rose-500"
                                                >
                                                    <Trash2 className="w-4 h-4" />
                                                </button>
                                            </div>
                                        </td>
                                    </tr>
                                );
                            })}
                            {shownCount === 0 && (
                                <tr>
                                    <td colSpan={8} className="px-5 py-10 text-center text-neutral-400">
                                        No payment records for this period.
                                    </td>
                                </tr>
                            )}
                        </tbody>
                    </table>
                </div>

                <div className="p-4 flex items-center justify-between border-t border-neutral-100">
                    <p className="text-xs text-neutral-400">
                        Showing {shownCount} of {payments.total + noBillRows.length} records
                    </p>
                    <div className="flex gap-1">
                        {payments.links.map((link, i) => (
                            <button
                                key={i}
                                disabled={!link.url}
                                onClick={() => link.url && router.visit(link.url, { preserveState: true })}
                                className={`min-w-8 h-8 px-2 rounded-md text-xs flex items-center justify-center ${
                                    link.active ? 'bg-[#862846] text-white' : 'text-neutral-500 hover:bg-neutral-100'
                                } disabled:opacity-30`}
                                dangerouslySetInnerHTML={{ __html: link.label }}
                            />
                        ))}
                    </div>
                </div>
            </div>

            {modal?.type === 'record' && (
                <PaymentFormModal
                    mode="record"
                    tenants={tenants}
                    utilityBills={utilityBills}
                    presetTenantId={modal.tenantId}
                    presetDueDate={modal.dueDate}
                    onClose={() => setModal(null)}
                />
            )}
            {modal?.type === 'edit' && <PaymentFormModal mode="edit" payment={modal.payment} onClose={() => setModal(null)} />}
            {modal?.type === 'remind' && <ReminderModal payment={modal.payment} onClose={() => setModal(null)} />}
            {modal?.type === 'reject' && <RejectModal payment={modal.payment} onClose={() => setModal(null)} />}
            {modal?.type === 'verify' && <VerifyModal payment={modal.payment} onClose={() => setModal(null)} />}
            {modal?.type === 'utility' && (
                <UtilityBillModal rooms={utilityRooms} activeResidents={activeResidents} result={status ?? null} onClose={() => setModal(null)} />
            )}
            {modal?.type === 'generate' && (
                <GenerateBillingModal month={billMonth} dueDate={billDue} result={status ?? null} onClose={() => setModal(null)} />
            )}
            {modal?.type === 'proof' && (
                <ProofModal
                    payment={modal.payment}
                    onClose={() => setModal(null)}
                    onReject={() => setModal({ type: 'reject', payment: modal.payment })}
                />
            )}
            {modal?.type === 'delete' && <DeleteModal payment={modal.payment} onClose={() => setModal(null)} />}
            {modal?.type === 'receipt' && (
                <ReceiptModal
                    payment={payments.data.find((x) => x.payment_id === modal.payment.payment_id) ?? modal.payment}
                    signature={authorizedSignature ?? null}
                    onClose={() => setModal(null)}
                />
            )}
        </AdminLayout>
    );
}

/* =====================================================================
   Shared form pieces — used by BOTH "Record Manual Payment" and
   "Edit Payment Record" so the two always look and behave the same.
   ===================================================================== */

const inputCls =
    'w-full rounded-lg border border-neutral-300 bg-white px-3 py-2 text-sm text-neutral-900 placeholder:text-neutral-400 focus:outline-none focus:ring-2 focus:ring-[#862846] disabled:bg-neutral-50 disabled:text-neutral-500';

function Field({ label, error, hint, children }: { label: string; error?: string; hint?: string; children: ReactNode }) {
    return (
        <div>
            <label className="mb-1 block text-xs font-medium text-neutral-600">{label}</label>
            {children}
            {hint && !error && <p className="mt-1 text-[11px] text-neutral-400">{hint}</p>}
            {error && <p className="mt-1 text-xs text-rose-500">{error}</p>}
        </div>
    );
}

function SectionTitle({ children }: { children: ReactNode }) {
    return <p className="mb-2 text-[11px] font-semibold uppercase tracking-wider text-neutral-400">{children}</p>;
}

function MethodPicker({ value, onChange }: { value: string; onChange: (v: string) => void }) {
    const options = [
        { key: 'Cash', icon: Banknote },
        { key: 'GCash', icon: Smartphone },
    ];
    return (
        <div className="grid grid-cols-2 gap-1 rounded-lg bg-neutral-100 p-1">
            {options.map(({ key, icon: Icon }) => (
                <button
                    key={key}
                    type="button"
                    onClick={() => onChange(key)}
                    className={`flex items-center justify-center gap-1.5 rounded-md py-1.5 text-sm transition ${
                        value === key ? 'bg-white font-medium text-[#862846] shadow-sm' : 'text-neutral-500 hover:text-neutral-700'
                    }`}
                >
                    <Icon className="h-4 w-4" /> {key}
                </button>
            ))}
        </div>
    );
}

function ModalShell({
    eyebrow,
    title,
    subtitle,
    onClose,
    footer,
    children,
}: {
    eyebrow: string;
    title: string;
    subtitle: string;
    onClose: () => void;
    footer: ReactNode;
    children: ReactNode;
}) {
    return (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/40 p-4">
            <div className="flex max-h-[92vh] w-full max-w-lg flex-col overflow-hidden rounded-2xl bg-white shadow-xl">
                {/* Header (fixed) */}
                <div className="flex items-start justify-between border-b border-neutral-100 px-6 pb-4 pt-5">
                    <div>
                        <p className="mb-1 flex items-center gap-1.5 text-[11px] font-semibold uppercase tracking-wider text-rose-500">
                            <span className="h-1.5 w-1.5 rounded-full bg-rose-500" /> {eyebrow}
                        </p>
                        <h2 className="text-lg font-semibold text-neutral-900">{title}</h2>
                        <p className="text-sm text-neutral-500">{subtitle}</p>
                    </div>
                    <button onClick={onClose} aria-label="Close" className="rounded-md p-1 text-neutral-400 hover:bg-neutral-100 hover:text-neutral-600">
                        <X className="h-4 w-4" />
                    </button>
                </div>

                {/* Body (scrolls) */}
                <div className="flex-1 overflow-y-auto px-6 py-5">{children}</div>

                {/* Footer (always visible) */}
                <div className="border-t border-neutral-100 bg-neutral-50/70 px-6 py-4">{footer}</div>
            </div>
        </div>
    );
}

const FORM_ID = 'payment-form';

function PaymentFormModal({
    mode,
    tenants = [],
    payment,
    utilityBills = [],
    presetTenantId,
    presetDueDate,
    onClose,
}: {
    mode: 'record' | 'edit';
    tenants?: TenantOption[];
    utilityBills?: UtilityBill[];
    payment?: Payment;
    presetTenantId?: string;
    presetDueDate?: string;
    onClose: () => void;
}) {
    const isEdit = mode === 'edit' && !!payment;
    const today = new Date().toISOString().slice(0, 10);
    const firstOfMonth = today.slice(0, 8) + '01';

    const form = useForm({
        type: 'rent' as PayType,
        tenant_id: presetTenantId ?? '',
        address: tenants.find((t) => String(t.tenant_id) === presetTenantId)?.address ?? '',
        amount: payment?.amount ?? '',
        payment_date: payment?.payment_date?.slice(0, 10) ?? today,
        due_date: payment?.due_date?.slice(0, 10) ?? presetDueDate ?? firstOfMonth,
        payment_method: payment?.payment_method ?? 'Cash',
        receipt: null as File | null,
        status: (payment ? (payment.status === 'overdue' || payment.status === 'rejected' ? 'pending' : payment.status) : 'paid') as Payment['status'],
        notes: payment?.notes ?? '',
    });
    const { data, setData, errors, processing } = form;

    const selected = tenants.find((t) => String(t.tenant_id) === data.tenant_id);

    const daysLate =
        !isEdit && data.due_date && data.payment_date
            ? Math.max(0, Math.floor((new Date(data.payment_date).getTime() - new Date(data.due_date).getTime()) / 86400000))
            : 0;
    const isLate = daysLate > 0;
    const afterStatus: 'paid' | 'pending' = data.status === 'paid' ? 'paid' : 'pending';
    const editLate = isEdit && payment ? daysPaidLate(data.payment_date, payment.due_date) : 0;
    const autoLateFee = data.type === 'rent' ? lateFeeFor(daysLate) : utilityLateFee(data.due_date, data.payment_date);
    const utilityBill = data.type === 'rent' ? undefined : utilityBills.find((b) => String(b.tenant_id) === data.tenant_id && b.type === data.type);

    // Electricity / water: fill the amount and due date from the tenant's unpaid bill.
    const applyUtility = (type: PayType, tenantId: string) => {
        const bill = type === 'rent' ? undefined : utilityBills.find((b) => String(b.tenant_id) === tenantId && b.type === type);
        return bill ? { amount: bill.amount, due_date: bill.due_date.slice(0, 10) } : {};
    };
    const total = (Number(data.amount) || 0) + autoLateFee;

    const submit: FormEventHandler = (e) => {
        e.preventDefault();

        if (isEdit && payment) {
            form.transform((d) => ({
                amount: d.amount,
                payment_date: d.payment_date,
                payment_method: d.payment_method,
                status: d.status,
                notes: d.notes,
            }));
            form.put(`/admin/payments/${payment.payment_id}`, { preserveScroll: true, onSuccess: () => onClose() });
            return;
        }

        form.transform((d) => ({
            type: d.type,
            tenant_id: d.tenant_id,
            address: d.address,
            amount: d.amount,
            payment_date: d.payment_date,
            due_date: d.due_date,
            payment_method: d.payment_method,
            receipt: d.receipt,
            notes: d.notes,
        }));
        form.post('/admin/payments', { forceFormData: true, preserveScroll: true, onSuccess: () => onClose() });
    };

    return (
        <ModalShell
            eyebrow={isEdit ? `Payment #PAY-${payment!.payment_id}` : 'Front desk transaction'}
            title={isEdit ? 'Edit Payment Record' : 'Record Manual Payment'}
            subtitle={
                isEdit
                    ? 'Update the details of this payment. The ledger changes immediately.'
                    : 'For rent, electricity or water received in person, including late or overdue payments.'
            }
            onClose={onClose}
            footer={
                <div className="flex items-center gap-3">
                    <div className="mr-auto min-w-0">
                        {isEdit ? (
                            <>
                                <p className="text-[11px] uppercase tracking-wide text-neutral-400">Status after saving</p>
                                <StatusBadge cls={statusStyle[afterStatus]}>{afterStatus}</StatusBadge>
                                {afterStatus === 'paid' && (
                                    <span className={`ml-1.5 text-[11px] ${editLate > 0 ? 'text-amber-600' : 'text-emerald-600'}`}>
                                        {editLate > 0 ? `Paid ${editLate} day${editLate > 1 ? 's' : ''} late` : 'On time'}
                                    </span>
                                )}
                                {afterStatus === 'pending' && payment && daysLateUnpaid(payment.due_date) > 0 && (
                                    <span className="ml-1.5 text-[11px] text-rose-600">
                                        {daysLateUnpaid(payment.due_date)} day{daysLateUnpaid(payment.due_date) > 1 ? 's' : ''} late
                                    </span>
                                )}
                            </>
                        ) : (
                            <>
                                <p className="text-[11px] uppercase tracking-wide text-neutral-400">Total to collect</p>
                                <p className="text-lg font-semibold leading-tight text-[#862846]">{money(total)}</p>
                            </>
                        )}
                    </div>
                    <button type="button" onClick={onClose} className="rounded-lg border border-neutral-300 bg-white px-4 py-2.5 text-sm text-neutral-600 hover:bg-neutral-50">
                        Cancel
                    </button>
                    <button
                        type="submit"
                        form={FORM_ID}
                        disabled={processing}
                        className="flex items-center gap-1.5 rounded-lg px-5 py-2.5 text-sm font-medium text-white disabled:opacity-60"
                        style={{ background: 'linear-gradient(90deg, #b3395a 0%, #862846 100%)' }}
                    >
                        <CheckCircle2 className="h-4 w-4" />
                        {processing ? 'Saving...' : isEdit ? 'Save Changes' : 'Save Payment'}
                    </button>
                </div>
            }
        >
            <form id={FORM_ID} onSubmit={submit} className="space-y-6">
                {/* 1. Tenant */}
                <section>
                    <SectionTitle>Tenant</SectionTitle>
                    {isEdit && payment ? (
                        <div className="flex items-center gap-3 rounded-lg border border-neutral-200 bg-neutral-50 p-3">
                            <div className="flex h-9 w-9 items-center justify-center rounded-full bg-rose-100 text-xs font-semibold text-[#862846]">
                                {initials(payment.tenant.user.full_name)}
                            </div>
                            <div className="min-w-0 flex-1">
                                <p className="truncate text-sm font-medium text-neutral-900">{payment.tenant.user.full_name}</p>
                                <p className="text-xs text-neutral-400">Room {payment.tenant.room?.room_number ?? '—'}</p>
                            </div>
                            <span className="rounded-full bg-white px-2.5 py-1 text-[11px] text-neutral-500 ring-1 ring-neutral-200">
                                Due {fmtDate(payment.due_date)}
                            </span>
                        </div>
                    ) : (
                        <div className="space-y-3">
                            <div className="grid grid-cols-3 gap-3">
                                <div className="col-span-2">
                                    <Field label="Tenant *" error={errors.tenant_id}>
                                        <select
                                            value={data.tenant_id}
                                            onChange={(e) => {
                                                const t = tenants.find((x) => String(x.tenant_id) === e.target.value);
                                                setData({ ...data, tenant_id: e.target.value, address: t?.address ?? '', ...applyUtility(data.type, e.target.value) });
                                            }}
                                            className={inputCls}
                                        >
                                            <option value="">Select tenant</option>
                                            {tenants.map((t) => (
                                                <option key={t.tenant_id} value={t.tenant_id}>
                                                    {t.name}
                                                </option>
                                            ))}
                                        </select>
                                    </Field>
                                </div>
                                <Field label="Room">
                                    <input value={selected?.room ?? ''} disabled placeholder="—" className={inputCls} />
                                </Field>
                            </div>
                            <Field label="Address" error={errors.address} hint="Auto-filled from the tenant record. Appears on the receipt.">
                                <input value={data.address} onChange={(e) => setData('address', e.target.value)} className={inputCls} />
                            </Field>
                        </div>
                    )}
                </section>

                {/* 2. Payment */}
                <section>
                    <SectionTitle>Payment</SectionTitle>
                    {!isEdit && (
                        <div className="mb-3">
                            <Field label="Payment for">
                                <div className="grid grid-cols-3 gap-1 rounded-lg bg-neutral-100 p-1">
                                    {(['rent', 'electricity', 'water'] as PayType[]).map((t) => (
                                        <button
                                            key={t}
                                            type="button"
                                            onClick={() => setData({ ...data, type: t, ...(t === 'rent' ? {} : applyUtility(t, data.tenant_id)) })}
                                            className={`rounded-md py-1.5 text-sm transition ${
                                                data.type === t ? 'bg-white font-medium text-[#862846] shadow-sm' : 'text-neutral-500 hover:text-neutral-700'
                                            }`}
                                        >
                                            {TYPE_LABEL[t]}
                                        </button>
                                    ))}
                                </div>
                            </Field>
                            {data.type !== 'rent' && data.tenant_id && !utilityBill && (
                                <p className="mt-1.5 text-xs text-rose-600">
                                    No unpaid {data.type} bill for this resident. Use “Utility Bill” to generate it first.
                                </p>
                            )}
                            {utilityBill?.description && <p className="mt-1.5 text-xs text-neutral-500">{utilityBill.description}</p>}
                        </div>
                    )}
                    <div className="grid grid-cols-2 gap-3">
                        <Field
                            label={isEdit ? 'Amount (₱)' : 'Amount (₱) *'}
                            error={errors.amount}
                            hint={isEdit ? undefined : 'Bill amount only. The late fee is added automatically.'}
                        >
                            <input
                                type="number"
                                step="0.01"
                                min="0"
                                value={data.amount}
                                onChange={(e) => setData('amount', e.target.value)}
                                placeholder="0.00"
                                className={inputCls}
                            />
                        </Field>
                        <Field label={isEdit ? 'Payment date' : 'Payment date *'} error={errors.payment_date}>
                            <input type="date" value={data.payment_date} onChange={(e) => setData('payment_date', e.target.value)} className={inputCls} />
                        </Field>
                        <Field label="Due date" error={errors.due_date} hint={isEdit ? 'Fixed once the bill is created.' : undefined}>
                            <input
                                type="date"
                                value={data.due_date}
                                disabled={isEdit}
                                onChange={(e) => setData('due_date', e.target.value)}
                                className={inputCls}
                            />
                        </Field>
                        <Field label="Method" error={errors.payment_method}>
                            <MethodPicker value={data.payment_method} onChange={(v) => setData('payment_method', v)} />
                        </Field>
                    </div>

                    {isLate && (
                        <div className="mt-3 rounded-lg border border-amber-200 bg-amber-50 p-3">
                            <p className="flex items-center gap-1.5 text-xs font-medium text-amber-700">
                                <AlertTriangle className="h-3.5 w-3.5" />
                                {daysLate} day{daysLate > 1 ? 's' : ''} past due
                            </p>
                            <div className="mt-2 flex items-center justify-between text-sm">
                                <span className="text-amber-800">Late fee (automatic)</span>
                                <span className="font-semibold text-amber-800">{money(autoLateFee)}</span>
                            </div>
                            <p className="mt-1 text-[11px] text-amber-700">
                                {data.type !== 'rent'
                                    ? autoLateFee === 0
                                        ? 'No penalty yet (the first ₱50 applies after the 15th).'
                                        : autoLateFee === 50
                                          ? '₱50 penalty (not paid by the 15th).'
                                          : '₱50 + ₱50 cutoff penalty (not paid by the 30th).'
                                    : autoLateFee === 0
                                      ? `Within the grace period (until ${graceEndLabel(data.due_date)}). No penalty.`
                                      : autoLateFee === 100
                                        ? `₱100 penalty (paid after the grace period, which ended ${graceEndLabel(data.due_date)}).`
                                        : '₱100 penalty + ₱50 cutoff penalty (more than 15 days after the due date).'}
                            </p>
                        </div>
                    )}

                    {isEdit && (
                        <div className="mt-3">
                            <Field label="Payment status" hint="Unpaid bills past the due date show as Overdue automatically.">
                                <select
                                    value={data.status}
                                    onChange={(e) => setData('status', e.target.value as Payment['status'])}
                                    className={inputCls}
                                >
                                    <option value="pending">Unpaid (not yet paid)</option>
                                    <option value="paid">Paid (settled and verified)</option>
                                </select>
                            </Field>
                        </div>
                    )}
                </section>

                {/* 3. Attachments & notes */}
                <section>
                    <SectionTitle>{isEdit ? 'Notes' : 'Receipt & notes'}</SectionTitle>
                    <div className="space-y-3">
                        {!isEdit && (
                            <Field label="Receipt photo (optional)" error={errors.receipt}>
                                <label className="flex cursor-pointer items-center gap-3 rounded-lg border border-dashed border-neutral-300 px-3 py-2.5 text-sm text-neutral-500 hover:bg-neutral-50">
                                    <Upload className="h-4 w-4 shrink-0 text-neutral-400" />
                                    <span className="truncate">{data.receipt ? data.receipt.name : 'Click to upload (JPG or PNG, up to 5MB)'}</span>
                                    <input type="file" accept="image/*" className="hidden" onChange={(e) => setData('receipt', e.target.files?.[0] ?? null)} />
                                </label>
                            </Field>
                        )}
                        <Field label={isEdit ? 'Internal notes (staff only)' : 'Notes (optional)'}>
                            <textarea
                                value={data.notes}
                                onChange={(e) => setData('notes', e.target.value)}
                                rows={2}
                                placeholder={isEdit ? 'Visible to staff only' : 'Paid in full for October rent at the front desk'}
                                className={inputCls}
                            />
                        </Field>
                    </div>
                </section>

                {!isEdit && (
                    <p className={`flex items-center gap-1.5 text-xs ${isLate ? 'text-amber-600' : 'text-emerald-600'}`}>
                        <Check className="h-3.5 w-3.5" />
                        {isLate ? 'Will be recorded as a late payment and marked Paid.' : 'Will be marked Paid immediately.'}
                    </p>
                )}
            </form>
        </ModalShell>
    );
}

/* ---------------- Send Payment Reminder ---------------- */

function ReminderModal({ payment, onClose }: { payment: Payment; onClose: () => void }) {
    const [processing, setProcessing] = useState(false);

    const isLate = new Date(payment.due_date.slice(0, 10)) < new Date(new Date().toLocaleDateString('en-CA'));
    // What is owed today: the bill plus any late fee that has built up.
    const fee = Number(payment.late_fee_due ?? 0);
    const totalDue = Number(payment.amount) + fee;
    const owed = fee > 0 ? `${money(totalDue)} (${money(Number(payment.amount))} + ${money(fee)} late fee)` : money(totalDue);
    const message = `Hi ${payment.tenant.user.full_name.split(' ')[0]}, this is a friendly reminder that your ${payment.type === 'electricity' ? 'electricity bill' : payment.type === 'water' ? 'water bill' : 'rent'} of ${owed} for Room ${payment.tenant.room?.room_number ?? '—'} ${isLate ? 'is now overdue' : 'is due'}. Please settle on or before ${fmtDate(payment.due_date)}, or upload your proof of payment through the app.`;

    const send = () => {
        router.post(`/admin/payments/${payment.payment_id}/remind`, { message }, {
            preserveScroll: true,
            onStart: () => setProcessing(true),
            onFinish: () => setProcessing(false),
            onSuccess: () => onClose(),
        });
    };

    return (
        <div className="fixed inset-0 bg-black/40 flex items-center justify-center p-4 z-50">
            <div className="bg-white rounded-2xl w-full max-w-md p-6">
                <div className="flex items-start justify-between mb-4">
                    <div>
                        <h2 className="text-lg font-semibold text-neutral-900">Send Payment Reminder</h2>
                        <p className="text-xs text-neutral-400 uppercase tracking-wide">DormEase Tenant Communications</p>
                    </div>
                    <button onClick={onClose} className="text-neutral-400 hover:text-neutral-600">
                        <X className="w-4 h-4" />
                    </button>
                </div>

                <div className="rounded-lg border border-neutral-200 p-3 text-sm mb-4">
                    <div className="flex justify-between mb-1">
                        <span className="text-neutral-500">Tenant: {payment.tenant.user.full_name}</span>
                        <span className="text-neutral-500">Room: {payment.tenant.room?.room_number ?? '—'}</span>
                    </div>
                    <div className="flex justify-between items-center mt-2">
                        <div>
                            <p className="text-xs text-neutral-400">OUTSTANDING DUES</p>
                            <p className="text-xl font-semibold text-[#862846]">{money(totalDue)}</p>
                            {fee > 0 && (
                                <p className="text-[11px] text-rose-600">
                                    {money(Number(payment.amount))} + {money(fee)} late fee
                                </p>
                            )}
                        </div>
                        <StatusBadge cls="bg-rose-50 text-rose-600">Due {fmtDate(payment.due_date)}</StatusBadge>
                    </div>
                </div>

                <p className="text-sm font-medium text-neutral-700 mb-1">Reminder Message</p>
                <div className="rounded-lg bg-neutral-50 border border-neutral-200 p-3 text-sm text-neutral-600 mb-4">{message}</div>

                <div className="flex gap-3">
                    <button onClick={onClose} className="flex-1 py-2.5 rounded-lg border border-neutral-300 text-sm text-neutral-600">
                        Cancel
                    </button>
                    <button
                        onClick={send}
                        disabled={processing}
                        className="flex-1 flex items-center justify-center gap-1.5 py-2.5 rounded-lg text-white text-sm font-medium disabled:opacity-60"
                        style={{ background: 'linear-gradient(90deg, #b3395a 0%, #862846 100%)' }}
                    >
                        <Send className="w-4 h-4" />
                        {processing ? 'Sending...' : 'Send Reminder'}
                    </button>
                </div>
            </div>
        </div>
    );
}

/* ---------------- Reject Payment ---------------- */

const rejectPresets = ['Blurry', 'Mismatch', 'Duplicate'];

function RejectModal({ payment, onClose }: { payment: Payment; onClose: () => void }) {
    const { data, setData, post, processing } = useForm({ rejection_reason: '' });

    const submit: FormEventHandler = (e) => {
        e.preventDefault();
        post(`/admin/payments/${payment.payment_id}/reject`, { preserveScroll: true, onSuccess: () => onClose() });
    };

    return (
        <div className="fixed inset-0 bg-black/40 flex items-center justify-center p-4 z-50">
            <div className="bg-white rounded-2xl w-full max-w-md p-6">
                <div className="flex items-start gap-3 mb-2">
                    <div className="w-9 h-9 rounded-full bg-rose-50 text-rose-600 flex items-center justify-center shrink-0">
                        <XCircle className="w-5 h-5" />
                    </div>
                    <div>
                        <h2 className="text-base font-semibold text-neutral-900">Reject Payment Proof</h2>
                        <p className="text-sm text-neutral-500">
                            Reject this payment proof from {payment.tenant.user.full_name} (Room{' '}
                            {payment.tenant.room?.room_number ?? '—'})?
                        </p>
                    </div>
                </div>

                <div className="flex items-start gap-2 rounded-lg bg-rose-50 border border-rose-100 p-3 text-xs text-rose-700 my-4">
                    <AlertTriangle className="w-3.5 h-3.5 shrink-0 mt-0.5" />
                    The proof is removed and the bill goes back to Due so the tenant can upload again.
                </div>

                <form onSubmit={submit}>
                    <label className="block text-sm font-medium text-neutral-700 mb-1">Reason *</label>
                    <textarea
                        value={data.rejection_reason}
                        onChange={(e) => setData('rejection_reason', e.target.value)}
                        rows={2}
                        placeholder="Image unreadable / blurred receipt reference number"
                        className="w-full px-3 py-2 rounded-lg border border-neutral-300 text-sm focus:outline-none focus:ring-2 focus:ring-rose-400"
                    />

                    <div className="flex gap-2 mt-2 mb-5">
                        <span className="text-xs text-neutral-400 self-center">Presets:</span>
                        {rejectPresets.map((preset) => (
                            <button
                                key={preset}
                                type="button"
                                onClick={() => setData('rejection_reason', preset)}
                                className="text-xs px-2.5 py-1 rounded-full bg-neutral-100 text-neutral-600 hover:bg-neutral-200"
                            >
                                {preset}
                            </button>
                        ))}
                    </div>

                    <div className="flex gap-3">
                        <button type="button" onClick={onClose} className="flex-1 py-2.5 rounded-lg border border-neutral-300 text-sm text-neutral-600">
                            Cancel
                        </button>
                        <button
                            type="submit"
                            disabled={processing || !data.rejection_reason.trim()}
                            className="flex-1 py-2.5 rounded-lg bg-rose-600 text-white text-sm font-medium hover:bg-rose-700 disabled:opacity-60"
                        >
                            {processing ? 'Rejecting...' : 'Reject Payment'}
                        </button>
                    </div>
                </form>
            </div>
        </div>
    );
}

/* ---------------- Generate Utility Bill ---------------- */

function UtilityBillModal({
    rooms,
    activeResidents,
    result,
    onClose,
}: {
    rooms: UtilityRoom[];
    activeResidents: number;
    result: string | null;
    onClose: () => void;
}) {
    const today = new Date().toLocaleDateString('en-CA');
    const [type, setType] = useState<'electricity' | 'water'>('electricity');
    const [roomId, setRoomId] = useState('');
    const [billingDate, setBillingDate] = useState(today);
    const [total, setTotal] = useState('');
    const [errors, setErrors] = useState<Record<string, string>>({});
    const [processing, setProcessing] = useState(false);
    const [done, setDone] = useState(false);

    const residents = type === 'water' ? activeResidents : (rooms.find((r) => String(r.room_id) === roomId)?.residents ?? 0);
    const amount = Number(total) || 0;
    const share = residents > 0 ? Math.floor((amount / residents) * 100) / 100 : 0;
    const dueDate = (() => {
        const d = new Date(billingDate);
        d.setUTCDate(d.getUTCDate() + 7);
        return Number.isNaN(d.getTime()) ? '' : d.toISOString().slice(0, 10);
    })();

    const generate = () =>
        router.post(
            '/admin/payments/utilities',
            { type, billing_date: billingDate, total_amount: total, room_id: type === 'electricity' ? roomId : null },
            {
                preserveScroll: true,
                onStart: () => {
                    setProcessing(true);
                    setErrors({});
                },
                onFinish: () => setProcessing(false),
                onError: (e) => setErrors(e as Record<string, string>),
                onSuccess: () => setDone(true),
            },
        );

    return (
        <div className="fixed inset-0 bg-black/40 flex items-center justify-center p-4 z-50">
            <div className="bg-white rounded-2xl w-full max-w-md p-6 max-h-[90vh] overflow-y-auto">
                {done ? (
                    <div className="text-center">
                        <div className="w-14 h-14 rounded-full bg-emerald-500 text-white flex items-center justify-center mx-auto mb-4">
                            <Check className="w-6 h-6" />
                        </div>
                        <h2 className="text-base font-semibold text-neutral-900 mb-2">Utility Bill Generated</h2>
                        <p className="text-sm text-neutral-500 mb-5">{result}</p>
                        <button onClick={onClose} className="w-full py-2.5 rounded-lg text-white text-sm font-medium" style={{ background: 'linear-gradient(90deg, #e8557a 0%, #862846 100%)' }}>
                            Done
                        </button>
                    </div>
                ) : (
                    <>
                        <h2 className="text-base font-semibold text-neutral-900">Generate Utility Bill</h2>
                        <p className="text-sm text-neutral-500 mt-1 mb-4">
                            Electricity is split between the residents of the room. Water is split between all Active residents.
                        </p>

                        <div className="grid grid-cols-2 gap-1 rounded-lg bg-neutral-100 p-1 mb-4">
                            {(['electricity', 'water'] as const).map((t) => (
                                <button
                                    key={t}
                                    type="button"
                                    onClick={() => setType(t)}
                                    className={`flex items-center justify-center gap-1.5 rounded-md py-1.5 text-sm transition ${
                                        type === t ? 'bg-white font-medium text-[#862846] shadow-sm' : 'text-neutral-500'
                                    }`}
                                >
                                    {t === 'electricity' ? <Zap className="h-4 w-4" /> : <Droplets className="h-4 w-4" />} {TYPE_LABEL[t]}
                                </button>
                            ))}
                        </div>

                        <div className="space-y-3">
                            {type === 'electricity' && (
                                <Field label="Room (submeter) *" error={errors.room_id}>
                                    <select value={roomId} onChange={(e) => setRoomId(e.target.value)} className={inputCls}>
                                        <option value="">Select room</option>
                                        {rooms.map((r) => (
                                            <option key={r.room_id} value={r.room_id} disabled={r.residents === 0}>
                                                {r.room_number} · {r.residents} resident{r.residents === 1 ? '' : 's'}
                                            </option>
                                        ))}
                                    </select>
                                </Field>
                            )}
                            <div className="grid grid-cols-2 gap-3">
                                <Field label="Total bill (₱) *" error={errors.total_amount}>
                                    <input type="number" min="0" step="0.01" value={total} onChange={(e) => setTotal(e.target.value)} placeholder="0.00" className={inputCls} />
                                </Field>
                                <Field label="Billing date *" error={errors.billing_date}>
                                    <input type="date" value={billingDate} onChange={(e) => setBillingDate(e.target.value)} className={inputCls} />
                                </Field>
                            </div>
                        </div>

                        <div className="mt-4 rounded-lg bg-neutral-50 border border-neutral-200 p-3 text-sm space-y-1.5">
                            <div className="flex justify-between">
                                <span className="text-neutral-500">Split between</span>
                                <span className="text-neutral-800">{residents} resident{residents === 1 ? '' : 's'}</span>
                            </div>
                            <div className="flex justify-between">
                                <span className="text-neutral-500">Each pays</span>
                                <span className="font-semibold text-[#862846]">{money(share)}</span>
                            </div>
                            <div className="flex justify-between">
                                <span className="text-neutral-500">Due date (7 days after billing)</span>
                                <span className="text-neutral-800">{dueDate ? fmtDate(dueDate) : '—'}</span>
                            </div>
                        </div>

                        <div className="mt-4 flex items-start gap-2 rounded-lg bg-amber-50 border border-amber-100 p-3 text-xs text-amber-700">
                            <AlertTriangle className="w-3.5 h-3.5 shrink-0 mt-0.5" />
                            Late penalty: ₱50 if not paid by the 15th, ₱50 more if not paid by the 30th. It is added automatically when you record the payment.
                        </div>

                        <div className="mt-5 flex gap-3">
                            <button onClick={onClose} className="flex-1 py-2.5 rounded-lg bg-neutral-100 text-sm font-medium text-neutral-700 hover:bg-neutral-200">
                                Cancel
                            </button>
                            <button
                                onClick={generate}
                                disabled={processing || !total || (type === 'electricity' && !roomId) || residents === 0}
                                className="flex-1 py-2.5 rounded-lg text-white text-sm font-medium disabled:opacity-50"
                                style={{ background: 'linear-gradient(90deg, #e8557a 0%, #862846 100%)' }}
                            >
                                {processing ? 'Generating...' : 'Generate'}
                            </button>
                        </div>
                    </>
                )}
            </div>
        </div>
    );
}

/* ---------------- Generate Monthly Billing ---------------- */

function GenerateBillingModal({
    month,
    dueDate,
    result,
    onClose,
}: {
    month: string;
    dueDate: string;
    result: string | null;
    onClose: () => void;
}) {
    const [processing, setProcessing] = useState(false);
    const [done, setDone] = useState(false);
    const monthLabel = new Date(`${month}-01`).toLocaleDateString('en-US', { month: 'long', year: 'numeric' });

    const generate = () => {
        router.post('/admin/payments/generate', { month, due_date: dueDate }, {
            preserveScroll: true,
            onStart: () => setProcessing(true),
            onFinish: () => setProcessing(false),
            onSuccess: () => setDone(true),
        });
    };

    return (
        <div className="fixed inset-0 bg-black/40 flex items-center justify-center p-4 z-50">
            <div className="bg-white rounded-2xl w-full max-w-sm p-6 text-center">
                <div
                    className={`w-14 h-14 rounded-full text-white flex items-center justify-center mx-auto mb-4 ${done ? 'bg-emerald-500' : 'bg-[#862846]'}`}
                >
                    {done ? <Check className="w-6 h-6" /> : <CalendarPlus className="w-6 h-6" />}
                </div>

                {done ? (
                    <>
                        <h2 className="text-base font-semibold text-neutral-900 mb-2">Billing Generated</h2>
                        <p className="text-sm text-neutral-500 mb-5">{result ?? `Billing for ${monthLabel} is done.`}</p>
                        <button
                            onClick={onClose}
                            className="w-full py-2.5 rounded-lg text-white text-sm font-medium"
                            style={{ background: 'linear-gradient(90deg, #e8557a 0%, #862846 100%)' }}
                        >
                            Done
                        </button>
                    </>
                ) : (
                    <>
                        <h2 className="text-base font-semibold text-neutral-900 mb-2">Generate Billing?</h2>
                        <p className="text-sm text-neutral-500 mb-4">
                            This creates one bill for every Active resident for <span className="font-medium text-neutral-700">{monthLabel}</span>.
                        </p>

                        <div className="rounded-lg bg-neutral-50 border border-neutral-200 p-3 text-sm flex justify-between mb-4 text-left">
                            <div>
                                <p className="text-xs text-neutral-400">BILLING MONTH</p>
                                <p className="text-neutral-700">{monthLabel}</p>
                            </div>
                            <div className="text-right">
                                <p className="text-xs text-neutral-400">DUE DATE</p>
                                <p className="text-neutral-700">{fmtDate(dueDate)}</p>
                            </div>
                        </div>

                        <div className="flex items-start gap-2 rounded-lg bg-amber-50 border border-amber-100 p-3 text-xs text-amber-700 mb-5 text-left">
                            <AlertTriangle className="w-3.5 h-3.5 shrink-0 mt-0.5" />
                            Amount is each resident&apos;s room rate. Residents who already have a bill that month, or who move in after it, are skipped.
                        </div>

                        <div className="flex gap-3">
                            <button onClick={onClose} className="flex-1 py-2.5 rounded-lg bg-neutral-100 text-sm font-medium text-neutral-700 hover:bg-neutral-200">
                                Cancel
                            </button>
                            <button
                                onClick={generate}
                                disabled={processing}
                                className="flex-1 py-2.5 rounded-lg text-white text-sm font-medium disabled:opacity-60"
                                style={{ background: 'linear-gradient(90deg, #e8557a 0%, #862846 100%)' }}
                            >
                                {processing ? 'Generating...' : 'Generate'}
                            </button>
                        </div>
                    </>
                )}
            </div>
        </div>
    );
}

/* ---------------- Confirm Payment Verification ---------------- */

function VerifyModal({ payment, onClose }: { payment: Payment; onClose: () => void }) {
    const [processing, setProcessing] = useState(false);

    // The fee saved when the tenant uploaded the proof is added to the amount on verify.
    const fee = Number(payment.late_fee ?? 0);
    const total = Number(payment.amount) + fee;

    const confirm = () => {
        router.post(`/admin/payments/${payment.payment_id}/verify`, {}, {
            preserveScroll: true,
            onStart: () => setProcessing(true),
            onFinish: () => setProcessing(false),
            onSuccess: () => onClose(),
        });
    };

    return (
        <div className="fixed inset-0 bg-black/40 flex items-center justify-center p-4 z-50">
            <div className="bg-white rounded-2xl w-full max-w-sm p-6 text-center">
                <div className="w-14 h-14 rounded-full bg-emerald-500 text-white flex items-center justify-center mx-auto mb-4">
                    <Check className="w-6 h-6" />
                </div>
                <h2 className="text-base font-semibold text-neutral-900 mb-2">Confirm Payment Verification</h2>
                <p className="text-sm text-neutral-500 mb-4">
                    Confirm this payment of {money(total)} from {payment.tenant.user.full_name} for Room{' '}
                    {payment.tenant.room?.room_number ?? '—'}?
                    {fee > 0 && (
                        <span className="mt-1 block text-xs text-amber-600">
                            {money(Number(payment.amount))} + {money(fee)} late fee
                        </span>
                    )}
                </p>

                <div className="rounded-lg bg-neutral-50 border border-neutral-200 p-3 text-sm flex justify-between mb-4 text-left">
                    <div>
                        <p className="text-xs text-neutral-400">METHOD</p>
                        <p className="text-neutral-700">{payment.payment_method}</p>
                    </div>
                    <div className="text-right">
                        <p className="text-xs text-neutral-400">DORM RENT</p>
                        <p className="text-emerald-600 font-medium">Paid in Full</p>
                    </div>
                </div>

                <div className="flex items-start gap-2 rounded-lg bg-emerald-50 border border-emerald-100 p-3 text-xs text-emerald-700 mb-5 text-left">
                    <CheckCircle2 className="w-3.5 h-3.5 shrink-0 mt-0.5" />
                    This marks the bill as paid and updates the monthly collections right away.
                </div>

                <div className="flex gap-3">
                    <button onClick={onClose} className="flex-1 py-2.5 rounded-lg bg-neutral-100 text-sm font-medium text-neutral-700 hover:bg-neutral-200">
                        Cancel
                    </button>
                    <button
                        onClick={confirm}
                        disabled={processing}
                        className="flex-1 py-2.5 rounded-lg text-white text-sm font-medium disabled:opacity-60"
                        style={{ background: 'linear-gradient(90deg, #e8557a 0%, #862846 100%)' }}
                    >
                        {processing ? 'Confirming...' : 'Confirm Verification'}
                    </button>
                </div>
            </div>
        </div>
    );
}

/* ---------------- View Proof of Payment ---------------- */

function ProofModal({ payment, onClose, onReject }: { payment: Payment; onClose: () => void; onReject: () => void }) {
    const [processing, setProcessing] = useState(false);

    // Bill amount plus the late fee saved when the tenant uploaded this proof.
    const fee = Number(payment.late_fee ?? 0);
    const total = Number(payment.amount) + fee;

    const approve = () => {
        router.post(`/admin/payments/${payment.payment_id}/verify`, {}, {
            preserveScroll: true,
            onStart: () => setProcessing(true),
            onFinish: () => setProcessing(false),
            onSuccess: () => onClose(),
        });
    };

    return (
        <div className="fixed inset-0 bg-black/40 flex items-center justify-center p-4 z-50">
            <div className="bg-white rounded-2xl w-full max-w-md p-6">
                <div className="flex items-start justify-between mb-4">
                    <div>
                        <h2 className="text-base font-semibold text-neutral-900">Proof of Payment — {payment.tenant.user.full_name}</h2>
                        <p className="text-xs text-neutral-400">Tenant Portal</p>
                    </div>
                    <button onClick={onClose} className="text-neutral-400 hover:text-neutral-600">
                        <X className="w-4 h-4" />
                    </button>
                </div>

                <div className="rounded-lg overflow-hidden border border-neutral-200 mb-4">
                    <img src={payment.proof_image_url ?? ''} alt="Payment proof" className="w-full max-h-64 object-contain bg-neutral-50" />
                </div>

                <p className="text-xs text-neutral-400 uppercase tracking-wide mb-2">Transaction Breakdown</p>
                <div className="grid grid-cols-2 gap-3 text-sm mb-4">
                    <div>
                        <p className="text-xs text-neutral-400">Tenant</p>
                        <p className="text-neutral-800">
                            {payment.tenant.user.full_name} — Room {payment.tenant.room?.room_number ?? '—'}
                        </p>
                    </div>
                    <div className="text-right">
                        <p className="text-xs text-neutral-400">Total Paid</p>
                        <p className="text-[#862846] font-semibold">{money(total)}</p>
                        {fee > 0 && <p className="text-[10px] text-amber-600">{money(Number(payment.amount))} + {money(fee)} late fee</p>}
                    </div>
                    <div>
                        <p className="text-xs text-neutral-400">Due Date</p>
                        <p className="text-neutral-800">{fmtDate(payment.due_date)}</p>
                    </div>
                    <div className="text-right">
                        <p className="text-xs text-neutral-400">Status</p>
                        <StatusBadge cls={statusStyle[payment.status]}>{payment.status}</StatusBadge>
                    </div>
                </div>

                <div className="flex gap-3">
                    <button
                        onClick={onReject}
                        className="flex items-center gap-1.5 px-4 py-2.5 rounded-lg border border-rose-200 text-rose-600 text-sm font-medium hover:bg-rose-50"
                    >
                        <XCircle className="w-4 h-4" /> Reject
                    </button>
                    <button
                        onClick={approve}
                        disabled={processing || payment.status !== 'pending'}
                        className="flex-1 flex items-center justify-center gap-1.5 py-2.5 rounded-lg text-white text-sm font-medium disabled:opacity-60"
                        style={{ background: 'linear-gradient(90deg, #e8557a 0%, #862846 100%)' }}
                    >
                        <CheckCircle2 className="w-4 h-4" />
                        {processing ? 'Approving...' : 'Approve Payment'}
                    </button>
                </div>
            </div>
        </div>
    );
}

/* ---------------- Delete Payment ---------------- */

const deleteReasons = ['Accidental duplicate entry', 'Incorrect amount recorded', 'Wrong tenant selected', 'Other'];

function DeleteModal({ payment, onClose }: { payment: Payment; onClose: () => void }) {
    const [reason, setReason] = useState(deleteReasons[0]);
    const [processing, setProcessing] = useState(false);

    const confirmDelete = () => {
        router.delete(`/admin/payments/${payment.payment_id}`, {
            data: { reason },
            preserveScroll: true,
            onStart: () => setProcessing(true),
            onFinish: () => setProcessing(false),
            onSuccess: () => onClose(),
        });
    };

    return (
        <div className="fixed inset-0 bg-black/40 flex items-center justify-center p-4 z-50">
            <div className="relative bg-white rounded-2xl w-full max-w-md p-6">
                <button onClick={onClose} className="absolute top-4 right-4 text-neutral-400 hover:text-neutral-600">
                    <X className="w-4 h-4" />
                </button>

                <h2 className="text-base font-semibold text-neutral-900 mb-1">Delete Payment Record?</h2>
                <p className="text-sm text-neutral-500 mb-4">
                    Are you sure you want to permanently delete the payment record of {money(Number(payment.amount))} for{' '}
                    {payment.tenant.user.full_name} (Room {payment.tenant.room?.room_number ?? '—'})?
                </p>

                <div className="flex items-start gap-2 rounded-lg bg-rose-50 border border-rose-100 p-3 text-xs text-rose-700 mb-4">
                    <AlertTriangle className="w-3.5 h-3.5 shrink-0 mt-0.5" />
                    This action cannot be undone. Removing this record will mark the billing cycle as unpaid or overdue, and
                    immediately recalculate monthly collections.
                </div>

                <div className="rounded-lg border border-neutral-200 p-3 text-sm mb-4">
                    <p className="text-xs text-neutral-400 mb-1">TARGET TRANSACTION</p>
                    <div className="flex justify-between">
                        <div>
                            <p className="text-neutral-800">{payment.tenant.user.full_name}</p>
                            <p className="text-xs text-neutral-400">Room {payment.tenant.room?.room_number ?? '—'}</p>
                        </div>
                        <div className="text-right">
                            <p className="text-[#862846] font-medium">
                                {money(Number(payment.amount))} · {payment.payment_method}
                            </p>
                            <p className="text-xs text-neutral-400">{fmtDate(payment.due_date)}</p>
                        </div>
                    </div>
                </div>

                <label className="block text-sm font-medium text-neutral-700 mb-1">Reason for Deletion (required for audit log)</label>
                <select
                    value={reason}
                    onChange={(e) => setReason(e.target.value)}
                    className="w-full px-3 py-2 rounded-lg border border-neutral-300 text-sm mb-5 focus:outline-none focus:ring-2 focus:ring-rose-400"
                >
                    {deleteReasons.map((r) => (
                        <option key={r} value={r}>
                            {r}
                        </option>
                    ))}
                </select>

                <div className="flex gap-3">
                    <button onClick={onClose} className="flex-1 py-2.5 rounded-lg bg-neutral-100 text-sm font-medium text-neutral-700 hover:bg-neutral-200">
                        Cancel
                    </button>
                    <button
                        onClick={confirmDelete}
                        disabled={processing}
                        className="flex-1 flex items-center justify-center gap-1.5 py-2.5 rounded-lg bg-red-700 text-white text-sm font-medium hover:bg-red-800 disabled:opacity-60"
                    >
                        <Trash2 className="w-4 h-4" />
                        {processing ? 'Deleting...' : 'Delete Record'}
                    </button>
                </div>

                <p className="flex items-center gap-1 text-xs text-neutral-400 mt-3">
                    <ShieldAlert className="w-3 h-3" /> Audit logged to server logs
                </p>
            </div>
        </div>
    );
}

/* ---------------- Official Receipt (auto-generated) ---------------- */

const BUSINESS = {
    name: 'C. NARCISO BUILDING',
    address: 'San Vicente, Urdaneta City, Pangasinan',
    owner: 'CONCHITA C. NARCISO - Prop.',
    tin: '297-740-608-000',
    // Printed name under the authorized signature (the signature itself is set in Admin > Settings).
    signatory: 'Rischiadel Quijom',
};

// Your last paper receipt was No. 0580, so the first generated one is 0581.
const RECEIPT_OFFSET = 580;
const receiptNo = (id: number) => String(RECEIPT_OFFSET + id).padStart(4, '0');

function ReceiptModal({ payment, signature, onClose }: { payment: Payment; signature: string | null; onClose: () => void }) {
    const date = new Date(payment.payment_date ?? payment.due_date).toLocaleDateString('en-US', {
        month: 'long',
        day: '2-digit',
        year: 'numeric',
    });
    const forMonth = new Date(payment.due_date).toLocaleDateString('en-US', { month: 'short', year: 'numeric' });
    const amount = Number(payment.amount).toLocaleString('en-PH', { minimumFractionDigits: 2 });
    const lateFee = Number(payment.late_fee ?? 0);
    const line = 'border-b border-dotted border-neutral-500 px-1 font-medium text-neutral-900';

    return (
        <div className="fixed inset-0 bg-black/40 flex items-center justify-center p-4 z-50">
            <style>{`
                @media print {
                    body * { visibility: hidden; }
                    #receipt-print, #receipt-print * { visibility: visible; }
                    #receipt-print { position: fixed; left: 0; top: 0; width: 100%; border: 1px solid #000; }
                }
            `}</style>

            <div className="bg-white rounded-2xl w-full max-w-md p-6 max-h-[92vh] overflow-y-auto">
                <div className="flex items-start justify-between mb-4 print:hidden">
                    <div>
                        <h2 className="text-base font-semibold text-neutral-900">Official Receipt</h2>
                        <p className="text-xs text-neutral-400">Auto-generated · {payment.tenant.user.full_name}</p>
                    </div>
                    <button onClick={onClose} aria-label="Close" className="text-neutral-400 hover:text-neutral-600">
                        <X className="w-4 h-4" />
                    </button>
                </div>

                <div id="receipt-print" className="border border-neutral-300 rounded-lg p-5 bg-white text-sm">
                    <div className="text-center leading-tight mb-3">
                        <p className="font-black tracking-wide text-neutral-900">{BUSINESS.name}</p>
                        <p className="text-xs text-neutral-700">{BUSINESS.address}</p>
                        <p className="text-xs font-semibold text-neutral-800">{BUSINESS.owner}</p>
                        <p className="text-xs text-neutral-700">Non VAT Reg. TIN: {BUSINESS.tin}</p>
                    </div>

                    <div className="flex items-end justify-between mb-3">
                        <p className="font-black text-neutral-900">OFFICIAL RECEIPT</p>
                        <p className="text-sm">
                            No. <span className="font-semibold text-red-600 tracking-wider">{receiptNo(payment.payment_id)}</span>
                        </p>
                    </div>

                    <div className="space-y-2.5">
                        <div className="flex gap-2">
                            <span className="text-neutral-600 shrink-0">Date</span>
                            <span className={`${line} flex-1`}>{date}</span>
                        </div>
                        <div className="flex gap-2">
                            <span className="text-neutral-600 shrink-0">Received from</span>
                            <span className={`${line} flex-1`}>{payment.tenant.user.full_name}</span>
                        </div>
                        <div className="flex gap-2">
                            <span className="text-neutral-600 shrink-0">Address</span>
                            <span className={`${line} flex-1`}>{payment.tenant.address ?? '\u00A0'}</span>
                        </div>
                        <div className="flex gap-2">
                            <span className="text-neutral-600 shrink-0">the amount of Pesos</span>
                            <span className={`${line} flex-1`}>{amount}</span>
                        </div>
                        <div className="flex gap-2">
                            <span className="text-neutral-600 shrink-0">in partial/full payment of</span>
                            <span className={`${line} flex-1`}>Rent of {forMonth}</span>
                        </div>
                        {/* Second line under "in partial/full payment of", like the paper receipt */}
                        <div className="flex gap-2">
                            <span className={`${line} min-h-6 flex-1`}>
                                {payment.payment_method}
                                {lateFee > 0 ? ` · incl. late fee ${money(lateFee)}` : ''}
                            </span>
                        </div>
                        <div className="flex gap-2 items-center">
                            <span className="text-neutral-600 shrink-0">₱</span>
                            <span className={`${line} flex-1 text-base font-semibold`}>{amount}</span>
                        </div>
                    </div>

                    {/* Printer / BIR authority footer, as printed at the bottom of the paper receipt */}
                    <div className="mt-4 border-t border-dotted border-neutral-400 pt-1.5 text-[9px] leading-tight text-neutral-500">
                        <p>ORAZA PRINTING PRESS, Urdaneta City</p>
                        <p>BIR Auth. No. OCN 4AU0000701327 9-01-10</p>
                        <p>25 Bkts. (50x2) SN: 0001-1250</p>
                    </div>

                    {/* Signatures: tenant (left) and fixed authorized signature (right) */}
                    <div className="mt-8 grid grid-cols-2 gap-6">
                        <div className="text-center">
                            <div className="h-14 flex items-end justify-center">
                                {payment.tenant_signature && (
                                    <img src={payment.tenant_signature} alt="Tenant signature" className="max-h-14 object-contain" />
                                )}
                            </div>
                            <p className="border-t border-neutral-700 mt-0.5 pt-0.5 text-sm font-semibold uppercase text-neutral-900">
                                {payment.tenant.user.full_name}
                            </p>
                            <p className="text-xs text-neutral-600">Tenant Signature</p>
                        </div>

                        <div className="text-center">
                            <div className="h-14 flex items-end justify-center">
                                {signature && <img src={signature} alt="Authorized signature" className="max-h-14 object-contain" />}
                            </div>
                            <p className="border-t border-neutral-700 mt-0.5 pt-0.5 text-sm font-semibold uppercase text-neutral-900">
                                {BUSINESS.signatory}
                            </p>
                            <p className="text-xs text-neutral-600">Authorized Signature</p>
                        </div>
                    </div>
                </div>

                {payment.proof_image_url && (
                    <div className="mt-4 print:hidden">
                        <p className="text-xs text-neutral-400 uppercase tracking-wide mb-2">Attached Proof of Payment</p>
                        <a href={payment.proof_image_url} target="_blank" rel="noreferrer">
                            <img
                                src={payment.proof_image_url}
                                alt="Payment proof"
                                className="w-full max-h-48 object-contain rounded-lg border border-neutral-200 bg-neutral-50"
                            />
                        </a>
                    </div>
                )}

                <div className="flex gap-3 mt-5 print:hidden">
                    <button onClick={onClose} className="flex-1 py-2.5 rounded-lg border border-neutral-300 text-sm text-neutral-600">
                        Close
                    </button>
                    <button
                        onClick={() => window.print()}
                        className="flex-1 flex items-center justify-center gap-1.5 py-2.5 rounded-lg text-white text-sm font-medium"
                        style={{ background: 'linear-gradient(90deg, #b3395a 0%, #862846 100%)' }}
                    >
                        <Printer className="w-4 h-4" /> Print Receipt
                    </button>
                </div>
            </div>
        </div>
    );
}
import AdminLayout from '@/layouts/admin-layout';
import { Head, router, useForm } from '@inertiajs/react';
import {
    AlertTriangle,
    Banknote,
    Calendar,
    Check,
    CheckCircle2,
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
    X,
    XCircle,
} from 'lucide-react';
import { FormEventHandler, useEffect, useState } from 'react';

interface TenantOption {
    tenant_id: number;
    name: string;
    room: string;
    address?: string | null;
}

interface Payment {
    payment_id: number;
    tenant_id: number;
    amount: string;
    late_fee?: string | null;
    due_date: string;
    payment_date: string | null;
    payment_method: string;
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

interface Props {
    payments: { data: Payment[]; total: number; links: { url: string | null; label: string; active: boolean }[] };
    tenants: TenantOption[];
    filters: { search?: string; status?: string; month?: string };
    currentMonth: string;
    summary: {
        total_collected: number;
        monthly_target: number;
        target_pct: number;
        pending_verification: number;
        pending_count: number;
        overdue_amount: number;
        overdue_count: number;
    };
    status?: string | null;
}

const statusStyle: Record<string, string> = {
    paid: 'bg-emerald-50 text-emerald-600',
    pending: 'bg-amber-50 text-amber-600',
    overdue: 'bg-rose-50 text-rose-600',
    rejected: 'bg-neutral-100 text-neutral-500',
};

const money = (n: number) => `₱${n.toLocaleString('en-PH', { minimumFractionDigits: 2 })}`;
const initials = (name: string) => name.split(' ').filter(Boolean).slice(0, 2).map((p) => p[0]).join('').toUpperCase();
const fmtDate = (d: string) => new Date(d).toLocaleDateString('en-US', { month: 'short', day: '2-digit', year: 'numeric' });

type ModalState =
    | { type: 'record' }
    | { type: 'remind'; payment: Payment }
    | { type: 'reject'; payment: Payment }
    | { type: 'verify'; payment: Payment }
    | { type: 'proof'; payment: Payment }
    | { type: 'edit'; payment: Payment }
    | { type: 'delete'; payment: Payment }
    | { type: 'receipt'; payment: Payment }
    | null;

export default function PaymentsIndex({ payments, tenants, filters, currentMonth, summary, status }: Props) {
    const [search, setSearch] = useState(filters.search ?? '');
    const [statusFilter, setStatusFilter] = useState(filters.status ?? 'all');
    const [month, setMonth] = useState(currentMonth);
    const [modal, setModal] = useState<ModalState>(null);

    const applyFilters = (s: string, st: string, m: string) => {
        router.get('/admin/payments', { search: s || undefined, status: st !== 'all' ? st : undefined, month: m }, {
            preserveState: true,
            replace: true,
        });
    };

    const monthLabel = new Date(`${month}-01`).toLocaleDateString('en-US', { month: 'long', year: 'numeric' });

    // Pick up tenant signatures / proofs automatically (every 10s while the tab is visible).
    useEffect(() => {
        const id = setInterval(() => {
            if (document.visibilityState === 'visible') {
                router.reload({ only: ['payments', 'summary'] });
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
                    <p className="text-xs text-white/60 uppercase tracking-wide mb-2">Residential Inventory</p>
                    <h1 className="text-2xl font-semibold mb-1">Payments Management</h1>
                    <p className="text-white/70 text-sm max-w-sm">
                        Track boarder rental collections, verify payment receipts, and reconcile accounts.
                    </p>
                </div>
                <button
                    onClick={() => setModal({ type: 'record' })}
                    className="flex items-center gap-1.5 px-4 py-2.5 rounded-lg bg-white text-[#7a2440] text-sm font-medium shrink-0"
                >
                    <Plus className="w-4 h-4" /> Record Manual Payment
                </button>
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
                    <p className="text-xs text-neutral-400 uppercase tracking-wide mb-1">Pending Verification</p>
                    <p className="text-2xl font-semibold text-neutral-900">{money(summary.pending_verification)}</p>
                    <span className="inline-block mt-2 text-xs px-2 py-1 rounded-full bg-amber-50 text-amber-600">
                        ● {summary.pending_count} transactions pending
                    </span>
                </div>
                <div className="bg-white rounded-xl border border-neutral-200 p-5">
                    <p className="text-xs text-neutral-400 uppercase tracking-wide mb-1">Overdue Accounts</p>
                    <p className="text-2xl font-semibold text-neutral-900">{money(summary.overdue_amount)}</p>
                    <span className="inline-block mt-2 text-xs px-2 py-1 rounded-full bg-rose-50 text-rose-600">
                        ● {summary.overdue_count} residents past due
                    </span>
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
                        placeholder="Search by resident or room..."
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
                    <option value="paid">Paid</option>
                    <option value="pending">Pending</option>
                    <option value="overdue">Overdue</option>
                    <option value="rejected">Rejected</option>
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
                <table className="w-full text-sm">
                    <thead>
                        <tr className="text-left text-xs text-neutral-400 uppercase tracking-wide bg-neutral-50">
                            <th className="px-5 py-3 font-medium">Residents</th>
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
                        {payments.data.map((p) => {
                            const lateFee = Number(p.late_fee ?? 0);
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
                                            </div>
                                        </div>
                                    </td>
                                    <td className="px-5 py-4 text-neutral-600">{p.tenant.room?.room_number ?? '—'}</td>
                                    <td className="px-5 py-4 text-neutral-900 font-medium">
                                        {money(Number(p.amount))}
                                        {lateFee > 0 && (
                                            <p className="text-[10px] font-normal text-amber-600">incl. {money(lateFee)} late fee</p>
                                        )}
                                    </td>
                                    <td className="px-5 py-4">
                                        <span className="text-xs px-2.5 py-1 rounded-md bg-neutral-100 text-neutral-700">
                                            {p.payment_method}
                                        </span>
                                    </td>
                                    <td className="px-5 py-4 text-neutral-600">{fmtDate(p.due_date)}</td>
                                    <td className="px-5 py-4">
                                        <span className={`text-xs px-2.5 py-1 rounded-full capitalize ${statusStyle[p.status]}`}>
                                            ● {p.status}
                                        </span>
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
                                            {p.status === 'pending' && (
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
                                            {p.status === 'overdue' && (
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
                        {payments.data.length === 0 && (
                            <tr>
                                <td colSpan={8} className="px-5 py-10 text-center text-neutral-400">
                                    No payment records for this period.
                                </td>
                            </tr>
                        )}
                    </tbody>
                </table>

                <div className="p-4 flex items-center justify-between border-t border-neutral-100">
                    <p className="text-xs text-neutral-400">
                        Showing {payments.data.length} of {payments.total} records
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

            {modal?.type === 'record' && <RecordModal tenants={tenants} onClose={() => setModal(null)} />}
            {modal?.type === 'remind' && <ReminderModal payment={modal.payment} onClose={() => setModal(null)} />}
            {modal?.type === 'reject' && <RejectModal payment={modal.payment} onClose={() => setModal(null)} />}
            {modal?.type === 'verify' && <VerifyModal payment={modal.payment} onClose={() => setModal(null)} />}
            {modal?.type === 'proof' && (
                <ProofModal
                    payment={modal.payment}
                    onClose={() => setModal(null)}
                    onReject={() => setModal({ type: 'reject', payment: modal.payment })}
                />
            )}
            {modal?.type === 'edit' && <EditModal payment={modal.payment} onClose={() => setModal(null)} />}
            {modal?.type === 'delete' && <DeleteModal payment={modal.payment} onClose={() => setModal(null)} />}
            {modal?.type === 'receipt' && (
                <ReceiptModal
                    payment={payments.data.find((x) => x.payment_id === modal.payment.payment_id) ?? modal.payment}
                    onClose={() => setModal(null)}
                />
            )}
        </AdminLayout>
    );
}

/* ---------------- Record Manual Payment (supports late / overdue) ---------------- */

function RecordModal({ tenants, onClose }: { tenants: TenantOption[]; onClose: () => void }) {
    const today = new Date().toISOString().slice(0, 10);
    const firstOfMonth = today.slice(0, 8) + '01';

    const { data, setData, post, processing, errors } = useForm({
        tenant_id: '',
        amount: '',
        due_date: firstOfMonth,
        payment_date: today,
        payment_method: 'Cash',
        late_fee: '',
        receipt: null as File | null,
        notes: '',
        address: '',
    });

    const selectedRoom = tenants.find((t) => String(t.tenant_id) === data.tenant_id)?.room ?? '';

    const daysLate =
        data.due_date && data.payment_date
            ? Math.max(
                  0,
                  Math.floor((new Date(data.payment_date).getTime() - new Date(data.due_date).getTime()) / 86400000),
              )
            : 0;
    const isLate = daysLate > 0;
    const total = (Number(data.amount) || 0) + (isLate ? Number(data.late_fee) || 0 : 0);

    const submit: FormEventHandler = (e) => {
        e.preventDefault();
        post('/admin/payments', {
            forceFormData: true,
            preserveScroll: true,
            onSuccess: () => onClose(),
        });
    };

    const input = 'w-full px-3 py-2 rounded-lg border border-neutral-300 text-sm focus:outline-none focus:ring-2 focus:ring-[#862846]';
    const label = 'block text-sm font-medium text-neutral-700 mb-1';
    const err = (msg?: string) => msg && <p className="text-rose-500 text-xs mt-1">{msg}</p>;

    return (
        <div className="fixed inset-0 bg-black/40 flex items-center justify-center p-4 z-50">
            <div className="bg-white rounded-2xl w-full max-w-lg p-6 max-h-[90vh] overflow-y-auto">
                <div className="flex items-center gap-2 text-xs text-rose-500 font-medium mb-1">
                    <span className="w-1.5 h-1.5 rounded-full bg-rose-500" /> FRONT DESK TRANSACTIONS
                </div>
                <h2 className="text-lg font-semibold text-neutral-900">Record Manual Payment</h2>
                <p className="text-sm text-neutral-500 mb-5">Use this for payments received in person, including late or overdue rent.</p>

                <form onSubmit={submit} className="space-y-4">
                    <div className="grid grid-cols-2 gap-3">
                        <div>
                            <label className={label}>Resident *</label>
                            <select
                                value={data.tenant_id}
                                onChange={(e) => {
                                    const t = tenants.find((x) => String(x.tenant_id) === e.target.value);
                                    setData({ ...data, tenant_id: e.target.value, address: t?.address ?? '' });
                                }}
                                className={input}
                            >
                                <option value="">Select resident</option>
                                {tenants.map((t) => (
                                    <option key={t.tenant_id} value={t.tenant_id}>
                                        {t.name} (Room {t.room})
                                    </option>
                                ))}
                            </select>
                            {err(errors.tenant_id)}
                        </div>
                        <div>
                            <label className={label}>Room</label>
                            <input value={selectedRoom} disabled className={`${input} bg-neutral-50 text-neutral-500`} />
                        </div>
                    </div>

                    <div>
                        <label className={label}>Address</label>
                        <input
                            value={data.address}
                            onChange={(e) => setData('address', e.target.value)}
                            placeholder="Auto-filled from the tenant record"
                            className={input}
                        />
                        {err(errors.address)}
                    </div>

                    <div className="grid grid-cols-2 gap-3">
                        <div>
                            <label className={label}>Amount (₱) *</label>
                            <input
                                type="number"
                                step="0.01"
                                value={data.amount}
                                onChange={(e) => setData('amount', e.target.value)}
                                className={input}
                            />
                            {err(errors.amount)}
                        </div>
                        <div>
                            <label className={label}>Payment Date *</label>
                            <input
                                type="date"
                                value={data.payment_date}
                                onChange={(e) => setData('payment_date', e.target.value)}
                                className={input}
                            />
                            {err(errors.payment_date)}
                        </div>
                    </div>

                    <div>
                        <label className={label}>Due Date *</label>
                        <input
                            type="date"
                            value={data.due_date}
                            onChange={(e) => setData('due_date', e.target.value)}
                            className={input}
                        />
                        {err(errors.due_date)}
                    </div>

                    {isLate && (
                        <div className="rounded-lg border border-amber-200 bg-amber-50 p-3 space-y-3">
                            <div className="flex items-center gap-2 text-sm font-medium text-amber-700">
                                <AlertTriangle className="w-4 h-4" />
                                Late payment — {daysLate} day{daysLate > 1 ? 's' : ''} past due
                            </div>
                            <div>
                                <label className={label}>Late Fee / Penalty (₱) (Optional)</label>
                                <input
                                    type="number"
                                    step="0.01"
                                    min="0"
                                    value={data.late_fee}
                                    onChange={(e) => setData('late_fee', e.target.value)}
                                    placeholder="0.00"
                                    className={input}
                                />
                                {err(errors.late_fee)}
                            </div>
                            <div className="flex justify-between text-sm pt-2 border-t border-amber-200">
                                <span className="text-amber-700">Total to collect</span>
                                <span className="font-semibold text-[#862846]">{money(total)}</span>
                            </div>
                        </div>
                    )}

                    <div>
                        <label className={label}>Payment Method *</label>
                        <div className="grid grid-cols-2 gap-3">
                            <button
                                type="button"
                                onClick={() => setData('payment_method', 'Cash')}
                                className={`flex items-center gap-2 px-3 py-2.5 rounded-lg border text-sm ${
                                    data.payment_method === 'Cash'
                                        ? 'border-[#862846] text-[#862846] bg-rose-50'
                                        : 'border-neutral-300 text-neutral-600'
                                }`}
                            >
                                <Banknote className="w-4 h-4" /> Cash
                            </button>
                            <button
                                type="button"
                                onClick={() => setData('payment_method', 'GCash')}
                                className={`flex items-center gap-2 px-3 py-2.5 rounded-lg border text-sm ${
                                    data.payment_method === 'GCash'
                                        ? 'border-[#862846] text-[#862846] bg-rose-50'
                                        : 'border-neutral-300 text-neutral-600'
                                }`}
                            >
                                <Smartphone className="w-4 h-4" /> GCash
                            </button>
                        </div>
                        {err(errors.payment_method)}
                    </div>

                    <div>
                        <label className={label}>Attach Receipt Photo (Optional)</label>
                        <label className="flex flex-col items-center justify-center gap-1 border border-dashed border-neutral-300 rounded-lg py-4 text-xs text-neutral-500 cursor-pointer hover:bg-neutral-50">
                            {data.receipt ? data.receipt.name : 'Click to upload receipt photo or drag & drop'}
                            <span className="text-[10px] text-neutral-400">JPG, PNG up to 5MB</span>
                            <input
                                type="file"
                                accept="image/*"
                                className="hidden"
                                onChange={(e) => setData('receipt', e.target.files?.[0] ?? null)}
                            />
                        </label>
                        {err(errors.receipt)}
                    </div>

                    <div>
                        <label className={label}>Notes (Optional)</label>
                        <input
                            value={data.notes}
                            onChange={(e) => setData('notes', e.target.value)}
                            placeholder="Paid in full for October rent at front desk"
                            className={input}
                        />
                    </div>

                    <div className="flex gap-3 pt-2">
                        <button type="button" onClick={onClose} className="flex-1 py-2.5 rounded-lg border border-neutral-300 text-sm text-neutral-600">
                            Cancel
                        </button>
                        <button
                            type="submit"
                            disabled={processing}
                            className="flex-1 flex items-center justify-center gap-1.5 py-2.5 rounded-lg text-white text-sm font-medium disabled:opacity-60"
                            style={{ background: 'linear-gradient(90deg, #b3395a 0%, #862846 100%)' }}
                        >
                            <CheckCircle2 className="w-4 h-4" />
                            {processing ? 'Saving...' : 'Save Payment'}
                        </button>
                    </div>
                    <p className={`text-xs flex items-center gap-1 ${isLate ? 'text-amber-600' : 'text-emerald-600'}`}>
                        <Check className="w-3 h-3" />
                        {isLate
                            ? 'This will be recorded as a late payment and marked Paid.'
                            : 'This payment will be marked as Paid immediately.'}
                    </p>
                </form>
            </div>
        </div>
    );
}

/* ---------------- Send Payment Reminder ---------------- */

function ReminderModal({ payment, onClose }: { payment: Payment; onClose: () => void }) {
    const [processing, setProcessing] = useState(false);

    const send = () => {
        router.post(`/admin/payments/${payment.payment_id}/remind`, {}, {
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
                        <p className="text-xs text-neutral-400 uppercase tracking-wide">DormEase Resident Communications</p>
                    </div>
                    <button onClick={onClose} className="text-neutral-400 hover:text-neutral-600">
                        <X className="w-4 h-4" />
                    </button>
                </div>

                <div className="rounded-lg border border-neutral-200 p-3 text-sm mb-4">
                    <div className="flex justify-between mb-1">
                        <span className="text-neutral-500">Resident: {payment.tenant.user.full_name}</span>
                        <span className="text-neutral-500">Room: {payment.tenant.room?.room_number ?? '—'}</span>
                    </div>
                    <div className="flex justify-between items-center mt-2">
                        <div>
                            <p className="text-xs text-neutral-400">OUTSTANDING DUES</p>
                            <p className="text-xl font-semibold text-[#862846]">{money(Number(payment.amount))}</p>
                        </div>
                        <span className="text-xs px-2 py-1 rounded-full bg-rose-50 text-rose-600">
                            ● Due {fmtDate(payment.due_date)}
                        </span>
                    </div>
                </div>

                <p className="text-sm font-medium text-neutral-700 mb-1">Reminder Message</p>
                <div className="rounded-lg bg-neutral-50 border border-neutral-200 p-3 text-sm text-neutral-600 mb-4">
                    Hi {payment.tenant.user.full_name.split(' ')[0]}, this is a friendly reminder that your rent of{' '}
                    {money(Number(payment.amount))} for Room {payment.tenant.room?.room_number ?? '—'} is now overdue. Please settle
                    on or before {fmtDate(payment.due_date)}, or upload your proof of payment through the app.
                </div>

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
                    The resident will be notified to resubmit a valid proof of payment. This does not delete the payment record.
                </div>

                <form onSubmit={submit}>
                    <label className="block text-sm font-medium text-neutral-700 mb-1">Reason (optional)</label>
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
                            disabled={processing}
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

/* ---------------- Confirm Payment Verification ---------------- */

function VerifyModal({ payment, onClose }: { payment: Payment; onClose: () => void }) {
    const [processing, setProcessing] = useState(false);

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
                    Confirm this payment of {money(Number(payment.amount))} from {payment.tenant.user.full_name} for Room{' '}
                    {payment.tenant.room?.room_number ?? '—'}?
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
                    This will mark the payment as Paid and update the resident's rent status.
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
                        <p className="text-xs text-neutral-400">Resident Portal</p>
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
                        <p className="text-xs text-neutral-400">Resident</p>
                        <p className="text-neutral-800">
                            {payment.tenant.user.full_name} — Room {payment.tenant.room?.room_number ?? '—'}
                        </p>
                    </div>
                    <div className="text-right">
                        <p className="text-xs text-neutral-400">Total Paid</p>
                        <p className="text-[#862846] font-semibold">{money(Number(payment.amount))}</p>
                    </div>
                    <div>
                        <p className="text-xs text-neutral-400">Due Date</p>
                        <p className="text-neutral-800">{fmtDate(payment.due_date)}</p>
                    </div>
                    <div className="text-right">
                        <p className="text-xs text-neutral-400">Status</p>
                        <span className={`text-xs px-2 py-0.5 rounded-full capitalize ${statusStyle[payment.status]}`}>
                            ● {payment.status}
                        </span>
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

/* ---------------- Edit Payment ---------------- */

function EditModal({ payment, onClose }: { payment: Payment; onClose: () => void }) {
    const { data, setData, put, processing, errors } = useForm({
        amount: payment.amount,
        payment_date: payment.payment_date?.slice(0, 10) ?? '',
        payment_method: payment.payment_method,
        status: payment.status,
        notes: payment.notes ?? '',
    });

    const submit: FormEventHandler = (e) => {
        e.preventDefault();
        put(`/admin/payments/${payment.payment_id}`, { preserveScroll: true, onSuccess: () => onClose() });
    };

    const input = 'w-full px-3 py-2 rounded-lg border border-neutral-300 text-sm focus:outline-none focus:ring-2 focus:ring-[#862846]';
    const label = 'block text-sm font-medium text-neutral-700 mb-1';
    const err = (msg?: string) => msg && <p className="text-rose-500 text-xs mt-1">{msg}</p>;

    return (
        <div className="fixed inset-0 bg-black/40 flex items-center justify-center p-4 z-50">
            <div className="bg-white rounded-2xl w-full max-w-lg p-6 max-h-[90vh] overflow-y-auto">
                <p className="text-xs text-rose-500 font-medium mb-1">PAYMENT DETAILS · ID #PAY-{payment.payment_id}</p>
                <h2 className="text-lg font-semibold text-neutral-900">Edit Payment Record</h2>
                <p className="text-sm text-neutral-500 mb-5">
                    Modify payment details for {payment.tenant.user.full_name} (Room {payment.tenant.room?.room_number ?? '—'}).
                </p>

                <div className="flex items-center gap-3 rounded-lg bg-neutral-50 border border-neutral-200 p-3 mb-4">
                    <div className="w-9 h-9 rounded-full bg-rose-100 text-[#862846] flex items-center justify-center text-xs font-semibold">
                        {initials(payment.tenant.user.full_name)}
                    </div>
                    <div>
                        <p className="text-sm font-medium text-neutral-900">{payment.tenant.user.full_name}</p>
                        <p className="text-xs text-neutral-400">Room {payment.tenant.room?.room_number ?? '—'}</p>
                    </div>
                </div>

                <form onSubmit={submit} className="space-y-4">
                    <div className="grid grid-cols-2 gap-3">
                        <div>
                            <label className={label}>Amount (₱)</label>
                            <input
                                type="number"
                                step="0.01"
                                value={data.amount}
                                onChange={(e) => setData('amount', e.target.value)}
                                className={input}
                            />
                            {err(errors.amount)}
                        </div>
                        <div>
                            <label className={label}>Payment Date</label>
                            <input
                                type="date"
                                value={data.payment_date}
                                onChange={(e) => setData('payment_date', e.target.value)}
                                className={input}
                            />
                            {err(errors.payment_date)}
                        </div>
                    </div>

                    <div>
                        <label className={label}>Payment Method</label>
                        <div className="grid grid-cols-2 gap-3">
                            <button
                                type="button"
                                onClick={() => setData('payment_method', 'GCash')}
                                className={`flex items-center gap-2 px-3 py-2.5 rounded-lg border text-sm ${
                                    data.payment_method === 'GCash' ? 'border-[#862846] text-[#862846] bg-rose-50' : 'border-neutral-300 text-neutral-600'
                                }`}
                            >
                                <Smartphone className="w-4 h-4" /> GCash
                            </button>
                            <button
                                type="button"
                                onClick={() => setData('payment_method', 'Cash')}
                                className={`flex items-center gap-2 px-3 py-2.5 rounded-lg border text-sm ${
                                    data.payment_method === 'Cash' ? 'border-[#862846] text-[#862846] bg-rose-50' : 'border-neutral-300 text-neutral-600'
                                }`}
                            >
                                <Banknote className="w-4 h-4" /> Cash Over-the-Counter
                            </button>
                        </div>
                    </div>

                    <div>
                        <label className={label}>Payment Status</label>
                        <select value={data.status} onChange={(e) => setData('status', e.target.value as Payment['status'])} className={input}>
                            <option value="pending">Pending</option>
                            <option value="paid">Paid — Settled & Verified</option>
                            <option value="overdue">Overdue</option>
                            <option value="rejected">Rejected</option>
                        </select>
                    </div>

                    <div>
                        <label className={label}>Internal Administration Notes</label>
                        <textarea
                            value={data.notes}
                            onChange={(e) => setData('notes', e.target.value)}
                            rows={2}
                            placeholder="Visible to staff only"
                            className={input}
                        />
                    </div>

                    <p className="text-xs text-neutral-400">Changes will update the payments ledger and resident billing history immediately.</p>

                    <div className="flex gap-3 pt-2">
                        <button type="button" onClick={onClose} className="flex-1 py-2.5 rounded-lg border border-neutral-300 text-sm text-neutral-600">
                            Cancel
                        </button>
                        <button
                            type="submit"
                            disabled={processing}
                            className="flex-1 py-2.5 rounded-lg text-white text-sm font-medium disabled:opacity-60"
                            style={{ background: 'linear-gradient(90deg, #b3395a 0%, #862846 100%)' }}
                        >
                            {processing ? 'Saving...' : 'Save Changes'}
                        </button>
                    </div>
                </form>
            </div>
        </div>
    );
}

/* ---------------- Delete Payment ---------------- */

const deleteReasons = ['Accidental duplicate entry', 'Incorrect amount recorded', 'Wrong resident selected', 'Other'];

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
    signatory: 'Rischiadel Quijom ',
};

// Your last paper receipt was No. 0580, so the first generated one is 0581.
const RECEIPT_OFFSET = 580;
const receiptNo = (id: number) => String(RECEIPT_OFFSET + id).padStart(4, '0');

function ReceiptModal({ payment, onClose }: { payment: Payment; onClose: () => void }) {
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
                            <span className={`${line} flex-1`}>
                                Rent of {forMonth}
                                {lateFee > 0 ? ` + late fee ${money(lateFee)}` : ''} ({payment.payment_method})
                            </span>
                        </div>
                        <div className="flex gap-2 items-center">
                            <span className="text-neutral-600 shrink-0">₱</span>
                            <span className={`${line} flex-1 text-base font-semibold`}>{amount}</span>
                        </div>
                    </div>

                    <div className="mt-8 flex items-end justify-between gap-4">
                        <div className="text-center w-40">
                            <div className="h-12 flex items-end justify-center">
                                {payment.tenant_signature && (
                                    <img src={payment.tenant_signature} alt="Tenant signature" className="max-h-12 object-contain" />
                                )}
                            </div>
                            <p className="border-t border-neutral-700 text-xs text-neutral-600 mt-0.5 pt-0.5">Tenant Signature</p>
                        </div>
                        <div className="text-center w-48">
                            <p className="border-b border-neutral-700 italic font-serif text-neutral-900 pb-0.5">{BUSINESS.signatory}</p>
                            <p className="text-xs text-neutral-600 mt-0.5">Authorized Signature</p>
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
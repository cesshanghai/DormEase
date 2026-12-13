import { Head, Link, router, useForm, usePage } from '@inertiajs/react';
import type { LucideIcon } from 'lucide-react';
import {
    AlertTriangle,
    Bell,
    Building2,
    CheckCheck,
    CheckCircle2,
    ChevronRight,
    Clock,
    Droplets,
    Eraser,
    Eye,
    FileText,
    Heart,
    History,
    KeyRound,
    LoaderCircle,
    LogOut,
    Megaphone,
    PenLine,
    Printer,
    Receipt,
    Settings,
    Sparkles,
    Upload,
    Wrench,
    X,
    Zap,
} from 'lucide-react';
import { FormEventHandler, ReactNode, useCallback, useEffect, useRef, useState } from 'react';

interface Announcement {
    id: number;
    title: string;
    body: string;
    date: string;
}

interface TenantPayment {
    payment_id: number;
    type?: 'rent' | 'electricity' | 'water' | string;
    description?: string | null;
    amount: string;
    /** Late fee that applies today (or the one saved at upload). Worked out by the server. */
    late_fee_due?: number;
    /** amount + late_fee_due: what the tenant should actually pay. */
    total_due?: number;
    /** Next date the late fee goes up, and the total late fee from that day. */
    next_fee?: { starts_on: string; fee: number } | null;
    status: 'pending' | 'paid' | 'overdue' | 'rejected';
    payment_method: string | null;
    due_date: string;
    payment_date: string | null;
    proof_image_url: string | null;
    tenant_signature: string | null;
    rejection_reason: string | null;
    reminder_message?: string | null;
    reminder_sent_at?: string | null;
}

interface MaintenanceUpdate {
    request_id: number;
    ticket: string;
    category: string | null;
    status: 'in_progress' | 'resolved' | string;
    assigned_to: string | null;
    created_at: string | null;
    resolved_at: string | null;
}

interface Props {
    room?: { number: string; bed: string; occupied: number; capacity: number } | null;
    rent?: { amount: number; status: 'pending' | 'review' | 'paid' } | null;
    payment?: TenantPayment | null;
    payments?: TenantPayment[];
    canUpload?: boolean;
    address?: string | null;
    announcements?: Announcement[];
    maintenanceUpdates?: MaintenanceUpdate[];
    authorizedSignature?: string | null;
    status?: string | null;
}

interface Shared {
    auth: { user: { full_name: string } };
    [key: string]: unknown;
}

type NoticeAction = 'upload' | 'view' | 'receipt' | 'sign' | 'announcements' | 'reports';

interface Notice {
    id: string;
    icon: LucideIcon;
    tone: string;
    title: string;
    body: string;
    time: string;
    action: NoticeAction;
}

const maroon = 'linear-gradient(135deg, #862846 0%, #5a1029 100%)';

const historyBadge = {
    paid: { text: 'PAID', cls: 'bg-emerald-50 text-emerald-600' },
    pending: { text: 'DUE', cls: 'bg-amber-50 text-amber-600' },
    overdue: { text: 'OVERDUE', cls: 'bg-rose-50 text-rose-600' },
    rejected: { text: 'REJECTED', cls: 'bg-rose-50 text-rose-600' },
} as const;

const fmtLong = (d: string) => new Date(d).toLocaleDateString('en-US', { month: 'long', day: '2-digit', year: 'numeric' });
const fmtShort = (d: string) => new Date(d).toLocaleDateString('en-US', { month: 'short', day: '2-digit', year: 'numeric' });
const peso = (n: number) => `₱${n.toLocaleString('en-PH', { minimumFractionDigits: 2 })}`;

/** What the tenant should pay for a bill: the bill plus any late fee that applies. */
const totalOf = (p: TenantPayment) => Number(p.total_due ?? p.amount);

/** Explains the late fee: what is owed now, and when it goes up (or starts). Same numbers as the admin page. */
function FeeNote({ p }: { p: TenantPayment }) {
    if (p.status === 'paid') return null;
    const fee = Number(p.late_fee_due ?? 0);
    const next = p.next_fee;
    if (fee <= 0 && !next) return null;

    return (
        <div className={`mt-2 rounded-lg px-3 py-2 text-[11px] ${fee > 0 ? 'bg-rose-50 text-rose-700' : 'bg-amber-50 text-amber-700'}`}>
            {fee > 0 && (
                <p>
                    {peso(Number(p.amount))} + {peso(fee)} late fee ={' '}
                    <span className="font-semibold">{peso(totalOf(p))}</span>
                    {!p.proof_image_url && ' ang kailangan mong bayaran ngayon.'}
                </p>
            )}
            {next && (
                <p className={fee > 0 ? 'mt-0.5' : ''}>
                    {fee > 0
                        ? `Madadagdagan pa ito simula ${fmtShort(next.starts_on)} (magiging ${peso(next.fee)} ang kabuuang late fee).`
                        : `May late fee na ${peso(next.fee)} simula ${fmtShort(next.starts_on)}. Magbayad bago nito para walang dagdag.`}
                </p>
            )}
        </div>
    );
}

function Modal({ title, onClose, children }: { title: string; onClose: () => void; children: ReactNode }) {
    return (
        <div className="fixed inset-0 z-50 flex items-end justify-center bg-black/40 p-0 md:items-center md:p-6">
            <div className="max-h-[92vh] w-full max-w-md overflow-y-auto rounded-t-2xl bg-white p-5 md:rounded-2xl">
                <div className="mb-4 flex items-center justify-between print:hidden">
                    <h2 className="text-base font-semibold text-neutral-900">{title}</h2>
                    <button onClick={onClose} aria-label="Close" className="text-neutral-500 hover:text-neutral-700">
                        <X className="h-5 w-5" />
                    </button>
                </div>
                {children}
            </div>
        </div>
    );
}

const Submit = ({ busy, disabled = false, children }: { busy: boolean; disabled?: boolean; children: ReactNode }) => (
    <button
        type="submit"
        disabled={busy || disabled}
        style={{ background: maroon }}
        className="flex w-full items-center justify-center gap-2 rounded-lg py-3 text-sm font-medium text-white disabled:opacity-50"
    >
        {busy && <LoaderCircle className="h-4 w-4 animate-spin" />}
        {children}
    </button>
);

/* ---------------- Header menus ---------------- */

const READ_KEY = 'dormease:tenant-read-notifications';

const loadRead = (): string[] => {
    try {
        return JSON.parse(localStorage.getItem(READ_KEY) ?? '[]');
    } catch {
        return [];
    }
};

const saveRead = (ids: string[]) => {
    try {
        localStorage.setItem(READ_KEY, JSON.stringify(ids.slice(-100)));
    } catch {
        // Storage can be blocked; read marks then last only until the page reloads.
    }
};

function useClickOutside(ref: React.RefObject<HTMLElement | null>, onOutside: () => void, active: boolean) {
    useEffect(() => {
        if (!active) return;
        const onDown = (e: MouseEvent) => {
            if (ref.current && !ref.current.contains(e.target as Node)) onOutside();
        };
        const onKey = (e: KeyboardEvent) => e.key === 'Escape' && onOutside();
        document.addEventListener('mousedown', onDown);
        document.addEventListener('keydown', onKey);
        return () => {
            document.removeEventListener('mousedown', onDown);
            document.removeEventListener('keydown', onKey);
        };
    }, [ref, onOutside, active]);
}

function NotificationMenu({ notices, onAction }: { notices: Notice[]; onAction: (a: NoticeAction) => void }) {
    const [open, setOpen] = useState(false);
    const [read, setRead] = useState<string[]>(loadRead);
    const ref = useRef<HTMLDivElement>(null);
    const close = useCallback(() => setOpen(false), []);
    useClickOutside(ref, close, open);

    const unread = notices.filter((n) => !read.includes(n.id)).length;

    const markRead = (id: string) =>
        setRead((prev) => {
            if (prev.includes(id)) return prev;
            const next = [...prev, id];
            saveRead(next);
            return next;
        });

    const markAll = () =>
        setRead((prev) => {
            const next = Array.from(new Set([...prev, ...notices.map((n) => n.id)]));
            saveRead(next);
            return next;
        });

    const openItem = (n: Notice) => {
        markRead(n.id);
        setOpen(false);
        onAction(n.action);
    };

    return (
        <div ref={ref} className="relative">
            <button
                type="button"
                aria-label="Notifications"
                onClick={() => setOpen((o) => !o)}
                className="relative flex h-8 w-8 items-center justify-center rounded-full bg-white text-neutral-500 hover:bg-neutral-100"
            >
                <Bell className="h-4 w-4" />
                {unread > 0 && (
                    <span className="absolute -right-1 -top-1 flex h-4 min-w-4 items-center justify-center rounded-full bg-rose-600 px-1 text-[9px] font-semibold text-white">
                        {unread > 9 ? '9+' : unread}
                    </span>
                )}
            </button>

            {open && (
                <div className="absolute right-0 top-10 z-50 w-80 max-w-[calc(100vw-2.5rem)] overflow-hidden rounded-xl border border-neutral-200 bg-white shadow-lg">
                    <div className="flex items-center justify-between border-b border-neutral-100 px-4 py-3">
                        <p className="text-sm font-semibold text-neutral-900">
                            Notifications
                            {unread > 0 && <span className="ml-2 text-xs font-normal text-neutral-400">{unread} new</span>}
                        </p>
                        {unread > 0 && (
                            <button onClick={markAll} className="flex items-center gap-1 text-xs font-medium text-[#862846] hover:underline">
                                <CheckCheck className="h-3.5 w-3.5" /> Mark all read
                            </button>
                        )}
                    </div>

                    <div className="max-h-96 overflow-y-auto">
                        {notices.length === 0 && <p className="px-4 py-8 text-center text-sm text-neutral-400">You are all caught up.</p>}
                        {notices.map((n) => {
                            const Icon = n.icon;
                            const isRead = read.includes(n.id);
                            return (
                                <button
                                    key={n.id}
                                    onClick={() => openItem(n)}
                                    className={`flex w-full items-start gap-3 border-b border-neutral-50 px-4 py-3 text-left hover:bg-neutral-50 ${
                                        isRead ? '' : 'bg-rose-50/40'
                                    }`}
                                >
                                    <span className={`mt-0.5 flex h-8 w-8 shrink-0 items-center justify-center rounded-lg ${n.tone}`}>
                                        <Icon className="h-4 w-4" />
                                    </span>
                                    <span className="min-w-0 flex-1">
                                        <span className={`block text-sm ${isRead ? 'text-neutral-600' : 'font-medium text-neutral-900'}`}>{n.title}</span>
                                        <span className="line-clamp-2 block text-xs text-neutral-500">{n.body}</span>
                                        <span className="mt-0.5 block text-[11px] text-neutral-400">{n.time}</span>
                                    </span>
                                    {!isRead && <span className="mt-2 h-2 w-2 shrink-0 rounded-full bg-[#862846]" />}
                                </button>
                            );
                        })}
                    </div>
                </div>
            )}
        </div>
    );
}

function AccountMenu({ fullName }: { fullName: string }) {
    const [open, setOpen] = useState(false);
    const ref = useRef<HTMLDivElement>(null);
    const close = useCallback(() => setOpen(false), []);
    useClickOutside(ref, close, open);

    const item = 'flex w-full items-center gap-2.5 rounded-lg px-3 py-2 text-sm text-neutral-700 hover:bg-neutral-100';

    return (
        <div ref={ref} className="relative">
            <button
                onClick={() => setOpen((o) => !o)}
                aria-label="Account menu"
                className="flex h-8 w-8 items-center justify-center rounded-full bg-[#862846] text-xs font-semibold text-white"
            >
                {fullName.charAt(0).toUpperCase()}
            </button>

            {open && (
                <div className="absolute right-0 top-10 z-50 w-52 rounded-xl border border-neutral-200 bg-white p-1 shadow-lg">
                    <div className="px-3 py-2">
                        <p className="truncate text-sm font-semibold text-neutral-900">{fullName}</p>
                        <p className="text-xs text-neutral-400">Tenant</p>
                    </div>
                    <div className="border-t border-neutral-100 py-1">
                        <Link href="/settings/profile" onClick={close} className={item}>
                            <Settings className="h-4 w-4 text-neutral-400" /> Account settings
                        </Link>
                        <Link href="/settings/password" onClick={close} className={item}>
                            <KeyRound className="h-4 w-4 text-neutral-400" /> Change password
                        </Link>
                    </div>
                    <div className="border-t border-neutral-100 pt-1">
                        <button onClick={() => router.post('/logout')} className={`${item} text-rose-600 hover:bg-rose-50`}>
                            <LogOut className="h-4 w-4" /> Log out
                        </button>
                    </div>
                </div>
            )}
        </div>
    );
}

export default function Dashboard({
    room = null,
    rent = null,
    payment = null,
    payments = [],
    canUpload = false,
    address = null,
    announcements = [],
    maintenanceUpdates = [],
    authorizedSignature = null,
    status = null,
}: Props) {
    const { auth } = usePage<Shared>().props;
    const fullName = auth?.user?.full_name ?? 'Tenant';
    const firstName = fullName.split(' ')[0];

    const [modal, setModal] = useState<'upload' | 'view' | 'receipt' | 'sign' | null>(null);
    const [showAll, setShowAll] = useState(false);
    const [showAllHistory, setShowAllHistory] = useState(false);
    const [activeId, setActiveId] = useState<number | null>(null);

    // The payment the open modal is about: a history row if one was picked, else the latest.
    const active = payments.find((p) => p.payment_id === activeId) ?? payment;

    // Electricity / water bills that are not paid yet (rent has its own card above).
    const utilityDue = payments.filter((p) => !!p.type && p.type !== 'rent' && p.status !== 'paid');

    const openFor = (p: TenantPayment | null, m: 'view' | 'receipt' | 'sign' | 'upload') => {
        setActiveId(p?.payment_id ?? null);
        setModal(m);
    };

    const openUpload = () => {
        setActiveId(null);
        setModal('upload');
    };

    const closeModal = () => {
        setModal(null);
        setActiveId(null);
    };

    // A rejected proof is cleared and the bill goes back to Due, with the admin's reason kept on it.
    const isRejected = (p: TenantPayment) =>
        p.status === 'rejected' || (p.status === 'pending' && !p.proof_image_url && !!p.rejection_reason);
    const isPastDue = (p: TenantPayment) => p.status === 'overdue' || new Date(p.due_date.slice(0, 10)) < new Date(new Date().toLocaleDateString('en-CA'));

    // Work out the bill status: Due / Awaiting verification / Overdue / Paid.
    const rentKey: 'pending' | 'review' | 'paid' | 'overdue' = payment
        ? payment.status === 'paid'
            ? 'paid'
            : payment.proof_image_url
              ? 'review'
              : isPastDue(payment)
                ? 'overdue'
                : 'pending'
        : (rent?.status ?? 'pending');

    const badges = {
        paid: { text: 'PAID', cls: 'bg-emerald-50 text-emerald-600' },
        review: { text: 'AWAITING VERIFICATION', cls: 'bg-sky-50 text-sky-600' },
        overdue: { text: 'OVERDUE', cls: 'bg-rose-50 text-rose-600' },
        pending: { text: 'DUE', cls: 'bg-amber-50 text-amber-600' },
    };
    const badge = badges[rentKey];
    // Bill plus any late fee: what the tenant should actually send through GCash.
    const amount = payment ? totalOf(payment) : (rent?.amount ?? 0);

    const shown = showAll ? announcements : announcements.slice(0, 3);
    const historyShown = showAllHistory ? payments : payments.slice(0, 5);

    // Notifications are built from what the tenant already sees: rent status and announcements.
    const notices: Notice[] = [];
    if (payment) {
        const amt = peso(totalOf(payment));
        const forMonth = new Date(payment.due_date).toLocaleDateString('en-US', { month: 'long', year: 'numeric' });
        const when = fmtShort(payment.payment_date ?? payment.due_date);

        if (payment.status === 'paid') {
            notices.push({
                id: `payment-${payment.payment_id}-paid`,
                icon: CheckCircle2,
                tone: 'bg-emerald-50 text-emerald-600',
                title: 'Payment confirmed',
                body: `Your rent of ${amt} for ${forMonth} is marked as paid.`,
                time: when,
                action: 'receipt',
            });
            if (!payment.tenant_signature) {
                notices.push({
                    id: `payment-${payment.payment_id}-sign`,
                    icon: PenLine,
                    tone: 'bg-amber-50 text-amber-600',
                    title: 'Sign your receipt',
                    body: 'Your signature is still missing from the official receipt.',
                    time: when,
                    action: 'sign',
                });
            }
        } else if (isRejected(payment)) {
            notices.push({
                id: `payment-${payment.payment_id}-rejected`,
                icon: AlertTriangle,
                tone: 'bg-rose-50 text-rose-600',
                title: 'Payment proof rejected',
                body: payment.rejection_reason ? `${payment.rejection_reason}. Please upload a clear photo again.` : 'Please upload a clear photo again.',
                time: fmtShort(payment.due_date),
                action: 'upload',
            });
        } else if (payment.status === 'overdue') {
            notices.push({
                id: `payment-${payment.payment_id}-overdue`,
                icon: AlertTriangle,
                tone: 'bg-rose-50 text-rose-600',
                title: 'Your rent is overdue',
                body: `${amt} was due ${fmtShort(payment.due_date)}. Upload your proof of payment.`,
                time: fmtShort(payment.due_date),
                action: 'upload',
            });
        } else if (payment.proof_image_url) {
            notices.push({
                id: `payment-${payment.payment_id}-review`,
                icon: Clock,
                tone: 'bg-sky-50 text-sky-600',
                title: 'Proof under review',
                body: 'The admin is checking your proof of payment.',
                time: fmtShort(payment.due_date),
                action: 'view',
            });
        } else {
            notices.push({
                id: `payment-${payment.payment_id}-due`,
                icon: Clock,
                tone: 'bg-amber-50 text-amber-600',
                title: 'Rent due',
                body: `${amt} is due ${fmtShort(payment.due_date)}.`,
                time: fmtShort(payment.due_date),
                action: 'upload',
            });
        }
    }
    // Payment reminders the admin sent. A new reminder gets a new id, so it shows as unread again.
    payments
        .filter((p) => p.reminder_message && p.reminder_sent_at && p.status !== 'paid' && !p.proof_image_url)
        .forEach((p) =>
            notices.unshift({
                id: `reminder-${p.payment_id}-${p.reminder_sent_at}`,
                icon: Bell,
                tone: 'bg-rose-50 text-rose-600',
                title: 'Payment reminder',
                body: p.reminder_message as string,
                time: fmtShort(p.reminder_sent_at as string),
                action: 'upload',
            }),
        );
    // Repair reports: staff started working on it / it was fixed. A status change gets a new id, so it shows as unread again.
    maintenanceUpdates.forEach((m) => {
        const what = `${m.category ?? 'Maintenance'} report ${m.ticket}`;
        if (m.status === 'resolved') {
            notices.unshift({
                id: `maintenance-${m.request_id}-resolved`,
                icon: CheckCircle2,
                tone: 'bg-emerald-50 text-emerald-600',
                title: 'Your report was fixed',
                body: `${what} has been resolved.`,
                time: fmtShort(m.resolved_at ?? m.created_at ?? new Date().toISOString()),
                action: 'reports',
            });
        } else if (m.status === 'in_progress') {
            notices.unshift({
                id: `maintenance-${m.request_id}-in_progress`,
                icon: Wrench,
                tone: 'bg-sky-50 text-sky-600',
                title: 'Work started on your report',
                body: m.assigned_to ? `${m.assigned_to} is working on ${what}.` : `Staff is working on ${what}.`,
                time: fmtShort(m.created_at ?? new Date().toISOString()),
                action: 'reports',
            });
        }
    });
    announcements.slice(0, 10).forEach((a) =>
        notices.push({
            id: `announcement-${a.id}`,
            icon: Megaphone,
            tone: 'bg-rose-50 text-rose-500',
            title: a.title,
            body: a.body,
            time: a.date,
            action: 'announcements',
        }),
    );

    const handleAction = (action: NoticeAction) => {
        if (action === 'announcements') {
            document.getElementById('announcements')?.scrollIntoView({ behavior: 'smooth', block: 'start' });
        } else if (action === 'reports') {
            router.visit('/tenant/report?tab=reports');
        } else if (action === 'upload') {
            openUpload();
        } else {
            openFor(payment, action);
        }
    };

    return (
        <div className="min-h-screen bg-neutral-50">
            <Head title="Dashboard" />

            {/* Top bar */}
            <header className="sticky top-0 z-40 border-b border-rose-100 bg-rose-50/90 backdrop-blur">
                <div className="mx-auto flex max-w-sm items-center justify-between px-5 py-3 md:max-w-2xl lg:max-w-6xl lg:px-8">
                    <div className="flex items-center gap-2.5">
                        <div className="flex h-8 w-8 items-center justify-center rounded-lg bg-[#862846] text-white">
                            <Building2 className="h-4 w-4" />
                        </div>
                        <div className="leading-tight">
                            <p className="text-sm font-semibold text-[#862846]">DormEase</p>
                            <p className="text-[10px] text-neutral-500">Tenant Dashboard</p>
                        </div>
                    </div>
                    <div className="flex items-center gap-2">
                        <NotificationMenu notices={notices} onAction={handleAction} />
                        <AccountMenu fullName={fullName} />
                    </div>
                </div>
            </header>

            <main className="mx-auto max-w-sm px-5 py-5 md:max-w-2xl lg:grid lg:max-w-6xl lg:grid-cols-5 lg:gap-6 lg:px-8 lg:py-8">
                <div className="space-y-4 lg:col-span-3">
                    {status && <div className="rounded-lg bg-emerald-50 px-4 py-2.5 text-sm text-emerald-700">{status}</div>}

                    {/* Banner */}
                    <section style={{ background: maroon }} className="rounded-2xl p-5 text-white shadow-md lg:p-7">
                        <div className="flex gap-2 text-[10px] font-medium">
                            <span className="rounded-full bg-white/20 px-2.5 py-1">TENANT PORTAL</span>
                            {room && <span className="rounded-full bg-white/20 px-2.5 py-1">ROOM {room.number}</span>}
                        </div>
                        <h1 className="mt-3 text-xl font-semibold lg:text-3xl">Welcome back, {firstName}</h1>
                        <p className="mt-1 text-xs text-rose-100">Ladies Residence</p>
                    </section>

                    {/* Report issue */}
                    <Link
                        href="/tenant/report"
                        className="flex w-full items-center justify-center gap-2 rounded-xl bg-rose-400 py-3.5 text-sm font-semibold text-white shadow-md hover:bg-rose-500 lg:w-auto lg:px-8"
                    >
                        <Wrench className="h-4 w-4" /> Report an Issue <Sparkles className="h-3.5 w-3.5" />
                    </Link>

                    {/* Room + rent */}
                    <div className="grid grid-cols-2 gap-3">
                        <section className="rounded-2xl border border-neutral-200 bg-white p-4">
                            <p className="text-[11px] text-neutral-500">Your Room</p>
                            <p className="mt-2 text-xl font-semibold text-neutral-900">{room ? `Room ${room.number}` : 'No room yet'}</p>
                            {room && (
                                <>
                                    <p className="mt-0.5 text-xs text-neutral-500">{room.bed} (Bed Spacer)</p>
                                    <p className="mt-3 inline-flex items-center gap-1.5 rounded-full bg-neutral-100 px-2.5 py-1 text-[11px] text-neutral-600">
                                        <span className="h-1.5 w-1.5 rounded-full bg-emerald-500" />
                                        Occupied ({room.occupied}/{room.capacity} Beds)
                                    </p>
                                </>
                            )}
                        </section>

                        <section className="rounded-2xl border border-neutral-200 bg-white p-4">
                            <div className="flex items-center justify-between">
                                <p className="text-[11px] text-neutral-500">Rent Status</p>
                                {(payment || rent) && (
                                    <span className={`rounded px-1.5 py-0.5 text-[9px] font-semibold ${badge.cls}`}>{badge.text}</span>
                                )}
                            </div>
                            <p className="mt-2 text-xl font-semibold text-neutral-900">₱{amount.toLocaleString()}</p>
                            <p className="text-xs text-neutral-500">
                                {payment && rentKey !== 'paid' ? `Due ${fmtShort(payment.due_date)}` : payment ? 'per bed space' : 'No bill yet'}
                            </p>

                            {payment && (payment.type ?? 'rent') === 'rent' && <FeeNote p={payment} />}

                            {canUpload && (
                                <button
                                    onClick={() => openUpload()}
                                    className="mt-3 flex w-full items-center justify-center gap-1.5 rounded-lg border border-rose-200 bg-rose-50 py-2 text-xs font-medium text-[#862846] hover:bg-rose-100"
                                >
                                    <Upload className="h-3.5 w-3.5" /> Upload Proof
                                </button>
                            )}
                            {rentKey === 'review' && (
                                <button
                                    onClick={() => openFor(payment, 'view')}
                                    className="mt-3 flex w-full items-center justify-center gap-1.5 rounded-lg border border-sky-200 bg-sky-50 py-2 text-xs font-medium text-sky-700 hover:bg-sky-100"
                                >
                                    <Eye className="h-3.5 w-3.5" /> View Proof
                                </button>
                            )}
                            {rentKey === 'paid' && (
                                <>
                                    <button
                                        onClick={() => openFor(payment, 'receipt')}
                                        className="mt-3 flex w-full items-center justify-center gap-1.5 rounded-lg border border-emerald-200 bg-emerald-50 py-2 text-xs font-medium text-emerald-700 hover:bg-emerald-100"
                                    >
                                        <Receipt className="h-3.5 w-3.5" /> View Receipt
                                    </button>
                                </>
                            )}
                        </section>
                    </div>

                    {/* Electricity / water bills */}
                    {utilityDue.length > 0 && (
                        <section className="rounded-2xl border border-neutral-200 bg-white p-4">
                            <div className="mb-3 flex items-center justify-between">
                                <h2 className="flex items-center gap-2 text-sm font-semibold text-neutral-900">
                                    <span className="flex h-7 w-7 items-center justify-center rounded-lg bg-rose-50 text-[#862846]">
                                        <Zap className="h-4 w-4" />
                                    </span>
                                    Utility Bills
                                    <span className="rounded-full bg-rose-50 px-2 py-0.5 text-[10px] font-semibold text-[#862846]">
                                        {utilityDue.length}
                                    </span>
                                </h2>
                                <p className="text-[11px] text-neutral-400">
                                    Total <span className="text-sm font-semibold text-neutral-900">{peso(utilityDue.reduce((n, u) => n + totalOf(u), 0))}</span>
                                </p>
                            </div>

                            <ul className="space-y-3">
                                {utilityDue.map((u) => {
                                    const inReview = !!u.proof_image_url;
                                    const late = isPastDue(u);
                                    const isWater = u.type === 'water';
                                    const badge = inReview
                                        ? { text: 'AWAITING VERIFICATION', cls: 'bg-sky-50 text-sky-600' }
                                        : late
                                          ? { text: 'OVERDUE', cls: 'bg-rose-50 text-rose-600' }
                                          : { text: 'DUE', cls: 'bg-amber-50 text-amber-600' };
                                    return (
                                        <li key={u.payment_id} className="rounded-xl border border-neutral-200 p-3.5">
                                            <div className="flex items-start gap-3">
                                                <span
                                                    className={`flex h-10 w-10 shrink-0 items-center justify-center rounded-xl ${
                                                        isWater ? 'bg-sky-50 text-sky-600' : 'bg-amber-50 text-amber-600'
                                                    }`}
                                                >
                                                    {isWater ? <Droplets className="h-5 w-5" /> : <Zap className="h-5 w-5" />}
                                                </span>
                                                <div className="min-w-0 flex-1">
                                                    <div className="flex items-start justify-between gap-2">
                                                        <p className="text-sm font-medium leading-snug text-neutral-900">
                                                            {u.description ?? (isWater ? 'Water bill' : 'Electricity bill')}
                                                        </p>
                                                        <p className="shrink-0 text-base font-semibold text-neutral-900">{peso(totalOf(u))}</p>
                                                    </div>
                                                    <div className="mt-1 flex items-center gap-2">
                                                        <span className={`rounded px-1.5 py-0.5 text-[9px] font-semibold ${badge.cls}`}>{badge.text}</span>
                                                        <span className="text-[11px] text-neutral-500">Due {fmtShort(u.due_date)}</span>
                                                    </div>
                                                </div>
                                            </div>

                                            {isRejected(u) && u.rejection_reason && (
                                                <p className="mt-2.5 rounded-lg bg-rose-50 px-3 py-2 text-[11px] text-rose-700">
                                                    Your last proof was rejected: {u.rejection_reason}
                                                </p>
                                            )}

                                            <FeeNote p={u} />

                                            {inReview ? (
                                                <button
                                                    onClick={() => openFor(u, 'view')}
                                                    className="mt-3 flex w-full items-center justify-center gap-1.5 rounded-lg border border-sky-200 bg-sky-50 py-2 text-xs font-medium text-sky-700 hover:bg-sky-100"
                                                >
                                                    <Eye className="h-3.5 w-3.5" /> View Proof
                                                </button>
                                            ) : (
                                                <button
                                                    onClick={() => openFor(u, 'upload')}
                                                    className="mt-3 flex w-full items-center justify-center gap-1.5 rounded-lg border border-rose-200 bg-rose-50 py-2 text-xs font-medium text-[#862846] hover:bg-rose-100"
                                                >
                                                    <Upload className="h-3.5 w-3.5" /> Upload Proof
                                                </button>
                                            )}
                                        </li>
                                    );
                                })}
                            </ul>
                        </section>
                    )}

                    {/* Payment proof + signature */}
                    {payment && (
                        <section className="rounded-2xl border border-neutral-200 bg-white p-4">
                            <div className="mb-3 flex items-center justify-between">
                                <h2 className="text-sm font-semibold text-neutral-900">Payment Proof &amp; Signature</h2>
                                <span className="text-[11px] text-neutral-400">Due {fmtShort(payment.due_date)}</span>
                            </div>

                            {isRejected(payment) && (
                                <div className="mb-3 rounded-lg border border-rose-100 bg-rose-50 px-3 py-2 text-xs text-rose-700">
                                    Your last proof was rejected{payment.rejection_reason ? `: ${payment.rejection_reason}` : '.'} Please upload a clear photo
                                    again.
                                </div>
                            )}

                            <div className="grid grid-cols-2 gap-3">
                                {/* Proof */}
                                <div>
                                    <p className="mb-1.5 text-[11px] uppercase tracking-wide text-neutral-400">Proof of payment</p>
                                    {payment.proof_image_url ? (
                                        <button
                                            onClick={() => openFor(payment, 'view')}
                                            className="block w-full overflow-hidden rounded-lg border border-neutral-200 bg-neutral-50"
                                        >
                                            <img src={payment.proof_image_url} alt="Proof of payment" className="h-24 w-full object-cover" />
                                        </button>
                                    ) : (
                                        <div className="flex h-24 flex-col items-center justify-center gap-1 rounded-lg border border-dashed border-neutral-300 text-xs text-neutral-400">
                                            <FileText className="h-4 w-4" />
                                            No proof yet
                                        </div>
                                    )}
                                </div>

                                {/* Signature */}
                                <div>
                                    <p className="mb-1.5 text-[11px] uppercase tracking-wide text-neutral-400">Your signature</p>
                                    {payment.tenant_signature ? (
                                        <div className="flex h-24 items-center justify-center rounded-lg border border-neutral-200 bg-neutral-50">
                                            <img src={payment.tenant_signature} alt="Your signature" className="max-h-20 object-contain" />
                                        </div>
                                    ) : (
                                        <button
                                            onClick={() => openFor(payment, 'sign')}
                                            className="flex h-24 w-full flex-col items-center justify-center gap-1 rounded-lg border border-dashed border-[#862846]/40 bg-rose-50 text-xs font-medium text-[#862846] hover:bg-rose-100"
                                        >
                                            <PenLine className="h-4 w-4" />
                                            Tap to sign
                                        </button>
                                    )}
                                </div>
                            </div>

                            <div className="mt-3 flex items-center justify-between text-xs text-neutral-500">
                                <span>
                                    {payment.payment_method} · {rentKey === 'review' ? 'Waiting for admin approval' : badge.text.toLowerCase()}
                                </span>
                                {payment.tenant_signature && (
                                    <button onClick={() => openFor(payment, 'sign')} className="font-medium text-[#862846] hover:underline">
                                        Re-sign
                                    </button>
                                )}
                            </div>
                        </section>
                    )}
                </div>

                {/* Announcements */}
                <aside className="mt-6 space-y-4 lg:col-span-2 lg:mt-0 lg:self-start">
                    <section
                        id="announcements"
                        className="scroll-mt-20 lg:rounded-2xl lg:border lg:border-neutral-200 lg:bg-white lg:p-5"
                    >
                        <div className="flex items-center justify-between">
                            <h2 className="flex items-center gap-1.5 text-base font-semibold text-neutral-900">
                                Announcements <span className="h-1.5 w-1.5 rounded-full bg-rose-500" />
                            </h2>
                            {announcements.length > 3 && (
                                <button onClick={() => setShowAll(!showAll)} className="flex items-center text-xs font-medium text-[#862846]">
                                    {showAll ? 'Show less' : 'View all'} <ChevronRight className="h-3.5 w-3.5" />
                                </button>
                            )}
                        </div>
                        <ul className="mt-3 divide-y divide-neutral-200">
                            {shown.length === 0 && <li className="py-6 text-center text-sm text-neutral-500">No announcements yet.</li>}
                            {shown.map((a) => (
                                <li key={a.id} className="flex gap-3 py-3">
                                    <div className="min-w-0 flex-1">
                                        <p className="text-sm font-semibold text-neutral-900">{a.title}</p>
                                        <p className="text-[11px] text-neutral-400">{a.date}</p>
                                        <p className="mt-1 text-xs text-neutral-600">{a.body}</p>
                                    </div>
                                    <Megaphone className="mt-0.5 h-4 w-4 shrink-0 text-rose-300" />
                                </li>
                            ))}
                        </ul>
                        <p className="mt-4 flex items-center justify-center gap-1.5 text-[11px] text-neutral-400">
                            <Heart className="h-3 w-3" /> Curated with care for your peaceful stay
                        </p>
                    </section>

                    {/* Payment history */}
                    {payments.length > 0 && (
                        <section className="rounded-2xl border border-neutral-200 bg-white p-4">
                            <div className="mb-1 flex items-center justify-between">
                                <h2 className="flex items-center gap-1.5 text-sm font-semibold text-neutral-900">
                                    <History className="h-4 w-4 text-[#862846]" /> Payment History
                                </h2>
                                {payments.length > 5 && (
                                    <button
                                        onClick={() => setShowAllHistory(!showAllHistory)}
                                        className="flex items-center text-xs font-medium text-[#862846]"
                                    >
                                        {showAllHistory ? 'Show less' : 'View all'} <ChevronRight className="h-3.5 w-3.5" />
                                    </button>
                                )}
                            </div>

                            <ul className="divide-y divide-neutral-100 lg:max-h-[26rem] lg:overflow-y-auto">
                                {historyShown.map((p) => {
                                    const inReview = p.status === 'pending' && !!p.proof_image_url;
                                    const b = inReview ? { text: 'AWAITING VERIFICATION', cls: 'bg-sky-50 text-sky-600' } : historyBadge[p.status];
                                    const month = new Date(p.due_date).toLocaleDateString('en-US', { month: 'long', year: 'numeric' });
                                    const isUtility = !!p.type && p.type !== 'rent';
                                    const title = isUtility ? (p.description ?? `${p.type === 'water' ? 'Water' : 'Electricity'} bill`) : month;
                                    const fee = Number(p.late_fee_due ?? 0);
                                    return (
                                        <li key={p.payment_id} className="flex items-center gap-3 py-3">
                                            <div className="min-w-0 flex-1">
                                                <div className="flex items-center gap-2">
                                                    <p className="truncate text-sm font-medium text-neutral-900">{title}</p>
                                                    <span className={`rounded px-1.5 py-0.5 text-[9px] font-semibold ${b.cls}`}>{b.text}</span>
                                                </div>
                                                <p className="text-[11px] text-neutral-400">
                                                    {p.payment_method} ·{' '}
                                                    {p.status === 'paid' && p.payment_date
                                                        ? `Paid ${fmtShort(p.payment_date)}`
                                                        : `Due ${fmtShort(p.due_date)}`}
                                                </p>
                                                {isRejected(p) && p.rejection_reason && (
                                                    <p className="mt-0.5 text-[11px] text-rose-600">{p.rejection_reason}</p>
                                                )}
                                            </div>

                                            <div className="text-right">
                                                <p className="text-sm font-semibold text-neutral-900">{peso(totalOf(p))}</p>
                                                {fee > 0 && p.status !== 'paid' && (
                                                    <p className="text-[10px] text-rose-600">incl. {peso(fee)} late fee</p>
                                                )}
                                                {p.status === 'paid' && (
                                                    <button
                                                        onClick={() => openFor(p, 'receipt')}
                                                        className="mt-0.5 inline-flex items-center gap-1 text-[11px] font-medium text-emerald-700 hover:underline"
                                                    >
                                                        <Receipt className="h-3 w-3" /> Receipt
                                                    </button>
                                                )}
                                                {inReview && (
                                                    <button
                                                        onClick={() => openFor(p, 'view')}
                                                        className="mt-0.5 inline-flex items-center gap-1 text-[11px] font-medium text-sky-700 hover:underline"
                                                    >
                                                        <Eye className="h-3 w-3" /> Proof
                                                    </button>
                                                )}
                                            </div>
                                        </li>
                                    );
                                })}
                            </ul>
                        </section>
                    )}
                </aside>
            </main>

            {modal === 'upload' && <UploadModal address={address} bill={active ?? null} onClose={closeModal} />}

            {modal === 'view' && active?.proof_image_url && (
                <Modal title="Your Proof of Payment" onClose={closeModal}>
                    <img
                        src={active.proof_image_url}
                        alt="Proof of payment"
                        className="max-h-80 w-full rounded-lg border border-neutral-200 bg-neutral-50 object-contain"
                    />
                    <p className="mt-3 text-xs text-neutral-500">
                        {active.payment_method} · {peso(totalOf(active))} · Due {fmtShort(active.due_date)}
                    </p>
                    <button onClick={closeModal} className="mt-4 w-full rounded-lg border border-neutral-300 py-2.5 text-sm text-neutral-600">
                        Close
                    </button>
                </Modal>
            )}

            {modal === 'sign' && active && <SignModal payment={active} onClose={closeModal} />}

            {modal === 'receipt' && active && (
                <ReceiptModal
                    payment={active}
                    fullName={fullName}
                    address={address}
                    signature={authorizedSignature}
                    onClose={closeModal}
                    onSign={() => setModal('sign')}
                />
            )}
        </div>
    );
}

/* ---------------- Upload Proof (with amount + signature) ---------------- */

function UploadModal({ address, bill, onClose }: { address: string | null; bill: TenantPayment | null; onClose: () => void }) {
    const form = useForm<{ proof: File | null; signature: string; address: string; payment_id: number | null }>({
        proof: null,
        signature: '',
        address: address ?? '',
        payment_id: bill?.payment_id ?? null,
    });
    const billLabel = bill
        ? bill.type && bill.type !== 'rent'
            ? (bill.description ?? (bill.type === 'water' ? 'Water bill' : 'Electricity bill'))
            : `Rent · ${new Date(bill.due_date).toLocaleDateString('en-US', { month: 'long', year: 'numeric' })}`
        : null;

    const send: FormEventHandler = (e) => {
        e.preventDefault();
        form.post('/tenant/payments/proof', {
            forceFormData: true,
            preserveScroll: true,
            onSuccess: () => onClose(),
            // The page may be out of date (bill changed since it loaded): pull the latest bill data
            // so the screen matches the server, and keep the modal open to show the error.
            onError: () =>
                router.reload({
                    only: ['rent', 'payment', 'payments', 'canUpload'],
                }),
        });
    };

    return (
        <Modal title="Upload Proof of Payment" onClose={onClose}>
            <form onSubmit={send} className="space-y-4">
                {bill && billLabel && (
                    <div className="flex items-center justify-between rounded-lg bg-neutral-50 px-3 py-2 text-xs">
                        <span className="font-medium text-neutral-800">{billLabel}</span>
                        <span className="font-semibold text-[#862846]">{peso(totalOf(bill))}</span>
                    </div>
                )}
                {bill && <FeeNote p={bill} />}
                <div>
                    <label className="mb-1 block text-xs font-medium text-neutral-700">Proof photo</label>
                    <input
                        required
                        type="file"
                        accept="image/*"
                        onChange={(e) => form.setData('proof', e.target.files?.[0] ?? null)}
                        className="text-xs"
                    />
                </div>

                <div>
                    <label className="mb-1 block text-xs font-medium text-neutral-700">Address</label>
                    <input
                        value={form.data.address}
                        onChange={(e) => form.setData('address', e.target.value)}
                        placeholder="Your home address"
                        className="w-full rounded-lg border border-neutral-300 px-3 py-2 text-sm focus:outline-none focus:ring-2 focus:ring-[#862846]"
                    />
                </div>

                <div>
                    <label className="mb-1 block text-xs font-medium text-neutral-700">Your signature *</label>
                    <SignaturePad onChange={(v) => form.setData('signature', v)} />
                </div>

                {Object.values(form.errors).map((m) => (
                    <p key={m} className="text-xs text-rose-500">
                        {m}
                    </p>
                ))}
                <Submit busy={form.processing} disabled={!form.data.signature}>
                    Send proof
                </Submit>
                {!form.data.signature && <p className="text-center text-[11px] text-neutral-400">Please sign above before sending.</p>}
            </form>
        </Modal>
    );
}

/* ---------------- Sign (or re-sign) ---------------- */

function SignModal({ payment, onClose }: { payment: TenantPayment; onClose: () => void }) {
    const form = useForm<{ signature: string }>({ signature: '' });

    const save: FormEventHandler = (e) => {
        e.preventDefault();
        form.post(`/tenant/payments/${payment.payment_id}/sign`, {
            preserveScroll: true,
            onSuccess: () => onClose(),
        });
    };

    return (
        <Modal title="Sign Your Payment" onClose={onClose}>
            <form onSubmit={save} className="space-y-4">
                <p className="text-xs text-neutral-500">
                    Sign in the box below. Your signature appears on the official receipt for {peso(totalOf(payment))}.
                </p>
                <SignaturePad onChange={(v) => form.setData('signature', v)} />
                {Object.values(form.errors).map((m) => (
                    <p key={m} className="text-xs text-rose-500">
                        {m}
                    </p>
                ))}
                <Submit busy={form.processing} disabled={!form.data.signature}>
                    Save signature
                </Submit>
            </form>
        </Modal>
    );
}

/* ---------------- Official Receipt (read-only for tenant) ---------------- */

const BUSINESS = {
    name: 'C. NARCISO BUILDING',
    address: 'San Vicente, Urdaneta City, Pangasinan',
    owner: 'CONCHITA C. NARCISO - Prop.',
    tin: '297-740-608-000',
    // Printed name under the authorized signature (the signature itself is set by the admin in Settings).
    signatory: 'Rischiadel Quijom',
};

// Keep this the same as the admin page so the receipt numbers match.
const RECEIPT_OFFSET = 580;
const receiptNo = (id: number) => String(RECEIPT_OFFSET + id).padStart(4, '0');

function ReceiptModal({
    payment,
    fullName,
    address,
    signature,
    onClose,
    onSign,
}: {
    payment: TenantPayment;
    fullName: string;
    address: string | null;
    signature: string | null;
    onClose: () => void;
    onSign: () => void;
}) {
    const date = fmtLong(payment.payment_date ?? payment.due_date);
    const forMonth = new Date(payment.due_date).toLocaleDateString('en-US', { month: 'short', year: 'numeric' });
    const amount = Number(payment.amount).toLocaleString('en-PH', { minimumFractionDigits: 2 });
    const line = 'border-b border-dotted border-neutral-500 px-1 font-medium text-neutral-900';

    return (
        <Modal title="Official Receipt" onClose={onClose}>
            <style>{`
                @media print {
                    body * { visibility: hidden; }
                    #receipt-print, #receipt-print * { visibility: visible; }
                    #receipt-print { position: fixed; left: 0; top: 0; width: 100%; border: 1px solid #000; }
                }
            `}</style>

            <div id="receipt-print" className="rounded-lg border border-neutral-300 bg-white p-4 text-sm">
                <div className="mb-3 text-center leading-tight">
                    <p className="font-black tracking-wide text-neutral-900">{BUSINESS.name}</p>
                    <p className="text-xs text-neutral-700">{BUSINESS.address}</p>
                    <p className="text-xs font-semibold text-neutral-800">{BUSINESS.owner}</p>
                    <p className="text-xs text-neutral-700">Non VAT Reg. TIN: {BUSINESS.tin}</p>
                </div>

                <div className="mb-3 flex items-end justify-between">
                    <p className="font-black text-neutral-900">OFFICIAL RECEIPT</p>
                    <p className="text-sm">
                        No. <span className="font-semibold tracking-wider text-red-600">{receiptNo(payment.payment_id)}</span>
                    </p>
                </div>

                <div className="space-y-2.5">
                    <div className="flex gap-2">
                        <span className="shrink-0 text-neutral-600">Date</span>
                        <span className={`${line} flex-1`}>{date}</span>
                    </div>
                    <div className="flex gap-2">
                        <span className="shrink-0 text-neutral-600">Received from</span>
                        <span className={`${line} flex-1`}>{fullName}</span>
                    </div>
                    <div className="flex gap-2">
                        <span className="shrink-0 text-neutral-600">Address</span>
                        <span className={`${line} flex-1`}>{address ?? '\u00A0'}</span>
                    </div>
                    <div className="flex gap-2">
                        <span className="shrink-0 text-neutral-600">the amount of Pesos</span>
                        <span className={`${line} flex-1`}>{amount}</span>
                    </div>
                    <div className="flex gap-2">
                        <span className="shrink-0 text-neutral-600">in partial/full payment of</span>
                        <span className={`${line} flex-1`}>Rent of {forMonth}</span>
                    </div>
                    {/* Second line under "in partial/full payment of", like the paper receipt */}
                    <div className="flex gap-2">
                        <span className={`${line} min-h-6 flex-1`}>{payment.payment_method}</span>
                    </div>
                    <div className="flex items-center gap-2">
                        <span className="shrink-0 text-neutral-600">₱</span>
                        <span className={`${line} flex-1 text-base font-semibold`}>{amount}</span>
                    </div>
                </div>

                {/* Printer / BIR authority footer, as printed at the bottom of the paper receipt */}
                <div className="mt-4 border-t border-dotted border-neutral-400 pt-1.5 text-[9px] leading-tight text-neutral-500">
                    <p>ORAZA PRINTING PRESS, Urdaneta City</p>
                    <p>BIR Auth. No. OCN 4AU0000701327 9-01-10</p>
                    <p>25 Bkts. (50x2) SN: 0001-1250</p>
                </div>

                <div className="mt-7 flex items-end justify-between gap-3">
                    <div className="w-36 text-center">
                        <div className="flex h-12 items-end justify-center">
                            {payment.tenant_signature && (
                                <img src={payment.tenant_signature} alt="Tenant signature" className="max-h-12 object-contain" />
                            )}
                        </div>
                        <p className="mt-0.5 border-t border-neutral-700 pt-0.5 text-xs text-neutral-600">Tenant Signature</p>
                    </div>
                    <div className="w-40 text-center">
                        <div className="flex h-12 items-end justify-center">
                            {signature && <img src={signature} alt="Authorized signature" className="max-h-12 object-contain" />}
                        </div>
                        <p className="mt-0.5 border-t border-neutral-700 pt-0.5 text-xs font-semibold uppercase text-neutral-900">
                            {BUSINESS.signatory}
                        </p>
                        <p className="text-xs text-neutral-600">Authorized Signature</p>
                    </div>
                </div>
            </div>

            <div className="mt-4 flex gap-3 print:hidden">
                {!payment.tenant_signature ? (
                    <button
                        onClick={onSign}
                        className="flex flex-1 items-center justify-center gap-1.5 rounded-lg border border-[#862846]/40 bg-rose-50 py-2.5 text-sm font-medium text-[#862846]"
                    >
                        <PenLine className="h-4 w-4" /> Sign
                    </button>
                ) : (
                    <button onClick={onClose} className="flex-1 rounded-lg border border-neutral-300 py-2.5 text-sm text-neutral-600">
                        Close
                    </button>
                )}
                <button
                    onClick={() => window.print()}
                    style={{ background: maroon }}
                    className="flex flex-1 items-center justify-center gap-1.5 rounded-lg py-2.5 text-sm font-medium text-white"
                >
                    <Printer className="h-4 w-4" /> Print
                </button>
            </div>
        </Modal>
    );
}

/* ---------------- Signature Pad ---------------- */

function SignaturePad({ onChange }: { onChange: (dataUrl: string) => void }) {
    const canvasRef = useRef<HTMLCanvasElement>(null);
    const drawing = useRef(false);
    const [empty, setEmpty] = useState(true);

    useEffect(() => {
        const ctx = canvasRef.current?.getContext('2d');
        if (!ctx) return;
        ctx.lineWidth = 2.5;
        ctx.lineCap = 'round';
        ctx.lineJoin = 'round';
        ctx.strokeStyle = '#111111';
    }, []);

    const point = (e: React.PointerEvent<HTMLCanvasElement>) => {
        const c = canvasRef.current!;
        const r = c.getBoundingClientRect();
        return { x: (e.clientX - r.left) * (c.width / r.width), y: (e.clientY - r.top) * (c.height / r.height) };
    };

    const start = (e: React.PointerEvent<HTMLCanvasElement>) => {
        const ctx = canvasRef.current!.getContext('2d')!;
        const { x, y } = point(e);
        ctx.beginPath();
        ctx.moveTo(x, y);
        ctx.lineTo(x + 0.1, y + 0.1);
        ctx.stroke();
        drawing.current = true;
        canvasRef.current!.setPointerCapture(e.pointerId);
    };

    const move = (e: React.PointerEvent<HTMLCanvasElement>) => {
        if (!drawing.current) return;
        const ctx = canvasRef.current!.getContext('2d')!;
        const { x, y } = point(e);
        ctx.lineTo(x, y);
        ctx.stroke();
    };

    const end = () => {
        if (!drawing.current) return;
        drawing.current = false;
        setEmpty(false);
        onChange(canvasRef.current!.toDataURL('image/png'));
    };

    const clear = () => {
        const c = canvasRef.current!;
        c.getContext('2d')!.clearRect(0, 0, c.width, c.height);
        setEmpty(true);
        onChange('');
    };

    return (
        <div>
            <div className="relative rounded-lg border border-dashed border-neutral-300 bg-neutral-50">
                <canvas
                    ref={canvasRef}
                    width={480}
                    height={160}
                    onPointerDown={start}
                    onPointerMove={move}
                    onPointerUp={end}
                    onPointerLeave={end}
                    className="h-[160px] w-full cursor-crosshair touch-none"
                />
                {empty && (
                    <span className="pointer-events-none absolute inset-0 flex items-center justify-center text-xs text-neutral-400">
                        Sign here with your finger or mouse
                    </span>
                )}
            </div>
            <button type="button" onClick={clear} className="mt-1.5 flex items-center gap-1 text-xs text-neutral-500 hover:text-[#862846]">
                <Eraser className="h-3 w-3" /> Clear signature
            </button>
        </div>
    );
}
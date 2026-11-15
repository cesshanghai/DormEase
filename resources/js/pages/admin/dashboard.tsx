import AdminLayout from '@/layouts/admin-layout';
import { Head, Link } from '@inertiajs/react';
import {
    ArrowRight,
    CheckCircle2,
    ClipboardCheck,
    Clock,
    CreditCard,
    DoorOpen,
    History,
    ReceiptText,
    Users,
    Wrench,
} from 'lucide-react';
import { useEffect, useState } from 'react';

interface DashboardProps {
    stats: {
        rooms_occupied: number;
        rooms_total: number;
        beds_occupied: number;
        beds_total: number;
        pending_payments_count: number;
        pending_payments_amount: number;
        open_maintenance: number;
        urgent_maintenance: number;
        active_tenants: number;
    };
    billing: {
        target: number;
        paid: number;
        awaiting: number;
        due: number;
        overdue: number;
    };
}

interface ActivityItem {
    id: string;
    type: 'payment' | 'proof' | 'maintenance' | 'checkin';
    title: string;
    body: string;
    badge: string;
    time: string | null;
}

function peso(n: number) {
    return `₱${n.toLocaleString('en-PH', { maximumFractionDigits: 0 })}`;
}

const timeAgo = (iso: string | null) => {
    if (!iso) return '';
    const seconds = Math.max(0, (Date.now() - new Date(iso).getTime()) / 1000);
    if (seconds < 60) return 'Just now';
    if (seconds < 3600) return `${Math.floor(seconds / 60)} mins ago`;
    if (seconds < 86400) return `${Math.floor(seconds / 3600)} hours ago`;
    if (seconds < 86400 * 30) return `${Math.floor(seconds / 86400)} days ago`;
    return new Date(iso).toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: 'numeric' });
};

const activityStyle = {
    payment: { icon: CheckCircle2, tone: 'bg-emerald-50 text-emerald-600', badge: 'bg-emerald-50 text-emerald-600' },
    proof: { icon: Clock, tone: 'bg-amber-50 text-amber-600', badge: 'bg-amber-50 text-amber-600' },
    maintenance: { icon: Wrench, tone: 'bg-rose-50 text-rose-600', badge: 'bg-rose-50 text-rose-600' },
    checkin: { icon: DoorOpen, tone: 'bg-sky-50 text-sky-600', badge: 'bg-sky-50 text-sky-600' },
};

export default function AdminDashboard({ stats, billing }: DashboardProps) {
    const pct = (n: number) => (billing.target > 0 ? Math.round((n / billing.target) * 100) : 0);

    return (
        <AdminLayout breadcrumb="Overview">
            <Head title="Admin Dashboard" />

            {/* Hero */}
            <div
                className="rounded-2xl p-8 text-white mb-6 flex items-center justify-between gap-6"
                style={{ background: 'linear-gradient(120deg, #4a1226 0%, #862846 100%)' }}
            >
                <div>
                    <div className="flex items-center gap-3 text-xs mb-4">
                        <span className="px-3 py-1 rounded-full bg-white/15">Admin Portal</span>
                        <span className="px-3 py-1 rounded-full bg-white/15 flex items-center gap-1.5">
                            <span className="w-1.5 h-1.5 rounded-full bg-emerald-400" />
                            System Online
                        </span>
                    </div>
                    <h1 className="text-3xl font-semibold mb-2">Admin Dashboard</h1>
                    <p className="text-white/70 max-w-md mb-6">
                        Overview of room occupancy, collections, and tenant maintenance requests.
                    </p>
                    <div className="flex flex-wrap gap-3">
                        <Link
                            href="/admin/tenants"
                            className="px-4 py-2 rounded-lg bg-white text-[#7a2440] text-sm font-medium"
                        >
                            Manage Tenants →
                        </Link>
                        <button
                            type="button"
                            onClick={() => document.getElementById('activity')?.scrollIntoView({ behavior: 'smooth', block: 'start' })}
                            className="px-4 py-2 rounded-lg bg-white/15 text-white text-sm font-medium flex items-center gap-1.5 hover:bg-white/25"
                        >
                            <History className="w-4 h-4" /> View Activity
                        </button>
                    </div>
                </div>

                <div className="hidden md:flex shrink-0 w-40 h-40 rounded-full bg-white/10 items-center justify-center">
                    <div className="w-24 h-24 rounded-2xl bg-white/90 text-[#862846] flex items-center justify-center shadow-lg">
                        <ClipboardCheck className="w-10 h-10" />
                    </div>
                </div>
            </div>

            {/* Stat cards */}
            <div className="grid grid-cols-1 md:grid-cols-4 gap-4 mb-6">
                <StatCard
                    icon={<Users className="w-4 h-4" />}
                    label="Rooms Occupied"
                    value={`${stats.rooms_occupied} / ${stats.rooms_total}`}
                    sub={`${stats.rooms_total - stats.rooms_occupied} suites currently open`}
                    tone="emerald"
                    badge={stats.rooms_total > 0 ? `${Math.round((stats.rooms_occupied / stats.rooms_total) * 100)}% Occupied` : undefined}
                />
                <StatCard
                    icon={<ReceiptText className="w-4 h-4" />}
                    label="Pending Payments"
                    value={String(stats.pending_payments_count)}
                    sub={`${peso(stats.pending_payments_amount)} pending collection`}
                    tone="amber"
                    badge="Action Req."
                />
                <StatCard
                    icon={<Wrench className="w-4 h-4" />}
                    label="Open Maintenance Tickets"
                    value={String(stats.open_maintenance)}
                    sub={`${stats.urgent_maintenance} pending, ${stats.open_maintenance - stats.urgent_maintenance} in progress`}
                    tone="rose"
                    badge={stats.urgent_maintenance > 0 ? `${stats.urgent_maintenance} Urgent` : undefined}
                />
                <StatCard
                    icon={<CreditCard className="w-4 h-4" />}
                    label="Active Tenants"
                    value={String(stats.active_tenants)}
                    sub={`Across ${stats.rooms_occupied} occupied rooms`}
                    tone="neutral"
                    badge="Total"
                />
            </div>

            {/* Billing overview */}
            <div className="bg-white rounded-2xl border border-neutral-200 p-6 mb-6">
                <div className="flex items-center justify-between mb-1">
                    <div>
                        <p className="text-xs text-neutral-400 uppercase tracking-wide mb-1">Payment Overview</p>
                        <h2 className="text-lg font-semibold text-neutral-900">Monthly Rental Collections</h2>
                    </div>
                    <Link href="/admin/payments" className="text-sm text-[#862846] flex items-center gap-1">
                        Full Report <ArrowRight className="w-3.5 h-3.5" />
                    </Link>
                </div>
                <p className="text-sm text-neutral-500 mb-5">Tracking for current billing cycle</p>

                <div className="flex items-center justify-between text-sm mb-2">
                    <span className="text-neutral-600">Total Billable Target: {peso(billing.target)}</span>
                    <span className="text-emerald-600 font-medium">
                        {pct(billing.paid)}% On-Track / Settled
                    </span>
                </div>

                <div className="w-full h-2.5 rounded-full bg-neutral-100 overflow-hidden flex mb-6">
                    <div className="bg-emerald-500 h-full" style={{ width: `${pct(billing.paid)}%` }} />
                    <div className="bg-sky-400 h-full" style={{ width: `${pct(billing.awaiting)}%` }} />
                    <div className="bg-amber-400 h-full" style={{ width: `${pct(billing.due)}%` }} />
                    <div className="bg-rose-500 h-full" style={{ width: `${pct(billing.overdue)}%` }} />
                </div>

                <div className="grid grid-cols-2 md:grid-cols-4 gap-4 text-sm">
                    <LegendItem color="bg-emerald-500" label={`Paid (${pct(billing.paid)}%)`} amount={peso(billing.paid)} />
                    <LegendItem color="bg-sky-400" label={`Awaiting verification (${pct(billing.awaiting)}%)`} amount={peso(billing.awaiting)} />
                    <LegendItem color="bg-amber-400" label={`Due (${pct(billing.due)}%)`} amount={peso(billing.due)} />
                    <LegendItem color="bg-rose-500" label={`Overdue (${pct(billing.overdue)}%)`} amount={peso(billing.overdue)} />
                </div>
            </div>

            <RecentActivity />
        </AdminLayout>
    );
}

/* ---------------- Recent Operational Activity ---------------- */

function RecentActivity() {
    const [items, setItems] = useState<ActivityItem[]>([]);
    const [loaded, setLoaded] = useState(false);
    const [failed, setFailed] = useState(false);

    useEffect(() => {
        let active = true;

        const load = async () => {
            try {
                const res = await fetch('/admin/activity', {
                    headers: { Accept: 'application/json' },
                    credentials: 'same-origin',
                });
                if (!res.ok) throw new Error('Request failed');
                const data: ActivityItem[] = await res.json();
                if (active) {
                    setItems(data);
                    setFailed(false);
                }
            } catch {
                if (active) setFailed(true);
            } finally {
                if (active) setLoaded(true);
            }
        };

        load();
        const id = setInterval(() => {
            if (document.visibilityState === 'visible') load();
        }, 30000);

        return () => {
            active = false;
            clearInterval(id);
        };
    }, []);

    return (
        <section id="activity" className="scroll-mt-6">
            <div className="flex items-center justify-between mb-3">
                <h2 className="flex items-center gap-2 text-lg font-semibold text-neutral-900">
                    <History className="w-4 h-4 text-[#862846]" /> Recent Operational Activity
                </h2>
                <span className="text-xs text-neutral-400">Updates automatically</span>
            </div>

            <div className="space-y-3">
                {!loaded && (
                    <div className="bg-white rounded-xl border border-neutral-200 p-6 text-center text-sm text-neutral-400">Loading activity...</div>
                )}

                {loaded && failed && items.length === 0 && (
                    <div className="bg-white rounded-xl border border-neutral-200 p-6 text-center text-sm text-neutral-400">
                        Could not load recent activity.
                    </div>
                )}

                {loaded && !failed && items.length === 0 && (
                    <div className="bg-white rounded-xl border border-neutral-200 p-6 text-center text-sm text-neutral-400">
                        No activity yet. Payments, maintenance requests and room assignments will show here.
                    </div>
                )}

                {items.map((item) => {
                    const style = activityStyle[item.type];
                    const Icon = style.icon;
                    return (
                        <div key={item.id} className="bg-white rounded-xl border border-neutral-200 p-4 flex items-start gap-4">
                            <div className={`w-9 h-9 rounded-full flex items-center justify-center shrink-0 ${style.tone}`}>
                                <Icon className="w-4 h-4" />
                            </div>
                            <div className="min-w-0 flex-1">
                                <div className="flex flex-wrap items-center justify-between gap-2">
                                    <p className="text-sm font-semibold text-neutral-900">{item.title}</p>
                                    <div className="flex items-center gap-2 shrink-0">
                                        <span className={`text-[11px] px-2 py-0.5 rounded-full ${style.badge}`}>{item.badge}</span>
                                        <span className="text-xs text-neutral-400">{timeAgo(item.time)}</span>
                                    </div>
                                </div>
                                <p className="text-sm text-neutral-500 mt-0.5">{item.body}</p>
                            </div>
                        </div>
                    );
                })}
            </div>
        </section>
    );
}

function StatCard({
    icon, label, value, sub, tone, badge,
}: {
    icon: React.ReactNode; label: string; value: string; sub: string;
    tone: 'emerald' | 'amber' | 'rose' | 'neutral'; badge?: string;
}) {
    const toneMap = {
        emerald: 'bg-emerald-50 text-emerald-600',
        amber: 'bg-amber-50 text-amber-600',
        rose: 'bg-rose-50 text-rose-600',
        neutral: 'bg-neutral-100 text-neutral-600',
    };
    return (
        <div className="bg-white rounded-xl border border-neutral-200 p-5">
            <div className="flex items-center justify-between mb-3">
                <div className={`w-8 h-8 rounded-lg flex items-center justify-center ${toneMap[tone]}`}>{icon}</div>
                {badge && (
                    <span className={`text-[11px] px-2 py-0.5 rounded-full ${toneMap[tone]}`}>{badge}</span>
                )}
            </div>
            <p className="text-2xl font-semibold text-neutral-900">{value}</p>
            <p className="text-xs text-neutral-400 uppercase tracking-wide mt-1">{label}</p>
            <p className="text-xs text-neutral-500 mt-1">{sub}</p>
        </div>
    );
}

function LegendItem({ color, label, amount }: { color: string; label: string; amount: string }) {
    return (
        <div className="flex items-center gap-2">
            <span className={`w-2.5 h-2.5 rounded-full ${color}`} />
            <div>
                <p className="text-neutral-500 text-xs">{label}</p>
                <p className="font-medium text-neutral-900">{amount}</p>
            </div>
        </div>
    );
}
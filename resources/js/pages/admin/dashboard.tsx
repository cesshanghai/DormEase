import AdminLayout from '@/layouts/admin-layout';
import { Head, Link } from '@inertiajs/react';
import { AlertTriangle, ArrowRight, CreditCard, ReceiptText, Users, Wrench } from 'lucide-react';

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
        pending: number;
        overdue: number;
    };
}

function peso(n: number) {
    return `₱${n.toLocaleString('en-PH', { maximumFractionDigits: 0 })}`;
}

export default function AdminDashboard({ stats, billing }: DashboardProps) {
    const pct = (n: number) => (billing.target > 0 ? Math.round((n / billing.target) * 100) : 0);

    return (
        <AdminLayout breadcrumb="Overview">
            <Head title="Admin Dashboard" />

            {/* Hero */}
            <div
                className="rounded-2xl p-8 text-white mb-6"
                style={{ background: 'linear-gradient(120deg, #4a1226 0%, #862846 100%)' }}
            >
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
                <div className="flex gap-3">
                    <Link
                        href="/admin/tenants"
                        className="px-4 py-2 rounded-lg bg-white text-[#7a2440] text-sm font-medium"
                    >
                        Manage Tenants →
                    </Link>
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
            <div className="bg-white rounded-2xl border border-neutral-200 p-6">
                <div className="flex items-center justify-between mb-1">
                    <div>
                        <p className="text-xs text-neutral-400 uppercase tracking-wide mb-1">Payment Overview</p>
                        <h2 className="text-lg font-semibold text-neutral-900">Monthly Rental Collections</h2>
                    </div>
                    <a href="#" className="text-sm text-[#862846] flex items-center gap-1">
                        Full Report <ArrowRight className="w-3.5 h-3.5" />
                    </a>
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
                    <div className="bg-amber-400 h-full" style={{ width: `${pct(billing.pending)}%` }} />
                    <div className="bg-rose-500 h-full" style={{ width: `${pct(billing.overdue)}%` }} />
                </div>

                <div className="grid grid-cols-3 gap-4 text-sm">
                    <LegendItem color="bg-emerald-500" label={`Paid (${pct(billing.paid)}%)`} amount={peso(billing.paid)} />
                    <LegendItem color="bg-amber-400" label={`Pending (${pct(billing.pending)}%)`} amount={peso(billing.pending)} />
                    <LegendItem color="bg-rose-500" label={`Overdue (${pct(billing.overdue)}%)`} amount={peso(billing.overdue)} />
                </div>
            </div>
        </AdminLayout>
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
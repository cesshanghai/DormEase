import { Link, usePage } from '@inertiajs/react';
import {
    Bell, Building2, ClipboardList, LayoutDashboard, LogOut,
    Megaphone, ShieldCheck, Users, Wallet, Wrench,
} from 'lucide-react';
import { ReactNode } from 'react';

interface AuthUser {
    full_name: string;
    role: string;
    position?: string | null;
}

const nav = [
    {
        group: 'Overview',
        items: [{ label: 'Dashboard', href: '/admin/dashboard', icon: LayoutDashboard }],
    },
    {
        group: 'Dorm Management',
        items: [
            { label: 'Rooms', href: '/admin/rooms', icon: Building2 },
            { label: 'Tenants', href: '/admin/tenants', icon: Users },
            { label: 'Staff', href: '/admin/staff', icon: ShieldCheck },
        ],
    },
    {
        group: 'Operations',
        items: [
            { label: 'Payments', href: '/admin/payments', icon: Wallet },
            { label: 'Maintenance', href: '/admin/maintenance', icon: Wrench },
            { label: 'Announcements', href: '/admin/announcements', icon: Megaphone },
        ],
    },
];

export default function AdminLayout({
    children,
    breadcrumb,
}: {
    children: ReactNode;
    breadcrumb: string;
}) {
    const { props, url } = usePage<{ auth: { user: AuthUser } }>();
    const user = props.auth?.user;

    return (
        <div className="min-h-screen flex bg-neutral-50">
            {/* Sidebar */}
            <aside
                className="w-64 shrink-0 flex flex-col text-white p-5"
                style={{ background: 'linear-gradient(180deg, #4a1226 0%, #6f1f3a 60%, #862846 100%)' }}
            >
                <div className="mb-1">
                    <div className="flex items-center gap-2 mb-1">
                        <div className="w-8 h-8 rounded-lg bg-white/15 flex items-center justify-center">
                            <ClipboardList className="w-4 h-4" />
                        </div>
                        <span className="font-semibold">DormEase</span>
                    </div>
                    <p className="text-xs text-white/50 mb-6">A simpler way to run a dormitory</p>
                </div>

                <div className="rounded-xl bg-white/10 p-3 mb-6 flex items-center gap-3">
                    <div className="w-9 h-9 rounded-full bg-white/20 flex items-center justify-center text-sm font-medium">
                        {user?.full_name?.charAt(0) ?? 'A'}
                    </div>
                    <div className="min-w-0">
                        <p className="text-sm font-medium truncate">{user?.full_name ?? 'Admin'}</p>
                        <p className="text-[11px] text-white/50 uppercase tracking-wide">{user?.role ?? 'admin'}</p>
                    </div>
                </div>

                <nav className="flex-1 space-y-6">
                    {nav.map((group) => (
                        <div key={group.group}>
                            <p className="text-[11px] uppercase tracking-wide text-white/40 mb-2 px-2">
                                {group.group}
                            </p>
                            <div className="space-y-1">
                                {group.items.map((item) => {
                                    const active = url.startsWith(item.href);
                                    const Icon = item.icon;
                                    return (
                                        <Link
                                            key={item.href}
                                            href={item.href}
                                            className={`flex items-center gap-2.5 px-3 py-2 rounded-lg text-sm transition-colors ${
                                                active
                                                    ? 'bg-white text-[#7a2440] font-medium'
                                                    : 'text-white/80 hover:bg-white/10'
                                            }`}
                                        >
                                            <Icon className="w-4 h-4" />
                                            {item.label}
                                        </Link>
                                    );
                                })}
                            </div>
                        </div>
                    ))}
                </nav>

                <Link
                    href="/logout"
                    method="post"
                    as="button"
                    className="flex items-center gap-2.5 px-3 py-2 rounded-lg text-sm text-white/70 hover:bg-white/10 mt-4"
                >
                    <LogOut className="w-4 h-4" />
                    Sign Out
                </Link>
            </aside>

            {/* Main */}
            <div className="flex-1 flex flex-col min-w-0">
                <header className="h-16 border-b border-neutral-200 bg-white flex items-center justify-between px-8">
                    <div className="text-sm text-neutral-500">
                        Dormitory <span className="mx-1 text-neutral-300">/</span>
                        <span className="text-[#862846] font-medium">{breadcrumb}</span>
                    </div>
                    <div className="flex items-center gap-4 text-sm text-neutral-500">
                        <span>{new Date().toLocaleDateString('en-US', { weekday: 'long', month: 'short', day: 'numeric', year: 'numeric' })}</span>
                        <Bell className="w-4 h-4" />
                        <div className="w-8 h-8 rounded-full bg-[#862846] text-white flex items-center justify-center text-xs font-medium">
                            {user?.full_name?.charAt(0) ?? 'A'}
                        </div>
                    </div>
                </header>

                <main className="flex-1 p-8 overflow-y-auto">{children}</main>
            </div>
        </div>
    );
}
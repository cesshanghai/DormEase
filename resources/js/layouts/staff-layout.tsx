import { Link, router } from '@inertiajs/react';
import { Building2, CalendarDays, ClipboardList, LogOut, UserCircle } from 'lucide-react';
import { ReactNode } from 'react';

interface Props {
    name: string;
    position?: string | null;
    active: 'tasks' | 'account';
    title?: string;
    children: ReactNode;
}

const NAV = [
    { key: 'tasks', label: 'My Tasks', href: '/staff/tasks', icon: ClipboardList },
    { key: 'account', label: 'Account', href: '/settings/profile', icon: UserCircle },
] as const;

const initials = (name: string) =>
    name.split(' ').filter(Boolean).slice(0, 2).map((p) => p[0]).join('').toUpperCase();

const today = () =>
    new Date().toLocaleDateString('en-US', { weekday: 'long', month: 'short', day: 'numeric', year: 'numeric' });

const signOut = () => router.post('/logout');

/**
 * Adaptive shell for the staff portal.
 *  - Phones/tablets: top bar + bottom navigation.
 *  - Laptops/desktops (lg+): fixed sidebar + top bar, content gets the full width.
 */
export default function StaffLayout({ name, position, active, title = 'My Tasks', children }: Props) {
    return (
        <div className="min-h-screen bg-neutral-50 lg:grid lg:grid-cols-[250px_1fr]">
            {/* ============ Desktop sidebar ============ */}
            <aside
                className="sticky top-0 hidden h-screen flex-col justify-between p-5 text-white lg:flex"
                style={{ background: 'linear-gradient(180deg, #4a1226 0%, #862846 100%)' }}
            >
                <div>
                    <div className="mb-6 flex items-center gap-2.5">
                        <div className="flex h-9 w-9 items-center justify-center rounded-lg bg-white/15">
                            <Building2 className="h-4 w-4" />
                        </div>
                        <div className="leading-tight">
                            <p className="text-base font-semibold">DormEase</p>
                            <p className="text-[11px] text-white/60">Staff Portal</p>
                        </div>
                    </div>

                    <div className="mb-6 flex items-center gap-3 rounded-xl bg-white/10 p-3">
                        <div className="flex h-9 w-9 shrink-0 items-center justify-center rounded-full bg-white/20 text-xs font-semibold">
                            {initials(name)}
                        </div>
                        <div className="min-w-0 leading-tight">
                            <p className="truncate text-sm font-semibold">{name}</p>
                            <p className="truncate text-[11px] uppercase tracking-wide text-white/60">{position ?? 'Staff'}</p>
                        </div>
                    </div>

                    <p className="mb-2 px-2 text-[10px] uppercase tracking-wider text-white/50">Workspace</p>
                    <nav className="space-y-1">
                        {NAV.map(({ key, label, href, icon: Icon }) => (
                            <Link
                                key={key}
                                href={href}
                                className={`flex items-center gap-2.5 rounded-lg px-3 py-2.5 text-sm transition ${
                                    active === key ? 'bg-white font-medium text-[#7a2440]' : 'text-white/80 hover:bg-white/10'
                                }`}
                            >
                                <Icon className="h-4 w-4" /> {label}
                            </Link>
                        ))}
                    </nav>
                </div>

                <button
                    type="button"
                    onClick={signOut}
                    className="flex items-center gap-2.5 rounded-lg px-3 py-2.5 text-sm text-white/80 hover:bg-white/10"
                >
                    <LogOut className="h-4 w-4" /> Sign Out
                </button>
            </aside>

            {/* ============ Main column ============ */}
            <div className="flex min-h-screen min-w-0 flex-col pb-20 lg:pb-0">
                {/* Mobile / tablet header */}
                <header
                    className="sticky top-0 z-30 text-white lg:hidden"
                    style={{ background: 'linear-gradient(120deg, #4a1226 0%, #862846 100%)' }}
                >
                    <div className="flex items-center justify-between px-4 py-3">
                        <div className="flex items-center gap-2">
                            <div className="flex h-8 w-8 items-center justify-center rounded-lg bg-white/15">
                                <Building2 className="h-4 w-4" />
                            </div>
                            <div className="leading-tight">
                                <p className="text-sm font-semibold">DormEase</p>
                                <p className="text-[10px] text-white/60">Staff Portal</p>
                            </div>
                        </div>
                        <div className="flex items-center gap-2">
                            <div className="hidden text-right leading-tight sm:block">
                                <p className="text-sm font-medium">{name}</p>
                                <p className="text-[10px] text-white/60">{position ?? 'Staff'}</p>
                            </div>
                            <div className="flex h-8 w-8 items-center justify-center rounded-full bg-white/20 text-xs font-semibold">
                                {initials(name)}
                            </div>
                            <button
                                type="button"
                                onClick={signOut}
                                aria-label="Sign out"
                                className="rounded-md p-1.5 text-white/80 hover:bg-white/10"
                            >
                                <LogOut className="h-4 w-4" />
                            </button>
                        </div>
                    </div>
                </header>

                {/* Desktop top bar */}
                <div className="hidden items-center justify-between border-b border-neutral-200 bg-white px-8 py-4 lg:flex">
                    <p className="text-sm text-neutral-500">
                        Staff Portal <span className="mx-1 text-neutral-300">/</span>
                        <span className="font-medium text-[#862846]">{title}</span>
                    </p>
                    <p className="flex items-center gap-1.5 text-sm text-neutral-500">
                        <CalendarDays className="h-4 w-4" /> {today()}
                    </p>
                </div>

                <main className="mx-auto w-full max-w-7xl flex-1 px-4 py-5 sm:px-6 lg:px-8 lg:py-6">{children}</main>
            </div>

            {/* ============ Mobile bottom navigation ============ */}
            <nav className="fixed inset-x-0 bottom-0 z-30 border-t border-neutral-200 bg-white lg:hidden">
                <div className="mx-auto flex max-w-md">
                    {NAV.map(({ key, label, href, icon: Icon }) => (
                        <Link
                            key={key}
                            href={href}
                            className={`flex flex-1 flex-col items-center gap-0.5 py-2.5 text-[11px] font-medium ${
                                active === key ? 'text-[#862846]' : 'text-neutral-400'
                            }`}
                        >
                            <Icon className="h-5 w-5" />
                            {label}
                        </Link>
                    ))}
                </div>
            </nav>
        </div>
    );
}
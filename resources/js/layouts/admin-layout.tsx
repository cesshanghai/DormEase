import { Link, router, usePage } from '@inertiajs/react';
import {
    AlertTriangle,
    Bell,
    Building2,
    CheckCheck,
    ClipboardCheck,
    ClipboardList,
    KeyRound,
    LayoutDashboard,
    LogOut,
    Megaphone,
    Menu,
    Settings,
    ShieldCheck,
    User,
    Users,
    Wallet,
    Wrench,
} from 'lucide-react';
import { ReactNode, useCallback, useEffect, useRef, useState } from 'react';

interface AuthUser {
    full_name: string;
    role: string;
    position?: string | null;
}

interface Notice {
    id: string;
    type: 'payment' | 'overdue' | 'maintenance' | 'application';
    title: string;
    body: string;
    href: string;
    time: string | null;
}

interface NavItem {
    label: string;
    href: string;
    icon: typeof Wallet;
    adminOnly?: boolean;
}

const nav: { group: string; items: NavItem[] }[] = [
    {
        group: 'Overview',
        items: [{ label: 'Dashboard', href: '/admin/dashboard', icon: LayoutDashboard }],
    },
    {
        group: 'Dorm Management',
        items: [
            { label: 'Rooms', href: '/admin/rooms', icon: Building2 },
            { label: 'Tenants', href: '/admin/tenants', icon: Users },
            { label: 'Applications', href: '/admin/applications', icon: ClipboardCheck },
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
    {
        group: 'System',
        items: [{ label: 'Settings', href: '/admin/settings', icon: Settings, adminOnly: true }],
    },
];

/* ---------------- Notifications ---------------- */

const READ_KEY = 'dormease:read-notifications';

const loadRead = (): string[] => {
    try {
        return JSON.parse(localStorage.getItem(READ_KEY) ?? '[]');
    } catch {
        return [];
    }
};

const saveRead = (ids: string[]) => {
    try {
        localStorage.setItem(READ_KEY, JSON.stringify(ids));
    } catch {
        // Storage can be blocked; read marks then last only until the page reloads.
    }
};

const timeAgo = (iso: string | null) => {
    if (!iso) return '';
    const seconds = Math.max(0, (Date.now() - new Date(iso).getTime()) / 1000);
    if (seconds < 60) return 'Just now';
    if (seconds < 3600) return `${Math.floor(seconds / 60)}m ago`;
    if (seconds < 86400) return `${Math.floor(seconds / 3600)}h ago`;
    if (seconds < 86400 * 30) return `${Math.floor(seconds / 86400)}d ago`;
    return new Date(iso).toLocaleDateString('en-US', { month: 'short', day: 'numeric' });
};

const noticeStyle: Record<Notice['type'], { icon: typeof Wallet; tone: string }> = {
    payment: { icon: Wallet, tone: 'bg-amber-50 text-amber-600' },
    overdue: { icon: AlertTriangle, tone: 'bg-rose-50 text-rose-600' },
    maintenance: { icon: Wrench, tone: 'bg-sky-50 text-sky-600' },
    application: { icon: ClipboardCheck, tone: 'bg-violet-50 text-violet-600' },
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

function NotificationBell() {
    const [open, setOpen] = useState(false);
    const [items, setItems] = useState<Notice[]>([]);
    const [read, setRead] = useState<string[]>(loadRead);
    const [loaded, setLoaded] = useState(false);
    const [failed, setFailed] = useState(false);
    const ref = useRef<HTMLDivElement>(null);

    const refresh = useCallback(async () => {
        try {
            const res = await fetch('/admin/notifications', {
                headers: { Accept: 'application/json' },
                credentials: 'same-origin',
            });
            if (!res.ok) throw new Error('Request failed');
            const data: Notice[] = await res.json();
            setItems(data);
            setFailed(false);
            // Forget read marks for notifications that no longer exist.
            setRead((prev) => {
                const keep = prev.filter((id) => data.some((n) => n.id === id));
                if (keep.length !== prev.length) saveRead(keep);
                return keep;
            });
        } catch {
            setFailed(true);
        } finally {
            setLoaded(true);
        }
    }, []);

    useEffect(() => {
        refresh();
        const id = setInterval(() => {
            if (document.visibilityState === 'visible') refresh();
        }, 30000);
        return () => clearInterval(id);
    }, [refresh]);

    useClickOutside(ref, () => setOpen(false), open);

    const unread = items.filter((n) => !read.includes(n.id)).length;

    const markRead = (id: string) =>
        setRead((prev) => {
            if (prev.includes(id)) return prev;
            const next = [...prev, id];
            saveRead(next);
            return next;
        });

    const markAll = () => {
        const next = items.map((n) => n.id);
        setRead(next);
        saveRead(next);
    };

    const openItem = (n: Notice) => {
        markRead(n.id);
        setOpen(false);
        router.visit(n.href);
    };

    return (
        <div ref={ref} className="relative">
            <button
                type="button"
                aria-label="Notifications"
                onClick={() => {
                    setOpen((o) => !o);
                    if (!open) refresh();
                }}
                className="relative w-9 h-9 rounded-full flex items-center justify-center text-neutral-500 hover:bg-neutral-100"
            >
                <Bell className="w-4 h-4" />
                {unread > 0 && (
                    <span className="absolute -top-0.5 -right-0.5 min-w-[18px] h-[18px] px-1 rounded-full bg-rose-600 text-white text-[10px] font-semibold flex items-center justify-center">
                        {unread > 9 ? '9+' : unread}
                    </span>
                )}
            </button>

            {open && (
                <div className="absolute right-0 mt-2 w-96 max-w-[calc(100vw-2rem)] max-sm:fixed max-sm:inset-x-4 max-sm:right-auto max-sm:top-[4.25rem] max-sm:mt-0 max-sm:w-auto max-sm:max-w-none bg-white rounded-xl border border-neutral-200 shadow-lg z-40 overflow-hidden">
                    <div className="flex items-center justify-between px-4 py-3 border-b border-neutral-100">
                        <p className="text-sm font-semibold text-neutral-900">
                            Notifications
                            {unread > 0 && <span className="ml-2 text-xs font-normal text-neutral-400">{unread} new</span>}
                        </p>
                        {items.length > 0 && unread > 0 && (
                            <button
                                type="button"
                                onClick={markAll}
                                className="flex items-center gap-1 text-xs font-medium text-[#862846] hover:underline"
                            >
                                <CheckCheck className="w-3.5 h-3.5" /> Mark all as read
                            </button>
                        )}
                    </div>

                    <div className="max-h-[420px] overflow-y-auto">
                        {!loaded && <p className="px-4 py-8 text-center text-sm text-neutral-400">Loading...</p>}

                        {loaded && failed && items.length === 0 && (
                            <p className="px-4 py-8 text-center text-sm text-neutral-400">Could not load notifications.</p>
                        )}

                        {loaded && !failed && items.length === 0 && (
                            <p className="px-4 py-8 text-center text-sm text-neutral-400">You are all caught up.</p>
                        )}

                        {items.map((n) => {
                            const { icon: Icon, tone } = noticeStyle[n.type];
                            const isRead = read.includes(n.id);
                            return (
                                <button
                                    key={n.id}
                                    type="button"
                                    onClick={() => openItem(n)}
                                    className={`w-full flex items-start gap-3 px-4 py-3 text-left border-b border-neutral-50 hover:bg-neutral-50 ${
                                        isRead ? '' : 'bg-rose-50/40'
                                    }`}
                                >
                                    <span className={`mt-0.5 w-8 h-8 rounded-lg flex items-center justify-center shrink-0 ${tone}`}>
                                        <Icon className="w-4 h-4" />
                                    </span>
                                    <span className="min-w-0 flex-1">
                                        <span className={`block text-sm truncate ${isRead ? 'text-neutral-600' : 'font-medium text-neutral-900'}`}>
                                            {n.title}
                                        </span>
                                        <span className="block text-xs text-neutral-500 truncate">{n.body}</span>
                                        <span className="block text-[11px] text-neutral-400 mt-0.5">{timeAgo(n.time)}</span>
                                    </span>
                                    {!isRead && <span className="mt-2 w-2 h-2 rounded-full bg-[#862846] shrink-0" />}
                                </button>
                            );
                        })}
                    </div>
                </div>
            )}
        </div>
    );
}

/* ---------------- Avatar menu (settings) ---------------- */

function AvatarMenu({ user }: { user?: AuthUser }) {
    const [open, setOpen] = useState(false);
    const ref = useRef<HTMLDivElement>(null);
    useClickOutside(ref, () => setOpen(false), open);

    const initial = user?.full_name?.charAt(0)?.toUpperCase() ?? 'A';
    const itemClass = 'flex items-center gap-2.5 px-4 py-2.5 text-sm text-neutral-700 hover:bg-neutral-50 w-full text-left';

    return (
        <div ref={ref} className="relative">
            <button
                type="button"
                aria-label="Account menu"
                onClick={() => setOpen((o) => !o)}
                className="w-8 h-8 rounded-full bg-[#862846] text-white flex items-center justify-center text-xs font-medium ring-offset-2 hover:ring-2 hover:ring-rose-200"
            >
                {initial}
            </button>

            {open && (
                <div className="absolute right-0 mt-2 w-60 bg-white rounded-xl border border-neutral-200 shadow-lg z-40 overflow-hidden">
                    <div className="px-4 py-3 border-b border-neutral-100">
                        <p className="text-sm font-semibold text-neutral-900 truncate">{user?.full_name ?? 'Admin'}</p>
                        <p className="text-xs text-neutral-400 capitalize">{user?.position ?? user?.role ?? 'admin'}</p>
                    </div>

                    <Link href="/settings/profile" onClick={() => setOpen(false)} className={itemClass}>
                        <User className="w-4 h-4 text-neutral-400" /> Profile & settings
                    </Link>
                    <Link href="/settings/password" onClick={() => setOpen(false)} className={itemClass}>
                        <KeyRound className="w-4 h-4 text-neutral-400" /> Change password
                    </Link>

                    <div className="border-t border-neutral-100">
                        <Link
                            href="/logout"
                            method="post"
                            as="button"
                            onClick={() => setOpen(false)}
                            className={`${itemClass} text-rose-600 hover:bg-rose-50`}
                        >
                            <LogOut className="w-4 h-4" /> Sign out
                        </Link>
                    </div>
                </div>
            )}
        </div>
    );
}

/* ---------------- Layout ---------------- */

export default function AdminLayout({
    children,
    breadcrumb,
}: {
    children: ReactNode;
    breadcrumb: string;
}) {
    const { props, url } = usePage<{ auth: { user: AuthUser } }>();
    const user = props.auth?.user;

    // Phone/tablet: the sidebar is a slide-in menu opened from the header button.
    const [navOpen, setNavOpen] = useState(false);
    useEffect(() => setNavOpen(false), [url]); // close it after tapping a link

    // Phones show table rows as cards: give every cell the name of its column.
    useEffect(() => {
        const label = () => {
            document.querySelectorAll<HTMLTableElement>('.admin-shell main table').forEach((table) => {
                const heads = Array.from(table.querySelectorAll('thead th')).map((th) => th.textContent?.trim() ?? '');
                if (!heads.length) return;
                table.querySelectorAll('tbody tr').forEach((tr) => {
                    Array.from(tr.children).forEach((cell, i) => {
                        const td = cell as HTMLTableCellElement;
                        if (td.colSpan > 1) return;
                        const name = heads[i] ?? '';
                        td.setAttribute('data-label', name.toLowerCase() === 'actions' ? '' : name);
                    });
                });
            });
        };

        label();
        const main = document.querySelector('.admin-shell main');
        if (!main) return;
        let frame = 0;
        const observer = new MutationObserver(() => {
            cancelAnimationFrame(frame);
            frame = requestAnimationFrame(label);
        });
        observer.observe(main, { childList: true, subtree: true });
        return () => {
            observer.disconnect();
            cancelAnimationFrame(frame);
        };
    }, []);

    // Slightly larger text on desktop only (all sizes are rem-based). Phones and tablets keep the normal size.
    useEffect(() => {
        const root = document.documentElement;
        const previous = root.style.fontSize;
        const desktop = window.matchMedia('(min-width: 1024px)');
        const apply = () => {
            root.style.fontSize = desktop.matches ? '106.25%' : ''; // 17px instead of 16px; change this number to adjust
        };
        apply();
        desktop.addEventListener('change', apply);
        return () => {
            desktop.removeEventListener('change', apply);
            root.style.fontSize = previous;
        };
    }, []);

    return (
        <div className="admin-shell h-screen flex overflow-hidden">
            {/* Soft rose tint to match the maroon theme. Edit the colours here. */}
            <style>{`
                /* Page background: off-white. Cards and tables stay white (bg-white) on top of it.
                   Borders use the default Tailwind greys (neutral-200 / neutral-100). */
                .admin-shell { background-color: #fafafa; }

                /* ===== Everything below only applies on tablets and phones. The desktop layout is untouched. ===== */

                /* Tablets: tables scroll sideways instead of overflowing the page */
                @media screen and (min-width: 768px) and (max-width: 1023px) {
                    .admin-shell main table { display: block; max-width: 100%; overflow-x: auto; white-space: nowrap; }
                }
                /* Phones: every table row becomes a card (labels come from the column headers) */
                @media screen and (max-width: 767px) {
                    .admin-shell main table, .admin-shell main tbody { display: block; width: 100%; }
                    .admin-shell main thead { display: none; }
                    .admin-shell main tbody tr {
                        display: block; margin: 0 0 0.75rem; padding: 0.85rem 1rem;
                        border: 1px solid #e5e5e5; border-radius: 0.9rem; background: #ffffff;
                    }
                    .admin-shell main tbody td {
                        display: grid; grid-template-columns: 6.5rem 1fr; gap: 0.5rem; align-items: start;
                        padding: 0.4rem 0; border: 0; white-space: normal; text-align: left;
                    }
                    .admin-shell main tbody td::before {
                        content: attr(data-label); font-size: 0.7rem; text-transform: uppercase;
                        letter-spacing: 0.04em; color: #8a8a8a; padding-top: 0.15rem;
                    }
                    .admin-shell main tbody td > * { grid-column: 2; }
                    /* first cell = the card title, no label; actions = a row of buttons, no label */
                    .admin-shell main tbody td:first-child { display: block; padding: 0 0 0.6rem; margin-bottom: 0.35rem; border-bottom: 1px solid #f0f0f0; }
                    .admin-shell main tbody td:first-child::before,
                    .admin-shell main tbody td[data-label=""]::before,
                    .admin-shell main tbody td:not([data-label])::before { display: none; }
                    .admin-shell main tbody td[data-label=""],
                    .admin-shell main tbody td:not([data-label]) { display: block; padding-top: 0.6rem; }
                    .admin-shell main tbody td > * { max-width: 100%; }
                }
                /* Phones: rows of title + buttons wrap onto a second line instead of being squeezed */
                @media screen and (max-width: 639px) {
                    .admin-shell main .justify-between { flex-wrap: wrap; row-gap: 0.75rem; }
                }
                /* Phones and tablets: use the visible height (the browser address bar would hide the bottom) */
                @media screen and (max-width: 1023px) {
                    @supports (height: 100dvh) {
                        .admin-shell, .admin-shell > aside, .admin-shell > div:last-child { height: 100dvh; }
                    }
                }
            `}</style>
            {/* Dim the page behind the menu on phones/tablets */}
            {navOpen && <div className="fixed inset-0 z-40 bg-black/40 lg:hidden" onClick={() => setNavOpen(false)} />}

            {/* Sidebar: always visible on desktop, slide-in menu on phones/tablets */}
            <aside
                className={`fixed inset-y-0 left-0 z-50 w-64 shrink-0 h-screen overflow-y-auto flex flex-col text-white p-5 transition-transform duration-200 lg:static lg:z-auto lg:translate-x-0 ${
                    navOpen ? 'translate-x-0' : '-translate-x-full'
                }`}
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
                    {nav.map((group) => {
                        // Hide admin-only links (e.g. Settings) from staff.
                        const items = group.items.filter((item) => !item.adminOnly || user?.role === 'admin');
                        if (items.length === 0) return null;
                        return (
                            <div key={group.group}>
                                <p className="text-[11px] uppercase tracking-wide text-white/40 mb-2 px-2">
                                    {group.group}
                                </p>
                                <div className="space-y-1">
                                    {items.map((item) => {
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
                        );
                    })}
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
            {/* FIX 3: h-screen para ang <main> lang ang mag-scroll */}
            <div className="flex-1 flex flex-col min-w-0 h-screen">
                <header className="relative z-30 h-16 shrink-0 border-b border-neutral-200 bg-white flex items-center justify-between px-4 md:px-8">
                    <div className="flex min-w-0 items-center gap-3 text-sm text-neutral-500">
                        <button
                            type="button"
                            onClick={() => setNavOpen(true)}
                            aria-label="Open menu"
                            className="-ml-1 rounded-lg p-2 text-[#862846] hover:bg-rose-50 lg:hidden"
                        >
                            <Menu className="h-5 w-5" />
                        </button>
                        <div className="truncate">
                            <span className="hidden sm:inline">
                                Dormitory <span className="mx-1 text-neutral-300">/</span>
                            </span>
                            <span className="text-[#862846] font-medium">{breadcrumb}</span>
                        </div>
                    </div>
                    <div className="flex shrink-0 items-center gap-3 text-sm text-neutral-500">
                        <span className="hidden md:inline">{new Date().toLocaleDateString('en-US', { weekday: 'long', month: 'short', day: 'numeric', year: 'numeric' })}</span>
                        <NotificationBell />
                        <AvatarMenu user={user} />
                    </div>
                </header>

                <main className="flex-1 p-4 md:p-6 lg:p-8 overflow-y-auto">{children}</main>
            </div>
        </div>
    );
}
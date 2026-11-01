import StaffLayout from '@/layouts/staff-layout';
import { Head, router } from '@inertiajs/react';
import {
    AlertTriangle,
    Camera,
    Check,
    CheckCircle2,
    Clock,
    DoorOpen,
    Inbox,
    LoaderCircle,
    Play,
    User,
    Wrench,
    X,
} from 'lucide-react';
import { ReactNode, useEffect, useMemo, useRef, useState } from 'react';

interface Ticket {
    request_id: number;
    category: string | null;
    priority: 'urgent' | 'routine';
    description: string;
    photo_url: string | null;
    status: 'pending' | 'in_progress' | 'resolved';
    created_at: string;
    resolved_at: string | null;
    room_number: string | null;
    reporter: string;
}

interface Props {
    staff: { name: string; position: string | null };
    tickets: Ticket[];
    status?: string | null;
}

type Tab = 'todo' | 'progress' | 'done';

/* ---------------- helpers ---------------- */

const categoryStyle: Record<string, string> = {
    Plumbing: 'bg-rose-50 text-rose-600 border-rose-200',
    Electrical: 'bg-amber-50 text-amber-600 border-amber-200',
    Furniture: 'bg-fuchsia-50 text-fuchsia-600 border-fuchsia-200',
    Cleaning: 'bg-emerald-50 text-emerald-600 border-emerald-200',
};
const chipFallback = 'bg-neutral-100 text-neutral-600 border-neutral-200';

// The room value may already read "Room 1", so avoid showing "Room Room 1".
const roomLabel = (room?: string | null) => {
    if (!room) return 'Room —';
    return /^room\b/i.test(room.trim()) ? room.trim() : `Room ${room}`;
};

const timeAgo = (date: string) => {
    const mins = Math.floor((Date.now() - new Date(date).getTime()) / 60000);
    if (mins < 1) return 'Just now';
    if (mins < 60) return `${mins} min${mins > 1 ? 's' : ''} ago`;
    const hours = Math.floor(mins / 60);
    if (hours < 24) return `${hours}h ago`;
    return `${Math.floor(hours / 24)}d ago`;
};

const greeting = () => {
    const h = new Date().getHours();
    return h < 12 ? 'Good morning' : h < 18 ? 'Good afternoon' : 'Good evening';
};

const resolvePhotoUrl = (value: string | null): string | null => {
    if (!value?.trim()) return null;
    const v = value.trim();
    if (/^(data:|blob:)/i.test(v)) return v;
    // Uploads saved with a full address (e.g. http://192.168.0.236:8000/storage/...) only load on that
    // exact host. Keep just the /storage/... part so it works from any address.
    if (/^https?:\/\//i.test(v)) {
        const i = v.indexOf('/storage/');
        return i !== -1 ? v.slice(i) : v;
    }
    if (v.startsWith('/storage/')) return v;
    if (v.startsWith('storage/')) return `/${v}`;
    return `/storage/${v.replace(/^\/+/, '').replace(/^public\//, '')}`;
};

function Photo({ src, className, fit = 'cover' }: { src: string | null; className: string; fit?: 'cover' | 'contain' }) {
    const [failed, setFailed] = useState(false);
    const ref = useRef<HTMLImageElement>(null);
    const url = resolvePhotoUrl(src);

    // Start fresh whenever the photo changes, and catch images that already failed
    // before React could attach the error handler (these would otherwise show blank).
    useEffect(() => {
        setFailed(false);
        const img = ref.current;
        if (img && img.complete && img.naturalWidth === 0) setFailed(true);
    }, [url]);

    if (!url || failed) {
        return (
            <div className={`${className} flex flex-col items-center justify-center gap-1 bg-neutral-100 px-2 text-center text-neutral-400`}>
                <Camera className="h-5 w-5" />
                <span className="text-[10px]">{url ? 'Photo could not be loaded' : 'No photo attached'}</span>
            </div>
        );
    }
    return (
        <img
            ref={ref}
            src={url}
            alt="Reported issue"
            onError={() => setFailed(true)}
            className={`${className} ${fit === 'cover' ? 'object-cover' : 'object-contain'}`}
        />
    );
}

const Chip = ({ children, className }: { children: ReactNode; className: string }) => (
    <span className={`rounded-full border px-2 py-0.5 text-[10px] font-medium ${className}`}>{children}</span>
);

/* ---------------- page ---------------- */

export default function StaffTasks({ staff, tickets, status }: Props) {
    const groups = useMemo(
        () => ({
            todo: tickets.filter((t) => t.status === 'pending'),
            progress: tickets.filter((t) => t.status === 'in_progress'),
            done: tickets.filter((t) => t.status === 'resolved'),
        }),
        [tickets],
    );

    // Open on the first tab that actually has something in it.
    const [tab, setTab] = useState<Tab>(() =>
        groups.todo.length ? 'todo' : groups.progress.length ? 'progress' : groups.done.length ? 'done' : 'todo',
    );
    const [category, setCategory] = useState('all');
    const [busy, setBusy] = useState<number | null>(null);
    const [viewing, setViewing] = useState<Ticket | null>(null);
    const [confirming, setConfirming] = useState<Ticket | null>(null);

    // Pick up new assignments automatically while the tab is visible.
    useEffect(() => {
        const id = setInterval(() => {
            if (document.visibilityState === 'visible') router.reload({ only: ['tickets'] });
        }, 20000);
        return () => clearInterval(id);
    }, []);

    // Keep the open detail window in sync after an update.
    useEffect(() => {
        if (viewing) setViewing(tickets.find((t) => t.request_id === viewing.request_id) ?? null);
        // eslint-disable-next-line react-hooks/exhaustive-deps
    }, [tickets]);

    const act = (id: number, action: 'start' | 'resolve', after?: () => void) => {
        router.post(`/staff/tasks/${id}/${action}`, {}, {
            preserveScroll: true,
            onStart: () => setBusy(id),
            onFinish: () => setBusy(null),
            onSuccess: () => {
                after?.();
                if (action === 'start') setTab('progress');
                if (action === 'resolve') setTab('done');
            },
        });
    };

    const openCount = groups.todo.length + groups.progress.length;
    const urgentOpen = [...groups.todo, ...groups.progress].filter((t) => t.priority === 'urgent').length;

    const categories = useMemo(
        () => Array.from(new Set(tickets.map((t) => t.category).filter(Boolean))) as string[],
        [tickets],
    );
    const shown = groups[tab].filter((t) => category === 'all' || t.category === category);

    const statCards: { key: Tab; label: string; hint: string; value: number; tone: string; icon: ReactNode }[] = [
        { key: 'todo', label: 'To do', hint: 'Waiting for you', value: groups.todo.length, tone: 'bg-rose-50 text-rose-600', icon: <Inbox className="h-4 w-4" /> },
        { key: 'progress', label: 'In progress', hint: 'Currently working', value: groups.progress.length, tone: 'bg-amber-50 text-amber-600', icon: <Wrench className="h-4 w-4" /> },
        { key: 'done', label: 'Done', hint: 'Last 7 days', value: groups.done.length, tone: 'bg-emerald-50 text-emerald-600', icon: <CheckCircle2 className="h-4 w-4" /> },
    ];

    /* ----- action buttons (shared by card and detail window) ----- */
    const actionButton = (t: Ticket, big = false) => {
        const size = big ? 'py-3 text-sm' : 'py-2.5 text-sm';
        if (t.status === 'pending') {
            return (
                <button
                    type="button"
                    onClick={(e) => {
                        e.stopPropagation();
                        act(t.request_id, 'start');
                    }}
                    disabled={busy === t.request_id}
                    className={`flex w-full items-center justify-center gap-2 rounded-xl font-semibold text-white disabled:opacity-60 ${size}`}
                    style={{ background: 'linear-gradient(90deg, #b3395a 0%, #862846 100%)' }}
                >
                    {busy === t.request_id ? <LoaderCircle className="h-4 w-4 animate-spin" /> : <Play className="h-4 w-4" />}
                    Start work
                </button>
            );
        }
        if (t.status === 'in_progress') {
            return (
                <button
                    type="button"
                    onClick={(e) => {
                        e.stopPropagation();
                        setConfirming(t);
                    }}
                    className={`flex w-full items-center justify-center gap-2 rounded-xl bg-emerald-600 font-semibold text-white hover:bg-emerald-700 ${size}`}
                >
                    <Check className="h-4 w-4" /> Mark as resolved
                </button>
            );
        }
        return (
            <p className="flex items-center justify-center gap-1.5 rounded-xl bg-emerald-50 py-2.5 text-xs font-medium text-emerald-700">
                <CheckCircle2 className="h-4 w-4" /> Completed {t.resolved_at ? timeAgo(t.resolved_at) : ''}
            </p>
        );
    };

    return (
        <StaffLayout name={staff.name} position={staff.position} active="tasks" title="My Tasks">
            <Head title="My Tasks | DormEase Staff" />

            {/* ============ Hero ============ */}
            <div
                className="mb-5 flex flex-col gap-4 rounded-2xl p-6 text-white sm:flex-row sm:items-center sm:justify-between lg:p-8"
                style={{ background: 'linear-gradient(120deg, #4a1226 0%, #862846 100%)' }}
            >
                <div>
                    <p className="mb-2 text-[11px] uppercase tracking-wider text-white/60">Staff Portal</p>
                    <h1 className="text-2xl font-semibold lg:text-3xl">
                        {greeting()}, {staff.name.split(' ')[0]}
                    </h1>
                    <p className="mt-1 text-sm text-white/70">
                        {openCount === 0
                            ? 'You have no open tasks. Nice work!'
                            : `You have ${openCount} open task${openCount > 1 ? 's' : ''} assigned to you.`}
                    </p>
                </div>

                {urgentOpen > 0 && (
                    <div className="flex items-center gap-2 self-start rounded-xl bg-white/15 px-4 py-3 text-sm sm:self-auto">
                        <AlertTriangle className="h-4 w-4 text-amber-300" />
                        <span>
                            <span className="font-semibold">{urgentOpen}</span> urgent
                        </span>
                    </div>
                )}
            </div>

            {status && <div className="mb-4 rounded-lg bg-emerald-50 px-4 py-2.5 text-sm text-emerald-700">{status}</div>}

            {/* ============ Stat cards (also work as tabs) ============ */}
            <div className="mb-5 grid grid-cols-3 gap-3">
                {statCards.map((s) => (
                    <button
                        key={s.key}
                        type="button"
                        onClick={() => setTab(s.key)}
                        className={`rounded-2xl border bg-white p-3 text-left transition sm:p-4 ${
                            tab === s.key ? 'border-[#862846] ring-1 ring-[#862846]' : 'border-neutral-200 hover:border-neutral-300'
                        }`}
                    >
                        <div className="flex items-center justify-between">
                            <span className={`flex h-8 w-8 items-center justify-center rounded-lg ${s.tone}`}>{s.icon}</span>
                            <span className="text-2xl font-semibold text-neutral-900">{s.value}</span>
                        </div>
                        <p className="mt-2 text-sm font-medium text-neutral-800">{s.label}</p>
                        <p className="hidden text-xs text-neutral-400 sm:block">{s.hint}</p>
                    </button>
                ))}
            </div>

            {/* ============ Category filter ============ */}
            {categories.length > 1 && (
                <div className="mb-4 flex gap-2 overflow-x-auto pb-1">
                    {['all', ...categories].map((c) => (
                        <button
                            key={c}
                            type="button"
                            onClick={() => setCategory(c)}
                            className={`shrink-0 rounded-full px-3.5 py-1.5 text-xs font-medium ${
                                category === c ? 'bg-[#862846] text-white' : 'border border-neutral-200 bg-white text-neutral-600'
                            }`}
                        >
                            {c === 'all' ? 'All categories' : c}
                        </button>
                    ))}
                </div>
            )}

            {/* ============ Ticket grid ============ */}
            {shown.length === 0 ? (
                <div className="flex flex-col items-center rounded-2xl border border-dashed border-neutral-300 bg-white px-6 py-14 text-center">
                    <span className="mb-3 flex h-12 w-12 items-center justify-center rounded-full bg-neutral-100 text-neutral-400">
                        <Inbox className="h-5 w-5" />
                    </span>
                    <p className="text-sm font-medium text-neutral-700">
                        {tab === 'todo' && 'Nothing waiting for you'}
                        {tab === 'progress' && 'No tasks in progress'}
                        {tab === 'done' && 'No finished tasks yet'}
                    </p>
                    <p className="mt-1 max-w-xs text-xs text-neutral-400">
                        {tab === 'todo' && 'New assignments from the admin will appear here automatically.'}
                        {tab === 'progress' && 'Tap "Start work" on a task to move it here.'}
                        {tab === 'done' && 'Tasks you finish in the last 7 days will show up here.'}
                    </p>
                </div>
            ) : (
                <div className="grid gap-4 md:grid-cols-2 xl:grid-cols-3">
                    {shown.map((t) => (
                        <div
                            key={t.request_id}
                            role="button"
                            tabIndex={0}
                            onClick={() => setViewing(t)}
                            onKeyDown={(e) => e.key === 'Enter' && setViewing(t)}
                            className={`flex cursor-pointer flex-col overflow-hidden rounded-2xl border bg-white transition hover:shadow-md ${
                                t.priority === 'urgent' && t.status !== 'resolved' ? 'border-rose-300' : 'border-neutral-200'
                            }`}
                        >
                            <div className="relative">
                                <Photo src={t.photo_url} className="h-40 w-full" />
                                <div className="absolute left-3 top-3 flex gap-1.5">
                                    {t.category && <Chip className={`bg-white/95 ${categoryStyle[t.category] ?? chipFallback}`}>{t.category}</Chip>}
                                </div>
                                {t.status !== 'resolved' && (
                                    <div className="absolute right-3 top-3">
                                        <Chip
                                            className={
                                                t.priority === 'urgent'
                                                    ? 'border-rose-500 bg-rose-500 text-white'
                                                    : 'border-neutral-200 bg-white/95 text-neutral-600'
                                            }
                                        >
                                            {t.priority === 'urgent' ? 'Urgent' : 'Routine'}
                                        </Chip>
                                    </div>
                                )}
                            </div>

                            <div className="flex flex-1 flex-col p-4">
                                <p className="flex items-center gap-1.5 text-lg font-semibold text-neutral-900">
                                    <DoorOpen className="h-4 w-4 text-[#862846]" /> {roomLabel(t.room_number)}
                                </p>
                                <p className="mt-0.5 flex flex-wrap items-center gap-x-1.5 text-xs text-neutral-400">
                                    <User className="h-3 w-3" /> {t.reporter}
                                    <span>·</span>
                                    <Clock className="h-3 w-3" /> {timeAgo(t.created_at)}
                                </p>
                                <p className="mt-3 line-clamp-3 flex-1 text-sm text-neutral-600">{t.description}</p>
                                <div className="mt-4">{actionButton(t)}</div>
                            </div>
                        </div>
                    ))}
                </div>
            )}

            {/* ============ Detail window (bottom sheet on phones, centered on desktop) ============ */}
            {viewing && (
                <div
                    className="fixed inset-0 z-40 flex items-end justify-center bg-black/50 p-0 sm:items-center sm:p-4"
                    onClick={() => setViewing(null)}
                >
                    <div
                        onClick={(e) => e.stopPropagation()}
                        className="relative max-h-[92vh] w-full overflow-y-auto rounded-t-3xl bg-white sm:max-w-lg sm:rounded-2xl"
                    >
                        <button
                            type="button"
                            onClick={() => setViewing(null)}
                            aria-label="Close"
                            className="absolute right-3 top-3 z-10 rounded-full bg-black/40 p-1.5 text-white hover:bg-black/60"
                        >
                            <X className="h-4 w-4" />
                        </button>

                        <div className="bg-neutral-100">
                            <Photo src={viewing.photo_url} fit="contain" className="max-h-72 min-h-40 w-full" />
                        </div>

                        <div className="p-5">
                            <div className="mb-2 flex flex-wrap items-center gap-1.5">
                                {viewing.category && <Chip className={categoryStyle[viewing.category] ?? chipFallback}>{viewing.category}</Chip>}
                                <Chip
                                    className={
                                        viewing.priority === 'urgent'
                                            ? 'border-rose-200 bg-rose-50 text-rose-600'
                                            : 'border-neutral-200 bg-neutral-50 text-neutral-500'
                                    }
                                >
                                    {viewing.priority === 'urgent' ? 'Urgent' : 'Routine'}
                                </Chip>
                                <Chip
                                    className={
                                        viewing.status === 'resolved'
                                            ? 'border-emerald-200 bg-emerald-50 text-emerald-600'
                                            : viewing.status === 'in_progress'
                                              ? 'border-amber-200 bg-amber-50 text-amber-600'
                                              : 'border-rose-200 bg-rose-50 text-rose-600'
                                    }
                                >
                                    {viewing.status === 'resolved' ? 'Resolved' : viewing.status === 'in_progress' ? 'In progress' : 'New'}
                                </Chip>
                            </div>

                            <h2 className="flex items-center gap-2 text-xl font-semibold text-neutral-900">
                                <DoorOpen className="h-5 w-5 text-[#862846]" /> {roomLabel(viewing.room_number)}
                            </h2>

                            <div className="mt-3 grid grid-cols-2 gap-3 rounded-xl bg-neutral-50 p-3 text-sm">
                                <div>
                                    <p className="text-[10px] uppercase tracking-wide text-neutral-400">Reported by</p>
                                    <p className="font-medium text-neutral-800">{viewing.reporter}</p>
                                </div>
                                <div>
                                    <p className="text-[10px] uppercase tracking-wide text-neutral-400">Reported</p>
                                    <p className="font-medium text-neutral-800">{timeAgo(viewing.created_at)}</p>
                                </div>
                            </div>

                            <p className="mt-4 text-[10px] uppercase tracking-wide text-neutral-400">Description</p>
                            <p className="mt-1 text-sm text-neutral-700">{viewing.description}</p>

                            <div className="mt-5">{actionButton(viewing, true)}</div>
                        </div>
                    </div>
                </div>
            )}

            {/* ============ Confirm resolve ============ */}
            {confirming && (
                <div className="fixed inset-0 z-50 flex items-end justify-center bg-black/60 p-4 sm:items-center">
                    <div className="relative w-full max-w-sm rounded-2xl bg-white p-6 text-center">
                        <button
                            type="button"
                            onClick={() => setConfirming(null)}
                            aria-label="Close"
                            className="absolute right-4 top-4 text-neutral-400 hover:text-neutral-600"
                        >
                            <X className="h-4 w-4" />
                        </button>
                        <div className="mx-auto mb-3 flex h-12 w-12 items-center justify-center rounded-full bg-emerald-500 text-white">
                            <Wrench className="h-5 w-5" />
                        </div>
                        <h2 className="text-base font-semibold text-neutral-900">Mark this task as resolved?</h2>
                        <p className="mt-1 text-sm text-neutral-500">
                            {roomLabel(confirming.room_number)} · {confirming.category ?? 'Maintenance'}. The admin will see it as
                            completed.
                        </p>
                        <div className="mt-5 flex gap-3">
                            <button
                                type="button"
                                onClick={() => setConfirming(null)}
                                className="flex-1 rounded-lg bg-neutral-100 py-2.5 text-sm font-medium text-neutral-700 hover:bg-neutral-200"
                            >
                                Not yet
                            </button>
                            <button
                                type="button"
                                onClick={() =>
                                    act(confirming.request_id, 'resolve', () => {
                                        setConfirming(null);
                                        setViewing(null);
                                    })
                                }
                                disabled={busy === confirming.request_id}
                                className="flex-1 rounded-lg bg-emerald-600 py-2.5 text-sm font-semibold text-white hover:bg-emerald-700 disabled:opacity-60"
                            >
                                {busy === confirming.request_id ? 'Saving...' : 'Yes, resolved'}
                            </button>
                        </div>
                    </div>
                </div>
            )}
        </StaffLayout>
    );
}
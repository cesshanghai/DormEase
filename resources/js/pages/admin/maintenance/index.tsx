import AdminLayout from '@/layouts/admin-layout';
import { Head, router, useForm, usePage } from '@inertiajs/react';
import {
    AlertTriangle,
    Armchair,
    Building2,
    Camera,
    Check,
    CheckCircle2,
    Clock,
    Droplets,
    Paperclip,
    Plus,
    Search,
    ShieldAlert,
    ShieldCheck,
    Sparkles,
    Trash2,
    User,
    UserPlus,
    Wrench,
    X,
    Zap,
} from 'lucide-react';
import { FormEventHandler, ReactNode, useState } from 'react';

interface MaintenanceRequestItem {
    request_id: number;
    category: string | null;
    priority: 'urgent' | 'routine';
    description: string;
    photo_url: string | null;
    status: 'pending' | 'in_progress' | 'resolved';
    reported_by: string | null;
    created_at: string;
    resolved_at: string | null;
    tenant: { tenant_id: number; bed_number?: string | null; user: { full_name: string } } | null;
    room: { room_id: number; room_number: string } | null;
    assignee: { user_id: number; full_name: string; staff_profile?: { position: string } | null } | null;
}

interface RoomOption {
    room_id: number;
    room_number: string;
    tenants: { tenant_id: number; name: string }[];
}

interface StaffOption {
    user_id: number;
    full_name: string;
    position: string | null;
}

interface PageProps {
    auth?: { user?: { full_name?: string } };
    [key: string]: unknown;
}

interface Props {
    requests?: MaintenanceRequestItem[];
    categories?: string[];
    rooms?: RoomOption[];
    staffOptions?: StaffOption[];
    filters?: { search?: string; category?: string };
    counts?: { new: number; in_progress: number; resolved: number };
    status?: string | null;
}

/* ---------------- helpers ---------------- */

const categoryStyle: Record<string, string> = {
    Plumbing: 'bg-rose-50 text-rose-600 border-rose-200',
    Electrical: 'bg-amber-50 text-amber-600 border-amber-200',
    Furniture: 'bg-fuchsia-50 text-fuchsia-600 border-fuchsia-200',
    Cleaning: 'bg-emerald-50 text-emerald-600 border-emerald-200',
};

const categoryIcon: Record<string, ReactNode> = {
    Plumbing: <Droplets className="w-3.5 h-3.5" />,
    Electrical: <Zap className="w-3.5 h-3.5" />,
    Furniture: <Armchair className="w-3.5 h-3.5" />,
    Cleaning: <Sparkles className="w-3.5 h-3.5" />,
};

const statusBadge: Record<string, string> = {
    pending: 'bg-rose-50 text-rose-600',
    in_progress: 'bg-amber-50 text-amber-600',
    resolved: 'bg-emerald-50 text-emerald-600',
};

const statusLabel: Record<string, string> = {
    pending: 'New',
    in_progress: 'In Progress',
    resolved: 'Resolved',
};

const timeAgo = (date: string) => {
    const mins = Math.floor((Date.now() - new Date(date).getTime()) / 60000);
    if (mins < 1) return 'Just now';
    if (mins < 60) return `${mins} mins ago`;
    const hours = Math.floor(mins / 60);
    if (hours < 24) return `${hours}h ago`;
    return `${Math.floor(hours / 24)}d ago`;
};

const completedLabel = (date: string | null) => {
    if (!date) return 'Completed';
    const days = Math.floor((Date.now() - new Date(date).getTime()) / 86400000);
    if (days < 1) return 'Completed today';
    if (days === 1) return 'Completed yesterday';
    return `Completed ${days}d ago`;
};

const formatStamp = (date: string) => {
    const d = new Date(date);
    const time = d.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });
    const isToday = d.toDateString() === new Date().toDateString();
    return isToday ? `Today, ${time}` : `${d.toLocaleDateString([], { month: 'short', day: 'numeric', year: 'numeric' })}, ${time}`;
};

const initials = (name?: string | null) =>
    (name ?? '—')
        .split(' ')
        .filter(Boolean)
        .slice(0, 2)
        .map((p) => p[0])
        .join('')
        .toUpperCase();

// The room value may already read "Room 1", so avoid showing "Room Room 1".
const roomLabel = (room?: string | null) => {
    if (!room) return 'Room —';
    return /^room\b/i.test(room.trim()) ? room.trim() : `Room ${room}`;
};

/**
 * Converts a path stored in the database into a browser-accessible URL.
 * Laravel files stored on the public disk should normally use paths such as
 * `maintenance/example.jpg`, served from `/storage/maintenance/example.jpg`.
 */
const resolvePhotoUrl = (photoUrl: string | null | undefined): string | null => {
    if (!photoUrl) return null;

    const value = photoUrl.trim();
    if (!value) return null;

    // Keep data/blob URLs as they are.
    if (/^(data:|blob:)/i.test(value)) return value;

    // Uploads saved with a full address (e.g. http://192.168.0.236:8000/storage/...) only load on that
    // exact host. Keep just the /storage/... part so it works from any address.
    if (/^https?:\/\//i.test(value)) {
        const i = value.indexOf('/storage/');
        return i !== -1 ? value.slice(i) : value;
    }

    // Normalize paths already beginning with /storage or storage/.
    if (value.startsWith('/storage/')) return value;
    if (value.startsWith('storage/')) return `/${value}`;

    // A database path like maintenance/example.jpg is stored on Laravel's public disk.
    const cleanPath = value.replace(/^\/+/, '').replace(/^public\//, '');
    return `/storage/${cleanPath}`;
};

/** Displays a maintenance photo, or a clear placeholder if it cannot load. */
function MaintenancePhoto({
    src,
    className,
    imageClassName,
}: {
    src: string | null | undefined;
    className: string;
    imageClassName: string;
}) {
    const [failed, setFailed] = useState(false);
    const resolvedSrc = resolvePhotoUrl(src);

    if (!resolvedSrc || failed) {
        return (
            <div className={`${className} flex items-center justify-center bg-neutral-100`}>
                <div className="flex flex-col items-center gap-1 text-neutral-400">
                    <Camera className="w-5 h-5" />
                    <span className="text-[10px]">Photo unavailable</span>
                </div>
            </div>
        );
    }

    return (
        <div className={`${className} overflow-hidden bg-neutral-100`}>
            <img
                src={resolvedSrc}
                alt="Maintenance issue"
                className={imageClassName}
                onError={() => setFailed(true)}
            />
        </div>
    );
}

const reporterLabel = (r: MaintenanceRequestItem) =>
    r.tenant?.user?.full_name ?? r.reported_by ?? 'Staff observation';

const CategoryTag = ({ category }: { category: string }) => (
    <span className={`text-[10px] px-1.5 py-0.5 rounded-full border ${categoryStyle[category] ?? 'bg-neutral-100 text-neutral-600 border-neutral-200'}`}>
        {category}
    </span>
);

/* ---------------- page ---------------- */

export default function MaintenanceIndex({
    requests = [],
    categories = [],
    rooms = [],
    staffOptions = [],
    filters = {},
    counts = { new: 0, in_progress: 0, resolved: 0 },
    status,
}: Props) {
    const [search, setSearch] = useState(filters.search ?? '');
    const [category, setCategory] = useState(filters.category ?? 'all');
    const [logging, setLogging] = useState(false);
    const [viewing, setViewing] = useState<MaintenanceRequestItem | null>(null);
    const [assigning, setAssigning] = useState<MaintenanceRequestItem | null>(null);

    const applyFilters = (s: string, c: string) => {
        router.get('/admin/maintenance', { search: s || undefined, category: c !== 'all' ? c : undefined }, {
            preserveState: true,
            replace: true,
        });
    };

    const columns: { key: MaintenanceRequestItem['status']; label: string; count: number; tag: string; dot: string; badge: string }[] = [
        { key: 'pending', label: 'New', count: counts.new, tag: 'TRIAGE', dot: 'bg-rose-500', badge: 'bg-rose-100 text-rose-600' },
        { key: 'in_progress', label: 'In Progress', count: counts.in_progress, tag: 'ACTIVE CREWS', dot: 'bg-amber-500', badge: 'bg-amber-100 text-amber-600' },
        { key: 'resolved', label: 'Resolved', count: counts.resolved, tag: 'PAST 48H', dot: 'bg-emerald-500', badge: 'bg-emerald-100 text-emerald-600' },
    ];

    return (
        <AdminLayout breadcrumb="Maintenance">
            <Head title="Maintenance Requests" />

            {/* Banner */}
            <div
                className="rounded-2xl p-8 text-white mb-6 flex items-center justify-between"
                style={{ background: 'linear-gradient(120deg, #4a1226 0%, #862846 100%)' }}
            >
                <div>
                    <p className="flex items-center gap-1.5 text-[10px] text-white/70 uppercase tracking-wider mb-2">
                        <Building2 className="w-3.5 h-3.5" /> Tenant Inventory
                    </p>
                    <h1 className="text-2xl font-semibold mb-1">Maintenance Requests</h1>
                    <p className="text-white/70 text-sm max-w-sm">Resolve room issues and repairs submitted by tenants.</p>
                </div>
                <button
                    onClick={() => setLogging(true)}
                    className="flex items-center gap-1.5 px-4 py-2.5 rounded-lg text-white text-sm font-medium shrink-0"
                    style={{ background: 'linear-gradient(90deg, #e8557a 0%, #c23a5f 100%)' }}
                >
                    <Plus className="w-4 h-4" /> Log Work Order
                </button>
            </div>

            {status && <div className="mb-4 rounded-lg bg-emerald-50 text-emerald-700 text-sm px-4 py-2.5">{status}</div>}

            {/* Filter row */}
            <div className="flex flex-wrap items-center gap-2 mb-6 bg-white border border-neutral-200 rounded-xl p-2">
                <div className="relative flex-1 min-w-[200px] max-w-xs">
                    <Search className="absolute left-3 top-1/2 -translate-y-1/2 w-4 h-4 text-neutral-400" />
                    <input
                        value={search}
                        onChange={(e) => setSearch(e.target.value)}
                        onKeyDown={(e) => e.key === 'Enter' && applyFilters(search, category)}
                        placeholder="Search room, tenant, or item..."
                        className="w-full pl-9 pr-3 py-2 rounded-lg bg-neutral-50 text-sm focus:outline-none focus:ring-2 focus:ring-[#862846]"
                    />
                </div>

                <button
                    onClick={() => {
                        setCategory('all');
                        applyFilters(search, 'all');
                    }}
                    className={`text-xs px-3 py-1.5 rounded-full font-medium ${
                        category === 'all' ? 'bg-[#862846] text-white' : 'bg-neutral-100 text-neutral-600'
                    }`}
                >
                    All Requests
                </button>
                {categories.map((c) => (
                    <button
                        key={c}
                        onClick={() => {
                            setCategory(c);
                            applyFilters(search, c);
                        }}
                        className={`flex items-center gap-1 text-xs px-3 py-1.5 rounded-full border ${
                            category === c
                                ? 'bg-[#862846] text-white border-[#862846]'
                                : `${categoryStyle[c] ?? 'bg-neutral-100 text-neutral-600 border-neutral-200'}`
                        }`}
                    >
                        {categoryIcon[c]} {c}
                    </button>
                ))}

                <div className="flex items-center gap-2 ml-auto">
                    <span className="flex items-center gap-1 text-[11px] px-2 py-1 rounded-full bg-rose-50 text-rose-600 border border-rose-200">
                        <span className="w-1.5 h-1.5 rounded-full bg-rose-500" /> {counts.new} New
                    </span>
                    <span className="flex items-center gap-1 text-[11px] px-2 py-1 rounded-full bg-amber-50 text-amber-600 border border-amber-200">
                        <span className="w-1.5 h-1.5 rounded-full bg-amber-500" /> {counts.in_progress} In Progress
                    </span>
                    <span className="flex items-center gap-1 text-[11px] px-2 py-1 rounded-full bg-emerald-50 text-emerald-600 border border-emerald-200">
                        <span className="w-1.5 h-1.5 rounded-full bg-emerald-500" /> {counts.resolved} Resolved
                    </span>
                </div>
            </div>

            {/* Kanban */}
            <div className="grid grid-cols-1 md:grid-cols-3 gap-4">
                {columns.map((col) => {
                    const items = requests.filter((r) => r.status === col.key);
                    return (
                        <div key={col.key} className="bg-neutral-50 rounded-2xl border border-neutral-200 p-4">
                            <div className="flex items-center justify-between mb-3">
                                <div className="flex items-center gap-1.5 text-sm font-semibold text-neutral-800">
                                    <span className={`w-2 h-2 rounded-full ${col.dot}`} />
                                    {col.label}
                                    <span className={`text-[10px] px-1.5 rounded-full font-semibold ${col.badge}`}>{col.count}</span>
                                </div>
                                <span className="text-[10px] text-neutral-400 uppercase tracking-wide">{col.tag}</span>
                            </div>

                            <div className="space-y-3 max-h-[640px] overflow-y-auto">
                                {items.map((r) => (
                                    <button
                                        key={r.request_id}
                                        onClick={() => setViewing(r)}
                                        className="w-full text-left bg-white rounded-xl border border-neutral-200 p-3 hover:border-[#862846]/40 hover:shadow-sm transition"
                                    >
                                        <div className="flex gap-3">
                                            <MaintenancePhoto
                                                src={r.photo_url}
                                                className="w-14 h-14 rounded-lg shrink-0"
                                                imageClassName="w-full h-full object-cover"
                                            />
                                            <div className="flex-1 min-w-0">
                                                <div className="flex items-center justify-between gap-1.5 mb-1">
                                                    {r.category ? <CategoryTag category={r.category} /> : <span />}
                                                    {r.status === 'resolved' ? (
                                                        <span className="text-[10px] px-1.5 py-0.5 rounded-full bg-emerald-50 text-emerald-600 border border-emerald-200">
                                                            Resolved
                                                        </span>
                                                    ) : (
                                                        <span
                                                            className={`text-[10px] px-1.5 py-0.5 rounded-full border ${
                                                                r.priority === 'urgent'
                                                                    ? 'bg-rose-50 text-rose-600 border-rose-200'
                                                                    : 'bg-neutral-50 text-neutral-500 border-neutral-200'
                                                            }`}
                                                        >
                                                            {r.priority === 'urgent' ? 'Urgent' : 'Routine'}
                                                        </span>
                                                    )}
                                                </div>
                                                <p className="text-sm font-semibold text-neutral-900 truncate">
                                                    {roomLabel(r.room?.room_number)}
                                                    <span className="text-neutral-400 font-normal"> · {reporterLabel(r)}</span>
                                                </p>
                                            </div>
                                        </div>

                                        <p className="text-xs text-neutral-600 mt-2 line-clamp-2">{r.description}</p>

                                        <div className="flex items-center justify-between mt-3 pt-2 border-t border-neutral-100">
                                            {r.status === 'resolved' ? (
                                                <span className="flex items-center gap-1 text-[11px] text-emerald-600">
                                                    <CheckCircle2 className="w-3.5 h-3.5" /> {completedLabel(r.resolved_at)}
                                                </span>
                                            ) : r.status === 'in_progress' ? (
                                                <span className="flex items-center gap-1 text-[11px] text-amber-600">
                                                    <Wrench className="w-3 h-3" /> In Repair
                                                </span>
                                            ) : (
                                                <span className="flex items-center gap-1 text-[11px] text-neutral-400">
                                                    <Clock className="w-3 h-3" /> {timeAgo(r.created_at)}
                                                </span>
                                            )}

                                            {r.status === 'pending' && (
                                                <span className="flex items-center gap-1 text-[11px] text-[#862846] font-medium">
                                                    <UserPlus className="w-3 h-3" /> Unassigned
                                                </span>
                                            )}
                                            {r.status === 'in_progress' && (
                                                <span className="flex items-center gap-1.5 text-[11px] text-neutral-700 bg-neutral-100 rounded-full pl-0.5 pr-2 py-0.5">
                                                    <span className="w-4 h-4 rounded-full bg-[#862846] text-white flex items-center justify-center text-[8px] font-semibold">
                                                        {initials(r.assignee?.full_name)}
                                                    </span>
                                                    {r.assignee?.full_name ?? '—'}
                                                    {r.assignee?.staff_profile?.position ? ` (${r.assignee.staff_profile.position})` : ''}
                                                </span>
                                            )}
                                            {r.status === 'resolved' && (
                                                <span className="text-[11px] text-neutral-400">By {r.assignee?.full_name ?? '—'}</span>
                                            )}
                                        </div>
                                    </button>
                                ))}
                                {items.length === 0 && <p className="text-center text-xs text-neutral-400 py-6">No requests here.</p>}
                            </div>
                        </div>
                    );
                })}
            </div>

            {logging && <LogWorkOrderModal categories={categories} rooms={rooms} staffOptions={staffOptions} onClose={() => setLogging(false)} />}

            {viewing && (
                <TicketDetailModal request={viewing} onClose={() => setViewing(null)} onChangeAssignee={() => setAssigning(viewing)} />
            )}

            {assigning && (
                <AssignModal
                    request={assigning}
                    staffOptions={staffOptions}
                    onClose={() => {
                        setAssigning(null);
                        setViewing(null);
                    }}
                />
            )}
        </AdminLayout>
    );
}

/* ---------------- Log Work Order ---------------- */

function LogWorkOrderModal({
    categories,
    rooms,
    staffOptions,
    onClose,
}: {
    categories: string[];
    rooms: RoomOption[];
    staffOptions: StaffOption[];
    onClose: () => void;
}) {
    const page = usePage<PageProps>();
    const authName = page.props.auth?.user?.full_name ?? 'Staff';

    const { data, setData, post, processing, errors } = useForm({
        room_id: '',
        tenant_id: '',
        category: categories[0] ?? '',
        priority: 'routine',
        description: '',
        photo: null as File | null,
        assigned_to: '',
    });

    const selectedRoom = rooms.find((r) => String(r.room_id) === data.room_id);

    const submit: FormEventHandler = (e) => {
        e.preventDefault();
        post('/admin/maintenance', { forceFormData: true, preserveScroll: true, onSuccess: () => onClose() });
    };

    const input = 'w-full px-3 py-2.5 rounded-lg border border-neutral-300 text-sm focus:outline-none focus:ring-2 focus:ring-[#862846]';
    const label = 'block text-sm font-medium text-neutral-800 mb-1.5';
    const err = (msg?: string) => msg && <p className="text-rose-500 text-xs mt-1">{msg}</p>;

    return (
        <div className="fixed inset-0 bg-black/40 flex items-center justify-center p-4 z-50">
            <div className="bg-white rounded-2xl w-full max-w-lg p-6 max-h-[92vh] overflow-y-auto">
                <div className="flex items-start justify-between mb-2">
                    <div className="flex items-center gap-3">
                        <div className="w-9 h-9 rounded-lg bg-[#862846] text-white flex items-center justify-center">
                            <Wrench className="w-4 h-4" />
                        </div>
                        <div>
                            <h2 className="text-base font-semibold text-neutral-900 leading-tight">Log Work Order</h2>
                            <p className="text-[10px] text-rose-500 font-semibold uppercase tracking-wide">Maintenance Ticketing</p>
                        </div>
                    </div>
                    <button onClick={onClose} className="text-neutral-400 hover:text-neutral-600">
                        <X className="w-4 h-4" />
                    </button>
                </div>
                <p className="text-xs text-neutral-500 mb-5">
                    Use this to log an issue that wasn't reported through a tenant's app — staff observations, walk-in reports, or
                    scheduled upkeep.
                </p>

                <form onSubmit={submit} className="space-y-4">
                    <div>
                        <label className={label}>Location / Unit *</label>
                        <select
                            value={data.room_id}
                            onChange={(e) => setData({ ...data, room_id: e.target.value, tenant_id: '' })}
                            className={input}
                        >
                            <option value="">Select room</option>
                            {rooms.map((r) => (
                                <option key={r.room_id} value={r.room_id}>
                                    {roomLabel(r.room_number)}
                                </option>
                            ))}
                        </select>
                        {err(errors.room_id)}
                    </div>

                    <div>
                        <label className={label}>Reported By *</label>
                        <select value={data.tenant_id} onChange={(e) => setData('tenant_id', e.target.value)} className={input}>
                            <option value="">Staff observation (Internal - {authName})</option>
                            {selectedRoom?.tenants.map((t) => (
                                <option key={t.tenant_id} value={t.tenant_id}>
                                    Reported by {t.name}
                                </option>
                            ))}
                        </select>
                    </div>

                    <div>
                        <label className={label}>Category *</label>
                        <div className="grid grid-cols-4 gap-2">
                            {categories.map((c) => (
                                <button
                                    key={c}
                                    type="button"
                                    onClick={() => setData('category', c)}
                                    className={`flex items-center justify-center gap-1 py-2 rounded-full border text-xs font-medium ${
                                        data.category === c
                                            ? 'border-[#862846] ring-1 ring-[#862846] ' + (categoryStyle[c]?.split(' ').slice(0, 2).join(' ') ?? '')
                                            : categoryStyle[c] ?? 'border-neutral-300 text-neutral-600'
                                    }`}
                                >
                                    {categoryIcon[c]} {c}
                                </button>
                            ))}
                        </div>
                        {err(errors.category)}
                    </div>

                    <div>
                        <label className={label}>Priority Level *</label>
                        <div className="grid grid-cols-2 gap-3">
                            <button
                                type="button"
                                onClick={() => setData('priority', 'urgent')}
                                className={`text-left p-3 rounded-xl border ${
                                    data.priority === 'urgent' ? 'border-rose-400 bg-rose-50/60' : 'border-neutral-300'
                                }`}
                            >
                                <div className="flex items-start gap-2">
                                    <span
                                        className={`mt-0.5 w-3.5 h-3.5 rounded-full border flex items-center justify-center shrink-0 ${
                                            data.priority === 'urgent' ? 'border-rose-500' : 'border-neutral-300'
                                        }`}
                                    >
                                        {data.priority === 'urgent' && <span className="w-1.5 h-1.5 rounded-full bg-rose-500" />}
                                    </span>
                                    <div className="flex-1">
                                        <div className="flex items-center justify-between">
                                            <span className="text-sm font-semibold text-rose-600">Urgent</span>
                                            <span className="text-[9px] px-1.5 py-0.5 rounded bg-rose-100 text-rose-600 font-semibold">CRITICAL</span>
                                        </div>
                                        <p className="text-[11px] text-neutral-500 mt-1">Target resolution: &lt;3 Hours</p>
                                    </div>
                                </div>
                            </button>
                            <button
                                type="button"
                                onClick={() => setData('priority', 'routine')}
                                className={`text-left p-3 rounded-xl border ${
                                    data.priority === 'routine' ? 'border-[#862846] bg-rose-50/40' : 'border-neutral-300'
                                }`}
                            >
                                <div className="flex items-start gap-2">
                                    <span
                                        className={`mt-0.5 w-3.5 h-3.5 rounded-full border flex items-center justify-center shrink-0 ${
                                            data.priority === 'routine' ? 'border-[#862846]' : 'border-neutral-300'
                                        }`}
                                    >
                                        {data.priority === 'routine' && <span className="w-1.5 h-1.5 rounded-full bg-[#862846]" />}
                                    </span>
                                    <div className="flex-1">
                                        <div className="flex items-center justify-between">
                                            <span className="text-sm font-semibold text-neutral-700">Routine</span>
                                            <span className="text-[9px] px-1.5 py-0.5 rounded bg-neutral-100 text-neutral-600 font-semibold">STANDARD</span>
                                        </div>
                                        <p className="text-[11px] text-neutral-500 mt-1">Scheduled during workday</p>
                                    </div>
                                </div>
                            </button>
                        </div>
                    </div>

                    <div>
                        <div className="flex items-center justify-between">
                            <label className={label}>Issue Details *</label>
                            <span className="text-[10px] text-rose-400 mb-1.5">Specifics help faster diagnosis</span>
                        </div>
                        <textarea
                            value={data.description}
                            onChange={(e) => setData('description', e.target.value)}
                            rows={3}
                            placeholder="Describe the issue..."
                            className={input}
                        />
                        {err(errors.description)}
                    </div>

                    <div>
                        <div className="flex items-center justify-between">
                            <label className={label}>
                                Attach Inspection Photo <span className="text-neutral-400 font-normal">(Optional)</span>
                            </label>
                            <span className="text-[10px] text-rose-500 font-medium mb-1.5">JPG, PNG max 5MB</span>
                        </div>
                        <label className="flex items-center justify-between gap-2 bg-neutral-50 border border-neutral-200 rounded-lg px-3 py-2.5 text-xs text-neutral-500 cursor-pointer hover:bg-neutral-100">
                            <span className="flex items-center gap-2 min-w-0">
                                <span className="w-8 h-8 rounded-md bg-rose-50 text-rose-500 flex items-center justify-center shrink-0">
                                    <Camera className="w-4 h-4" />
                                </span>
                                <span className="min-w-0">
                                    <span className="block text-neutral-700 font-medium truncate">
                                        {data.photo ? data.photo.name : 'Drop photo here or browse'}
                                    </span>
                                    <span className="block text-[10px] text-neutral-400">Document condition before dispatch</span>
                                </span>
                            </span>
                            <span className="text-[#862846] font-medium flex items-center gap-1 px-2.5 py-1 rounded-md bg-white border border-neutral-200 shrink-0">
                                <Paperclip className="w-3 h-3" /> Upload
                            </span>
                            <input type="file" accept="image/*" className="hidden" onChange={(e) => setData('photo', e.target.files?.[0] ?? null)} />
                        </label>
                        {err(errors.photo)}
                    </div>

                    <div>
                        <label className={label}>Assign Personnel</label>
                        <select value={data.assigned_to} onChange={(e) => setData('assigned_to', e.target.value)} className={input}>
                            <option value="">Unassigned</option>
                            {staffOptions.map((s) => (
                                <option key={s.user_id} value={s.user_id}>
                                    {s.full_name} {s.position ? `(${s.position})` : ''}
                                </option>
                            ))}
                        </select>
                    </div>

                    <div className="flex items-center justify-between pt-3 border-t border-neutral-100">
                        <p className="text-[11px] text-neutral-400 flex items-center gap-1">
                            <ShieldCheck className="w-3.5 h-3.5" /> Instant staff SMS notification
                        </p>
                        <div className="flex items-center gap-2">
                            <button type="button" onClick={onClose} className="py-2.5 px-4 text-sm text-neutral-600">
                                Cancel
                            </button>
                            <button
                                type="submit"
                                disabled={processing}
                                className="flex items-center gap-1.5 py-2.5 px-4 rounded-lg text-white text-sm font-medium disabled:opacity-60"
                                style={{ background: 'linear-gradient(90deg, #b3395a 0%, #862846 100%)' }}
                            >
                                <Wrench className="w-4 h-4" />
                                {processing ? 'Saving...' : 'Log Work Order'}
                            </button>
                        </div>
                    </div>
                </form>
            </div>
        </div>
    );
}

/* ---------------- Ticket Detail ---------------- */

function TicketDetailModal({
    request,
    onClose,
    onChangeAssignee,
}: {
    request: MaintenanceRequestItem;
    onClose: () => void;
    onChangeAssignee: () => void;
}) {
    const [processing, setProcessing] = useState(false);
    const [confirmingDelete, setConfirmingDelete] = useState(false);

    const resolve = () => {
        router.post(`/admin/maintenance/${request.request_id}/resolve`, {}, {
            preserveScroll: true,
            onStart: () => setProcessing(true),
            onFinish: () => setProcessing(false),
            onSuccess: () => onClose(),
        });
    };

    // Timeline built only from real fields
    const events: { title: string; note: string; time?: string | null; done: boolean }[] = [
        {
            title: 'Ticket Reported',
            note: request.tenant
                ? `Submitted by ${request.tenant.user?.full_name ?? 'tenant'} via Tenant Mobile App`
                : `Logged by ${request.reported_by ?? 'staff'} (staff observation)`,
            time: request.created_at,
            done: true,
        },
    ];
    if (request.assignee) {
        events.push({ title: 'Assigned', note: `Dispatched to ${request.assignee.full_name}`, done: true });
    }
    events.push(
        request.status === 'resolved'
            ? { title: 'Resolved', note: 'Work completed and signed off', time: request.resolved_at, done: true }
            : { title: 'Resolved', note: 'Awaiting physical inspection and sign-off', done: false },
    );

    const fileName = request.photo_url?.split('/').pop();
    const meta = 'text-[10px] text-neutral-400 uppercase tracking-wide mb-1';

    return (
        <>
            <div className="fixed inset-0 bg-black/40 flex items-center justify-center p-4 z-50">
                <div className="bg-white rounded-2xl w-full max-w-md overflow-hidden max-h-[92vh] overflow-y-auto">
                    <div className="p-5 pb-3 flex items-start justify-between">
                        <div className="flex items-center gap-2">
                            <Wrench className="w-4 h-4 text-[#862846]" />
                            <h2 className="text-base font-semibold text-neutral-900">{roomLabel(request.room?.room_number)}</h2>
                            {request.category && <CategoryTag category={request.category} />}
                            {request.priority === 'urgent' && (
                                <span className="text-[10px] px-1.5 py-0.5 rounded-full bg-rose-50 text-rose-600 border border-rose-200">Urgent</span>
                            )}
                        </div>
                        <button onClick={onClose} className="text-neutral-400 hover:text-neutral-600">
                            <X className="w-4 h-4" />
                        </button>
                    </div>

                    <div className="px-5 pb-5">
                        {request.photo_url && (
                            <div className="relative mb-4 rounded-xl overflow-hidden">
                                <MaintenancePhoto
                                    src={request.photo_url}
                                    className="w-full h-40 rounded-xl"
                                    imageClassName="w-full h-40 object-cover"
                                />
                                <span className="absolute bottom-2 left-2 flex items-center gap-1 text-[10px] bg-white/90 text-neutral-700 px-2 py-0.5 rounded-full">
                                    <Camera className="w-3 h-3" /> Attached by {request.tenant ? 'Tenant' : 'Staff'}
                                </span>
                                {fileName && (
                                    <span className="absolute bottom-2 right-2 text-[10px] bg-black/50 text-white px-2 py-0.5 rounded-full max-w-[45%] truncate">
                                        {fileName}
                                    </span>
                                )}
                            </div>
                        )}

                        <div className="grid grid-cols-2 gap-x-4 gap-y-4 rounded-xl bg-neutral-50 border border-neutral-200 p-4 mb-4">
                            <div>
                                <p className={meta}>Reported by</p>
                                <p className="flex items-center gap-1.5 text-sm font-medium text-neutral-800">
                                    <User className="w-3.5 h-3.5 text-neutral-400" /> {reporterLabel(request)}
                                </p>
                                <p className="text-[11px] text-neutral-400 ml-5">
                                    {request.tenant ? `Tenant${request.tenant.bed_number ? ` · Bed ${request.tenant.bed_number}` : ''}` : 'Staff'}
                                </p>
                            </div>
                            <div>
                                <p className={meta}>Status</p>
                                <span className={`inline-flex items-center gap-1 text-[11px] px-2 py-0.5 rounded-full ${statusBadge[request.status]}`}>
                                    <span className="w-1.5 h-1.5 rounded-full bg-current" /> {statusLabel[request.status]}
                                </span>
                                <p className="text-[11px] text-neutral-400 mt-1">
                                    {request.status === 'pending' && 'Awaiting assignment'}
                                    {request.status === 'in_progress' && 'Dispatched for inspection'}
                                    {request.status === 'resolved' && completedLabel(request.resolved_at)}
                                </p>
                            </div>
                            <div>
                                <p className={meta}>Unit assignment</p>
                                <p className="flex items-center gap-1.5 text-sm font-medium text-neutral-800">
                                    <Building2 className="w-3.5 h-3.5 text-neutral-400" /> {roomLabel(request.room?.room_number)}
                                </p>
                            </div>
                            <div>
                                <p className={meta}>Logged timestamp</p>
                                <p className="flex items-center gap-1.5 text-sm font-medium text-neutral-800">
                                    <Clock className="w-3.5 h-3.5 text-neutral-400" /> {formatStamp(request.created_at)}
                                </p>
                                <p className="text-[11px] text-neutral-400 ml-5">{timeAgo(request.created_at)}</p>
                            </div>
                        </div>

                        <div className="mb-4">
                            <div className="flex items-center justify-between mb-1.5">
                                <p className="text-[10px] text-neutral-400 uppercase tracking-wide">Description</p>
                                <span className="text-[10px] text-neutral-500">
                                    Priority: {request.priority === 'urgent' ? 'Urgent' : 'Routine'}
                                </span>
                            </div>
                            <p className="text-sm text-neutral-700 rounded-lg bg-neutral-50 border border-neutral-200 p-3">{request.description}</p>
                        </div>

                        <div className="mb-4">
                            <p className="text-[10px] text-neutral-400 uppercase tracking-wide mb-1.5">Assigned to</p>
                            <div className="flex items-center justify-between rounded-xl border border-neutral-200 p-3">
                                <div className="flex items-center gap-2.5">
                                    <div className="w-9 h-9 rounded-full bg-rose-100 text-[#862846] flex items-center justify-center text-xs font-semibold">
                                        {initials(request.assignee?.full_name)}
                                    </div>
                                    <div>
                                        <p className="text-sm font-medium text-neutral-800">{request.assignee?.full_name ?? 'Unassigned'}</p>
                                        <p className="text-xs text-neutral-400">{request.assignee?.staff_profile?.position ?? '—'}</p>
                                    </div>
                                </div>
                                <button onClick={onChangeAssignee} className="text-xs text-[#862846] font-medium hover:underline">
                                    {request.assignee ? 'Change' : 'Assign'}
                                </button>
                            </div>
                        </div>

                        <div className="mb-5">
                            <div className="flex items-center justify-between mb-2">
                                <p className="text-[10px] text-neutral-400 uppercase tracking-wide">Activity &amp; Status History</p>
                                <span className="text-[10px] text-neutral-400">{events.length} Events</span>
                            </div>
                            <div>
                                {events.map((ev, i) => (
                                    <div key={i} className="flex gap-3">
                                        <div className="flex flex-col items-center">
                                            <span className={`w-2.5 h-2.5 rounded-full mt-1 ${ev.done ? 'bg-emerald-500' : 'bg-neutral-300'}`} />
                                            {i < events.length - 1 && <span className="w-px flex-1 bg-neutral-200 my-1" />}
                                        </div>
                                        <div className="pb-3">
                                            <p className={`text-sm font-medium ${ev.done ? 'text-neutral-800' : 'text-neutral-400'}`}>
                                                {ev.title}
                                                {ev.time && <span className="text-[11px] text-neutral-400 font-normal"> · {timeAgo(ev.time)}</span>}
                                                {!ev.done && <span className="text-[11px] text-neutral-400 font-normal"> · Pending</span>}
                                            </p>
                                            <p className="text-xs text-neutral-400">{ev.note}</p>
                                        </div>
                                    </div>
                                ))}
                            </div>
                        </div>

                        <div className="flex items-center justify-between pt-3 border-t border-neutral-100">
                            <button
                                onClick={() => setConfirmingDelete(true)}
                                className="flex items-center gap-1.5 text-xs text-rose-500 font-medium hover:underline"
                            >
                                <Trash2 className="w-3.5 h-3.5" /> Delete Ticket
                            </button>
                            <div className="flex items-center gap-2">
                                <button onClick={onClose} className="py-2 px-3 text-xs text-neutral-600">
                                    Close
                                </button>
                                {request.status !== 'resolved' && (
                                    <button
                                        onClick={resolve}
                                        disabled={processing}
                                        className="flex items-center gap-1.5 py-2 px-3 rounded-lg text-white text-xs font-medium disabled:opacity-60"
                                        style={{ background: 'linear-gradient(90deg, #b3395a 0%, #862846 100%)' }}
                                    >
                                        <Check className="w-3.5 h-3.5" />
                                        {processing ? 'Saving...' : 'Mark as Resolved'}
                                    </button>
                                )}
                            </div>
                        </div>
                    </div>
                </div>
            </div>

            {confirmingDelete && (
                <DeleteTicketModal
                    request={request}
                    onCancel={() => setConfirmingDelete(false)}
                    onDeleted={() => {
                        setConfirmingDelete(false);
                        onClose();
                    }}
                />
            )}
        </>
    );
}

/* ---------------- Delete Ticket (styled confirmation) ---------------- */

function DeleteTicketModal({
    request,
    onCancel,
    onDeleted,
}: {
    request: MaintenanceRequestItem;
    onCancel: () => void;
    onDeleted: () => void;
}) {
    const [processing, setProcessing] = useState(false);

    const confirmDelete = () => {
        router.delete(`/admin/maintenance/${request.request_id}`, {
            preserveScroll: true,
            onStart: () => setProcessing(true),
            onFinish: () => setProcessing(false),
            onSuccess: () => onDeleted(),
        });
    };

    return (
        <div className="fixed inset-0 bg-black/60 flex items-center justify-center p-4 z-[70]">
            <div className="relative bg-white rounded-2xl w-full max-w-md p-6">
                <button onClick={onCancel} aria-label="Close" className="absolute top-4 right-4 text-neutral-400 hover:text-neutral-600">
                    <X className="w-4 h-4" />
                </button>

                <div className="flex items-start gap-3 mb-4">
                    <div className="w-10 h-10 rounded-full bg-rose-50 text-rose-600 flex items-center justify-center shrink-0">
                        <Trash2 className="w-5 h-5" />
                    </div>
                    <div>
                        <h2 className="text-base font-semibold text-neutral-900">Delete Maintenance Ticket?</h2>
                        <p className="text-sm text-neutral-500">
                            Are you sure you want to permanently delete this ticket for {roomLabel(request.room?.room_number)}?
                        </p>
                    </div>
                </div>

                <div className="flex items-start gap-2 rounded-lg bg-rose-50 border border-rose-100 p-3 text-xs text-rose-700 mb-4">
                    <AlertTriangle className="w-3.5 h-3.5 shrink-0 mt-0.5" />
                    This action cannot be undone. The ticket, its photo and its status history will be removed, and the board
                    counts will update immediately.
                </div>

                <div className="rounded-lg border border-neutral-200 p-3 text-sm mb-5">
                    <p className="text-xs text-neutral-400 mb-2">TARGET TICKET</p>
                    <div className="flex gap-3">
                        <MaintenancePhoto
                            src={request.photo_url}
                            className="w-12 h-12 rounded-lg shrink-0"
                            imageClassName="w-full h-full object-cover"
                        />
                        <div className="min-w-0 flex-1">
                            <div className="flex items-center justify-between gap-2">
                                <p className="font-medium text-neutral-800 truncate">
                                    {roomLabel(request.room?.room_number)}
                                    <span className="text-neutral-400 font-normal"> · {reporterLabel(request)}</span>
                                </p>
                                {request.category && <CategoryTag category={request.category} />}
                            </div>
                            <p className="text-xs text-neutral-500 line-clamp-2 mt-0.5">{request.description}</p>
                            <p className="text-[11px] text-neutral-400 mt-1">
                                {statusLabel[request.status]} · {timeAgo(request.created_at)}
                            </p>
                        </div>
                    </div>
                </div>

                <div className="flex gap-3">
                    <button
                        onClick={onCancel}
                        disabled={processing}
                        className="flex-1 py-2.5 rounded-lg bg-neutral-100 text-sm font-medium text-neutral-700 hover:bg-neutral-200 disabled:opacity-60"
                    >
                        Cancel
                    </button>
                    <button
                        onClick={confirmDelete}
                        disabled={processing}
                        className="flex-1 flex items-center justify-center gap-1.5 py-2.5 rounded-lg bg-red-700 text-white text-sm font-medium hover:bg-red-800 disabled:opacity-60"
                    >
                        <Trash2 className="w-4 h-4" />
                        {processing ? 'Deleting...' : 'Delete Ticket'}
                    </button>
                </div>

                <p className="flex items-center gap-1 text-xs text-neutral-400 mt-3">
                    <ShieldAlert className="w-3 h-3" /> Deletion is logged to server logs
                </p>
            </div>
        </div>
    );
}

/* ---------------- Assign / Change Personnel ---------------- */

function AssignModal({
    request,
    staffOptions,
    onClose,
}: {
    request: MaintenanceRequestItem;
    staffOptions: StaffOption[];
    onClose: () => void;
}) {
    const { data, setData, post, processing, errors } = useForm({ assigned_to: '' });

    const submit: FormEventHandler = (e) => {
        e.preventDefault();
        post(`/admin/maintenance/${request.request_id}/assign`, { preserveScroll: true, onSuccess: () => onClose() });
    };

    return (
        <div className="fixed inset-0 bg-black/60 flex items-center justify-center p-4 z-[60]">
            <div className="relative bg-white rounded-2xl w-full max-w-sm p-6">
                <button onClick={onClose} className="absolute top-4 right-4 text-neutral-400 hover:text-neutral-600">
                    <X className="w-4 h-4" />
                </button>
                <h2 className="text-base font-semibold text-neutral-900 mb-1">Assign Staff</h2>
                <p className="text-sm text-neutral-500 mb-4">{roomLabel(request.room?.room_number)}</p>

                <form onSubmit={submit}>
                    <select
                        value={data.assigned_to}
                        onChange={(e) => setData('assigned_to', e.target.value)}
                        className="w-full px-3 py-2 rounded-lg border border-neutral-300 text-sm mb-4 focus:outline-none focus:ring-2 focus:ring-[#862846]"
                    >
                        <option value="">Select staff</option>
                        {staffOptions.map((s) => (
                            <option key={s.user_id} value={s.user_id}>
                                {s.full_name} {s.position ? `(${s.position})` : ''}
                            </option>
                        ))}
                    </select>
                    {errors.assigned_to && <p className="text-rose-500 text-xs -mt-3 mb-3">{errors.assigned_to}</p>}

                    <div className="flex gap-3">
                        <button type="button" onClick={onClose} className="flex-1 py-2.5 rounded-lg border border-neutral-300 text-sm text-neutral-600">
                            Cancel
                        </button>
                        <button
                            type="submit"
                            disabled={processing}
                            className="flex-1 py-2.5 rounded-lg text-white text-sm font-medium disabled:opacity-60"
                            style={{ background: 'linear-gradient(90deg, #b3395a 0%, #862846 100%)' }}
                        >
                            {processing ? 'Assigning...' : 'Assign'}
                        </button>
                    </div>
                </form>
            </div>
        </div>
    );
}
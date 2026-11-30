import AdminLayout from '@/layouts/admin-layout';
import { Head, router, useForm } from '@inertiajs/react';
import {
    AlertCircle,
    BedDouble,
    Check,
    ClipboardCheck,
    Copy,
    DoorOpen,
    KeyRound,
    Pencil,
    Plus,
    Printer,
    Search,
    Trash2,
    Users,
    X,
} from 'lucide-react';
import { FormEventHandler, useEffect, useRef, useState } from 'react';

interface Tenant {
    tenant_id: number;
    room_id: number | null;
    bed_number: string | null;
    address: string | null;
    emergency_contact: string | null;
    emergency_contact_name: string | null;
    emergency_contact_relationship: string | null;
    emergency_contact_number: string | null;
    move_in_date: string | null;
    status: 'active' | 'pending' | 'inactive';
    user: { full_name: string; username: string; contact_number: string | null };
    room: { room_id: number; room_number: string } | null;
}

interface RoomOption {
    room_id: number;
    room_number: string;
    capacity: number;
    status: string;
    free: number;
    taken_beds?: string[]; // bed labels already used in this room (sent by the controller)
}

interface Credentials {
    full_name: string;
    username: string;
    password: string;
}

interface Props {
    tenants: {
        data: Tenant[];
        total: number;
        links: { url: string | null; label: string; active: boolean }[];
    };
    rooms: RoomOption[];
    filters: { search?: string; room?: string; status?: string };
    summary: {
        total_capacity: number;
        rooms_configured: number;
        active: number;
        occupancy_rate: number;
        pending: number;
        available_slots: number;
    };
    status?: string | null;
    credentials?: Credentials | null;
}

const statusStyle: Record<string, string> = {
    active: 'bg-emerald-50 text-emerald-600',
    pending: 'bg-amber-50 text-amber-600',
    inactive: 'bg-neutral-100 text-neutral-500',
};

/* ---------------- Dropdown options ---------------- */

const RELATIONSHIPS = [
    'Mother',
    'Father',
    'Sister',
    'Brother',
    'Grandmother',
    'Grandfather',
    'Aunt',
    'Uncle',
    'Cousin',
    'Spouse',
    'Guardian',
    'Friend',
    'Other',
];

/** Bed labels for a room: A, B, C ... (one per capacity slot). */
const bedLabels = (capacity: number) =>
    Array.from({ length: Math.max(capacity, 0) }, (_, i) => (i < 26 ? String.fromCharCode(65 + i) : String(i + 1)));

const sameBed = (a: string, b: string) => a.trim().toLowerCase() === b.trim().toLowerCase();

interface GeoItem {
    code: string;
    name: string;
    isRegion?: boolean;
}

// Province / city / barangay lists come from our own Laravel endpoints (which cache the PSGC data).
const geoCache: Record<string, GeoItem[]> = {};
const loadGeo = async (url: string): Promise<GeoItem[]> => {
    if (geoCache[url]) return geoCache[url];
    const res = await fetch(url, { headers: { Accept: 'application/json' }, credentials: 'same-origin' });
    if (!res.ok) throw new Error('Could not load address list');
    const items: GeoItem[] = await res.json();
    geoCache[url] = items;
    return items;
};

const initials = (name: string) =>
    name
        .split(' ')
        .filter(Boolean)
        .slice(0, 2)
        .map((p) => p[0])
        .join('')
        .toUpperCase();

const suggestUsername = (name: string) =>
    name
        .toLowerCase()
        .normalize('NFD')
        .replace(/[\u0300-\u036f]/g, '')
        .split(/\s+/)
        .filter(Boolean)
        .slice(0, 2)
        .join('.')
        .replace(/[^a-z0-9.]/g, '');

/**
 * Reads the separate emergency contact fields. Older tenants only have the
 * single text "Gloria Cruz (Aunt) - 09**********", so we split that for them.
 */
const parseEmergency = (t: Tenant | null) => {
    if (!t) return { name: '', relationship: '', number: '' };

    if (t.emergency_contact_name || t.emergency_contact_number) {
        return {
            name: t.emergency_contact_name ?? '',
            relationship: t.emergency_contact_relationship ?? '',
            number: t.emergency_contact_number ?? '',
        };
    }

    const raw = (t.emergency_contact ?? '').trim();
    if (!raw) return { name: '', relationship: '', number: '' };

    if (/^[+\d][\d\s-]*$/.test(raw)) return { name: '', relationship: '', number: raw };

    const m = raw.match(/^(.*?)(?:\s*\(([^)]*)\))?\s*[-–]\s*([+\d][\d\s-]*)$/);
    if (m) return { name: m[1].trim(), relationship: (m[2] ?? '').trim(), number: m[3].trim() };

    return { name: raw, relationship: '', number: '' };
};

export default function TenantsIndex({ tenants, rooms, filters, summary, status, credentials }: Props) {
    const [search, setSearch] = useState(filters.search ?? '');
    const [roomFilter, setRoomFilter] = useState(filters.room ?? 'all');
    const [statusFilter, setStatusFilter] = useState(filters.status ?? 'all');
    const [modal, setModal] = useState<{ open: boolean; tenant: Tenant | null }>({ open: false, tenant: null });
    const [creds, setCreds] = useState<Credentials | null>(credentials ?? null);
    const [deleting, setDeleting] = useState<Tenant | null>(null);
    const [resetting, setResetting] = useState<Tenant | null>(null);

    useEffect(() => {
        setCreds(credentials ?? null);
    }, [credentials]);

    const applyFilters = (s: string, r: string, st: string) => {
        router.get(
            '/admin/tenants',
            {
                search: s || undefined,
                room: r !== 'all' ? r : undefined,
                status: st !== 'all' ? st : undefined,
            },
            { preserveState: true, replace: true },
        );
    };

    return (
        <AdminLayout breadcrumb="Tenants">
            <Head title="Tenants Management" />

            {/* Hero */}
            <div
                className="rounded-2xl p-8 text-white mb-6 flex items-center justify-between print:hidden"
                style={{ background: 'linear-gradient(120deg, #4a1226 0%, #862846 100%)' }}
            >
                <div>
                    <p className="text-xs text-white/60 uppercase tracking-wide mb-2">Tenant Inventory</p>
                    <h1 className="text-2xl font-semibold mb-1">Tenants Management</h1>
                    <p className="text-white/70 text-sm max-w-sm">
                        Manage boarder accounts, room placements, and emergency contacts.
                    </p>
                </div>
                <div className="flex items-center gap-2 shrink-0">
                    <button
                        onClick={() => window.print()}
                        className="flex items-center gap-1.5 px-4 py-2.5 rounded-lg border border-white/40 text-white text-sm font-medium"
                    >
                        <Printer className="w-4 h-4" /> Print
                    </button>
                    <button
                        onClick={() => setModal({ open: true, tenant: null })}
                        className="flex items-center gap-1.5 px-4 py-2.5 rounded-lg bg-white text-[#7a2440] text-sm font-medium"
                    >
                        <Plus className="w-4 h-4" /> Add Tenant
                    </button>
                </div>
            </div>

            {/* Print-only title */}
            <div className="hidden print:block mb-4">
                <h1 className="text-xl font-semibold text-neutral-900">DormEase Tenants List</h1>
            </div>

            {status && (
                <div className="mb-4 rounded-lg bg-emerald-50 text-emerald-700 text-sm px-4 py-2.5 print:hidden">{status}</div>
            )}

            {/* Summary */}
            <div className="grid grid-cols-1 md:grid-cols-4 gap-4 mb-6 print:hidden">
                <SummaryCard
                    icon={<BedDouble className="w-4 h-4" />}
                    label="Total Capacity"
                    value={`${summary.total_capacity} Beds`}
                    sub={`${summary.rooms_configured} room(s) configured in Rooms`}
                />
                <SummaryCard
                    icon={<Users className="w-4 h-4" />}
                    label="Active Tenants"
                    value={String(summary.active)}
                    sub={`${summary.occupancy_rate}% occupancy rate`}
                />
                <SummaryCard
                    icon={<ClipboardCheck className="w-4 h-4" />}
                    label="Pending Move-in"
                    value={String(summary.pending)}
                    sub="Awaiting orientation"
                />
                <SummaryCard
                    icon={<DoorOpen className="w-4 h-4" />}
                    label="Available Slots"
                    value={String(summary.available_slots)}
                    sub="Ready for assignment"
                />
            </div>

            {/* Filters */}
            <div className="flex flex-wrap items-center gap-3 mb-4 print:hidden">
                <div className="relative flex-1 min-w-[220px] max-w-md">
                    <Search className="absolute left-3 top-1/2 -translate-y-1/2 w-4 h-4 text-neutral-400" />
                    <input
                        value={search}
                        onChange={(e) => setSearch(e.target.value)}
                        onKeyDown={(e) => e.key === 'Enter' && applyFilters(search, roomFilter, statusFilter)}
                        placeholder="Search by tenant name or room..."
                        className="w-full pl-9 pr-3 py-2 rounded-lg border border-neutral-300 bg-white text-sm focus:outline-none focus:ring-2 focus:ring-[#862846]"
                    />
                </div>
                <select
                    value={roomFilter}
                    onChange={(e) => {
                        setRoomFilter(e.target.value);
                        applyFilters(search, e.target.value, statusFilter);
                    }}
                    className="px-3 py-2 rounded-lg border border-neutral-300 bg-white text-sm"
                >
                    <option value="all">All Rooms</option>
                    {rooms.map((r) => (
                        <option key={r.room_id} value={r.room_id}>
                            {r.room_number}
                        </option>
                    ))}
                </select>
                <select
                    value={statusFilter}
                    onChange={(e) => {
                        setStatusFilter(e.target.value);
                        applyFilters(search, roomFilter, e.target.value);
                    }}
                    className="px-3 py-2 rounded-lg border border-neutral-300 bg-white text-sm"
                >
                    <option value="all">All Statuses</option>
                    <option value="active">Active</option>
                    <option value="pending">Pending</option>
                    <option value="inactive">Inactive</option>
                </select>
                <span className="text-xs px-3 py-1.5 rounded-full bg-rose-50 text-[#862846]">{summary.active} Active Tenants</span>
            </div>

            {/* Table */}
            <div className="bg-white rounded-2xl border border-neutral-200 overflow-hidden">
                <table className="w-full text-sm">
                    <thead>
                        <tr className="text-left text-xs text-neutral-400 uppercase tracking-wide bg-neutral-50">
                            <th className="px-5 py-3 font-medium">Full Name</th>
                            <th className="px-5 py-3 font-medium">Room</th>
                            <th className="px-5 py-3 font-medium">Contact Number</th>
                            <th className="px-5 py-3 font-medium">Address</th>
                            <th className="px-5 py-3 font-medium">Emergency Contact</th>
                            <th className="px-5 py-3 font-medium">Status</th>
                            <th className="px-5 py-3 font-medium text-right print:hidden">Actions</th>
                        </tr>
                    </thead>
                    <tbody className="divide-y divide-neutral-100">
                        {tenants.data.map((t) => {
                            const ec = parseEmergency(t);
                            return (
                                <tr key={t.tenant_id}>
                                    <td className="px-5 py-4">
                                        <div className="flex items-center gap-3">
                                            <div className="w-9 h-9 rounded-full bg-rose-100 text-[#862846] flex items-center justify-center text-xs font-semibold">
                                                {initials(t.user.full_name)}
                                            </div>
                                            <div>
                                                <p className="font-medium text-neutral-900">{t.user.full_name}</p>
                                                <p className="text-xs text-neutral-400">@{t.user.username}</p>
                                            </div>
                                        </div>
                                    </td>
                                    <td className="px-5 py-4">
                                        {t.room ? (
                                            <div className="whitespace-nowrap">
                                                <p className="font-medium text-neutral-900">{t.room.room_number}</p>
                                                {t.bed_number && (
                                                    <span className="mt-1 inline-block rounded-md bg-rose-50 px-2 py-0.5 text-[11px] font-medium text-[#862846]">
                                                        Bed {t.bed_number}
                                                    </span>
                                                )}
                                            </div>
                                        ) : (
                                            <span className="text-neutral-400">Unassigned</span>
                                        )}
                                    </td>
                                    <td className="px-5 py-4 text-neutral-600">{t.user.contact_number ?? '—'}</td>
                                    <td className="px-5 py-4 text-neutral-600 max-w-[220px]">{t.address ?? '—'}</td>
                                    <td className="px-5 py-4">
                                        {ec.name || ec.number ? (
                                            <div>
                                                <p className="text-neutral-800">
                                                    {ec.name || '—'}
                                                    {ec.relationship ? <span className="text-neutral-400"> ({ec.relationship})</span> : null}
                                                </p>
                                                <p className="text-xs text-neutral-500">{ec.number || '—'}</p>
                                            </div>
                                        ) : (
                                            <span className="text-neutral-400">—</span>
                                        )}
                                    </td>
                                    <td className="px-5 py-4">
                                        <span className={`text-xs px-2.5 py-1 rounded-full capitalize ${statusStyle[t.status]}`}>{t.status}</span>
                                    </td>
                                    <td className="px-5 py-4 print:hidden">
                                        <div className="flex items-center justify-end gap-1.5">
                                            <button
                                                title="Reset password"
                                                onClick={() => setResetting(t)}
                                                className="p-1.5 rounded-md hover:bg-amber-50 text-amber-600"
                                            >
                                                <KeyRound className="w-4 h-4" />
                                            </button>
                                            <button
                                                title="Edit"
                                                onClick={() => setModal({ open: true, tenant: t })}
                                                className="p-1.5 rounded-md hover:bg-neutral-100 text-neutral-500"
                                            >
                                                <Pencil className="w-4 h-4" />
                                            </button>
                                            <button
                                                title="Delete"
                                                onClick={() => setDeleting(t)}
                                                className="p-1.5 rounded-md hover:bg-rose-50 text-rose-500"
                                            >
                                                <Trash2 className="w-4 h-4" />
                                            </button>
                                        </div>
                                    </td>
                                </tr>
                            );
                        })}
                        {tenants.data.length === 0 && (
                            <tr>
                                <td colSpan={7} className="px-5 py-10 text-center text-neutral-400">
                                    No tenants yet. Add a room first, then click "Add Tenant".
                                </td>
                            </tr>
                        )}
                    </tbody>
                </table>

                <div className="p-4 flex items-center justify-between border-t border-neutral-100">
                    <p className="text-xs text-neutral-400">
                        Showing {tenants.data.length} of {tenants.total} tenants
                    </p>
                    <div className="flex gap-1 print:hidden">
                        {tenants.links.map((link, i) => (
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

            {modal.open && (
                <TenantModal
                    key={modal.tenant?.tenant_id ?? 'new'}
                    tenant={modal.tenant}
                    rooms={rooms}
                    pageTenants={tenants.data}
                    onClose={() => setModal({ open: false, tenant: null })}
                />
            )}

            {deleting && <DeleteModal tenant={deleting} onClose={() => setDeleting(null)} />}

            {resetting && <ResetPasswordModal tenant={resetting} onClose={() => setResetting(null)} />}

            {creds && <CredentialsModal creds={creds} onClose={() => setCreds(null)} />}
        </AdminLayout>
    );
}

function SummaryCard({ icon, label, value, sub }: { icon: React.ReactNode; label: string; value: string; sub: string }) {
    return (
        <div className="bg-white rounded-xl border border-neutral-200 p-5">
            <div className="flex items-start justify-between">
                <div>
                    <p className="text-xs text-neutral-400 uppercase tracking-wide">{label}</p>
                    <p className="text-2xl font-semibold text-neutral-900 mt-1">{value}</p>
                    <p className="text-xs text-neutral-500 mt-1">{sub}</p>
                </div>
                <div className="w-9 h-9 rounded-lg bg-rose-50 text-[#862846] flex items-center justify-center">{icon}</div>
            </div>
        </div>
    );
}

function AddressPicker({
    value,
    onChange,
    inputClass,
    labelClass,
}: {
    value: string;
    onChange: (v: string) => void;
    inputClass: string;
    labelClass: string;
}) {
    const original = useRef(value);
    const [mode, setMode] = useState<'view' | 'pick' | 'manual'>(value ? 'view' : 'pick');
    const [provinces, setProvinces] = useState<GeoItem[]>([]);
    const [cities, setCities] = useState<GeoItem[]>([]);
    const [barangays, setBarangays] = useState<GeoItem[]>([]);
    const [noBarangayList, setNoBarangayList] = useState(false);
    const [loading, setLoading] = useState('');
    const [failed, setFailed] = useState(false);
    const [sel, setSel] = useState({ province: '', city: '', barangay: '', street: '' });

    useEffect(() => {
        if (mode !== 'pick' || provinces.length > 0) return;
        setLoading('provinces');
        loadGeo('/admin/psgc/provinces')
            .then((items) => {
                setProvinces(items);
                setFailed(false);
            })
            .catch(() => setFailed(true))
            .finally(() => setLoading(''));
    }, [mode, provinces.length]);

    const emit = (s: typeof sel, cityList: GeoItem[] = cities) => {
        const p = provinces.find((x) => x.code === s.province);
        const c = cityList.find((x) => x.code === s.city);
        const parts = [s.street.trim(), s.barangay.trim(), c?.name ?? '', p ? (p.isRegion ? 'Metro Manila' : p.name) : ''];
        onChange(parts.filter(Boolean).join(', '));
    };

    const update = (patch: Partial<typeof sel>) => {
        const next = { ...sel, ...patch };
        setSel(next);
        emit(next);
    };

    const pickProvince = async (code: string) => {
        const next = { province: code, city: '', barangay: '', street: sel.street };
        setSel(next);
        setCities([]);
        setBarangays([]);
        setNoBarangayList(false);
        emit(next, []);
        if (!code) return;

        const p = provinces.find((x) => x.code === code);
        setLoading('cities');
        try {
            setCities(await loadGeo(`/admin/psgc/cities?province=${code}${p?.isRegion ? '&region=1' : ''}`));
            setFailed(false);
        } catch {
            setFailed(true);
        } finally {
            setLoading('');
        }
    };

    const pickCity = async (code: string) => {
        const next = { ...sel, city: code, barangay: '' };
        setSel(next);
        setBarangays([]);
        setNoBarangayList(false);
        emit(next);
        if (!code) return;

        setLoading('barangays');
        try {
            const list = await loadGeo(`/admin/psgc/barangays?city=${code}`);
            setBarangays(list);
            setNoBarangayList(list.length === 0);
            setFailed(false);
        } catch {
            setFailed(true);
            setNoBarangayList(true);
        } finally {
            setLoading('');
        }
    };

    if (mode === 'view') {
        return (
            <div>
                <label className={labelClass}>Address</label>
                <div className="flex items-start justify-between gap-3 rounded-lg border border-neutral-300 bg-neutral-50 px-3 py-2 text-sm">
                    <span className="text-neutral-800">{value}</span>
                    <button
                        type="button"
                        onClick={() => setMode('pick')}
                        className="shrink-0 text-xs font-medium text-[#862846] hover:underline"
                    >
                        Change
                    </button>
                </div>
            </div>
        );
    }

    if (mode === 'manual') {
        return (
            <div>
                <label className={labelClass}>Address</label>
                <input
                    value={value}
                    onChange={(e) => onChange(e.target.value)}
                    placeholder="Purok, Barangay, City, Province"
                    className={inputClass}
                />
                <button
                    type="button"
                    onClick={() => {
                        onChange('');
                        setMode('pick');
                    }}
                    className="mt-1 text-xs text-[#862846] hover:underline"
                >
                    Use the dropdowns instead
                </button>
            </div>
        );
    }

    return (
        <div className="space-y-3">
            <div className="flex items-center justify-between">
                <label className={`${labelClass} mb-0`}>Address</label>
                <div className="flex gap-3 text-xs">
                    {original.current && (
                        <button
                            type="button"
                            onClick={() => {
                                onChange(original.current);
                                setMode('view');
                            }}
                            className="text-neutral-500 hover:underline"
                        >
                            Keep current
                        </button>
                    )}
                    <button type="button" onClick={() => setMode('manual')} className="text-[#862846] hover:underline">
                        Type it instead
                    </button>
                </div>
            </div>

            {failed && (
                <p className="rounded-lg bg-amber-50 border border-amber-200 px-3 py-2 text-xs text-amber-700">
                    The address list could not be loaded. Check your connection, or use &quot;Type it instead&quot;.
                </p>
            )}

            <div className="grid grid-cols-2 gap-3">
                <select value={sel.province} onChange={(e) => pickProvince(e.target.value)} className={inputClass}>
                    <option value="">{loading === 'provinces' ? 'Loading provinces...' : 'Select province'}</option>
                    {provinces.map((p) => (
                        <option key={p.code} value={p.code}>
                            {p.name}
                        </option>
                    ))}
                </select>
                <select
                    value={sel.city}
                    onChange={(e) => pickCity(e.target.value)}
                    disabled={!sel.province}
                    className={`${inputClass} disabled:bg-neutral-50 disabled:text-neutral-400`}
                >
                    <option value="">{loading === 'cities' ? 'Loading...' : 'City / Municipality'}</option>
                    {cities.map((c) => (
                        <option key={c.code} value={c.code}>
                            {c.name}
                        </option>
                    ))}
                </select>
            </div>

            <div className="grid grid-cols-2 gap-3">
                {noBarangayList ? (
                    <input
                        value={sel.barangay}
                        onChange={(e) => update({ barangay: e.target.value })}
                        placeholder="Barangay (type it)"
                        className={inputClass}
                    />
                ) : (
                    <select
                        value={sel.barangay}
                        onChange={(e) => update({ barangay: e.target.value })}
                        disabled={!sel.city}
                        className={`${inputClass} disabled:bg-neutral-50 disabled:text-neutral-400`}
                    >
                        <option value="">{loading === 'barangays' ? 'Loading...' : 'Barangay'}</option>
                        {barangays.map((b) => (
                            <option key={b.code} value={b.name}>
                                {b.name}
                            </option>
                        ))}
                    </select>
                )}
                <input
                    value={sel.street}
                    onChange={(e) => update({ street: e.target.value })}
                    placeholder="Purok / Street (optional)"
                    className={inputClass}
                />
            </div>

            {value && <p className="text-xs text-neutral-400">Will be saved as: {value}</p>}
        </div>
    );
}

function TenantModal({
    tenant,
    rooms,
    pageTenants,
    onClose,
}: {
    tenant: Tenant | null;
    rooms: RoomOption[];
    pageTenants: Tenant[];
    onClose: () => void;
}) {
    const editing = tenant !== null;
    const [usernameTouched, setUsernameTouched] = useState(editing);
    const ec = parseEmergency(tenant);

    // Relationship: match saved text to a dropdown option (case-insensitive); keep unknown old values selectable.
    const relMatch = RELATIONSHIPS.find((r) => r.toLowerCase() === ec.relationship.toLowerCase());
    const initialRelationship = relMatch ?? ec.relationship;
    const relationshipOptions = relMatch || !ec.relationship ? RELATIONSHIPS : [ec.relationship, ...RELATIONSHIPS];

    const { data, setData, post, put, processing, errors } = useForm({
        full_name: tenant?.user.full_name ?? '',
        username: tenant?.user.username ?? '',
        contact_number: tenant?.user.contact_number ?? '',
        room_id: tenant?.room_id ? String(tenant.room_id) : '',
        bed_number: tenant?.bed_number ?? '',
        address: tenant?.address ?? '',
        emergency_contact_name: ec.name,
        emergency_contact_relationship: initialRelationship,
        emergency_contact_number: ec.number,
        status: tenant?.status ?? 'active',
        move_in_date: tenant?.move_in_date?.slice(0, 10) ?? '',
    });

    const roomOptions = rooms.filter((r) => r.status !== 'maintenance' && (r.free > 0 || r.room_id === tenant?.room_id));

    // Beds already used by OTHER tenants in a room (this tenant's own bed stays selectable while editing).
    const takenBeds = (room: RoomOption): string[] => {
        const fromServer = room.taken_beds ?? [];
        const fromPage = pageTenants
            .filter((t) => t.room_id === room.room_id && t.bed_number && t.tenant_id !== tenant?.tenant_id)
            .map((t) => t.bed_number as string);
        const own = tenant?.room_id === room.room_id ? tenant?.bed_number : null;
        return [...fromServer, ...fromPage].filter((b) => !own || !sameBed(b, own));
    };

    const availableBeds = (room: RoomOption): string[] => {
        const taken = takenBeds(room);
        const list = bedLabels(room.capacity).filter((b) => !taken.some((t) => sameBed(t, b)));
        const own = tenant?.room_id === room.room_id ? tenant?.bed_number : null;
        if (own && !list.some((b) => sameBed(b, own))) list.unshift(own);
        return list;
    };

    // Every bed in the room with its status, for the Bed Number dropdown.
    const bedStatuses = (room: RoomOption) => {
        const taken = takenBeds(room);
        const own = tenant?.room_id === room.room_id ? tenant?.bed_number : null;
        const labels = bedLabels(room.capacity);
        if (own && !labels.some((b) => sameBed(b, own))) labels.unshift(own);

        return labels.map((bed) => ({
            bed,
            occupied: taken.some((t) => sameBed(t, bed)),
            current: !!own && sameBed(own, bed),
        }));
    };

    const selectedRoom = rooms.find((r) => String(r.room_id) === data.room_id) ?? null;
    const bedsForSelected = selectedRoom ? availableBeds(selectedRoom) : [];
    const bedList = selectedRoom ? bedStatuses(selectedRoom) : [];

    const changeRoom = (id: string) => {
        const room = rooms.find((r) => String(r.room_id) === id);
        const beds = room ? availableBeds(room) : [];
        const keep = tenant && String(tenant.room_id) === id ? (tenant.bed_number ?? '') : '';
        setData({ ...data, room_id: id, bed_number: keep || beds[0] || '' });
    };

    const submit: FormEventHandler = (e) => {
        e.preventDefault();
        const options = { preserveScroll: true, onSuccess: () => onClose() };
        if (editing) {
            put(`/admin/tenants/${tenant.tenant_id}`, options);
        } else {
            post('/admin/tenants', options);
        }
    };

    const input = 'w-full px-3 py-2 rounded-lg border border-neutral-300 text-sm focus:outline-none focus:ring-2 focus:ring-[#862846]';
    const label = 'block text-sm font-medium text-neutral-700 mb-1';
    const err = (msg?: string) => msg && <p className="text-rose-500 text-xs mt-1">{msg}</p>;

    return (
        <div className="fixed inset-0 bg-black/40 flex items-center justify-center p-4 z-50">
            <div className="bg-white rounded-2xl w-full max-w-lg p-6 max-h-[90vh] overflow-y-auto">
                <h2 className="text-lg font-semibold text-neutral-900 mb-1">{editing ? 'Edit Tenant' : 'Add Tenant'}</h2>
                <p className="text-sm text-neutral-500 mb-5">
                    {editing ? 'Update the tenant details and room placement.' : 'A temporary password will be generated after saving.'}
                </p>

                <form onSubmit={submit} className="space-y-4">
                    <div>
                        <label className={label}>Full Name</label>
                        <input
                            value={data.full_name}
                            onChange={(e) => {
                                const value = e.target.value;
                                setData(
                                    usernameTouched
                                        ? { ...data, full_name: value }
                                        : { ...data, full_name: value, username: suggestUsername(value) },
                                );
                            }}
                            className={input}
                        />
                        {err(errors.full_name)}
                    </div>

                    <div className="grid grid-cols-2 gap-3">
                        <div>
                            <label className={label}>Username</label>
                            <input
                                value={data.username}
                                onChange={(e) => {
                                    setUsernameTouched(true);
                                    setData('username', e.target.value);
                                }}
                                className={input}
                            />
                            {err(errors.username)}
                        </div>
                        <div>
                            <label className={label}>Contact Number</label>
                            <input
                                value={data.contact_number}
                                onChange={(e) => setData('contact_number', e.target.value)}
                                placeholder="09*********"
                                inputMode="tel"
                                className={input}
                            />
                            {err(errors.contact_number)}
                        </div>
                    </div>

                    <div className="grid grid-cols-2 gap-3">
                        <div>
                            <label className={label}>Room</label>
                            <select value={data.room_id} onChange={(e) => changeRoom(e.target.value)} className={input}>
                                <option value="">Select a room</option>
                                {roomOptions.map((r) => (
                                    <option key={r.room_id} value={r.room_id}>
                                        {r.room_number} ({r.free} free)
                                    </option>
                                ))}
                            </select>
                            {err(errors.room_id)}
                        </div>
                        <div>
                            <label className={label}>Bed Number</label>
                            <select
                                value={data.bed_number}
                                onChange={(e) => setData('bed_number', e.target.value)}
                                disabled={!selectedRoom}
                                className={`${input} disabled:bg-neutral-50 disabled:text-neutral-400`}
                            >
                                <option value="">
                                    {!selectedRoom ? 'Select a room first' : bedsForSelected.length === 0 ? 'No free bed' : 'Select a bed'}
                                </option>
                                {bedList.map(({ bed, occupied, current }) => (
                                    <option key={bed} value={bed} disabled={occupied}>
                                        Bed {bed} · {occupied ? 'Occupied' : current ? 'Current bed' : 'Available'}
                                    </option>
                                ))}
                            </select>
                            {err(errors.bed_number)}
                        </div>
                    </div>

                    <div>
                        <AddressPicker
                            value={data.address}
                            onChange={(v) => setData('address', v)}
                            inputClass={input}
                            labelClass={label}
                        />
                        {err(errors.address)}
                    </div>

                    <div className="rounded-xl border border-neutral-200 p-4 space-y-3">
                        <p className="text-sm font-semibold text-neutral-800">Emergency Contact</p>
                        <div className="grid grid-cols-2 gap-3">
                            <div>
                                <label className={label}>Contact Name</label>
                                <input
                                    value={data.emergency_contact_name}
                                    onChange={(e) => setData('emergency_contact_name', e.target.value)}
                                    placeholder="Gloria Cruz"
                                    className={input}
                                />
                                {err(errors.emergency_contact_name)}
                            </div>
                            <div>
                                <label className={label}>Relationship</label>
                                <select
                                    value={data.emergency_contact_relationship}
                                    onChange={(e) => setData('emergency_contact_relationship', e.target.value)}
                                    className={input}
                                >
                                    <option value="">Select relationship</option>
                                    {relationshipOptions.map((r) => (
                                        <option key={r} value={r}>
                                            {r}
                                        </option>
                                    ))}
                                </select>
                                {err(errors.emergency_contact_relationship)}
                            </div>
                        </div>
                        <div>
                            <label className={label}>Contact Number</label>
                            <input
                                value={data.emergency_contact_number}
                                onChange={(e) => setData('emergency_contact_number', e.target.value)}
                                placeholder="09**********"
                                inputMode="tel"
                                className={input}
                            />
                            {err(errors.emergency_contact_number)}
                        </div>
                    </div>

                    <div className="grid grid-cols-2 gap-3">
                        <div>
                            <label className={label}>Status</label>
                            <select
                                value={data.status}
                                onChange={(e) => {
                                    const next = e.target.value as Tenant['status'];
                                    setData('status', next);
                                    // Activating a tenant = they move in today (still editable below).
                                    if (next === 'active' && tenant?.status !== 'active') {
                                        setData('move_in_date', new Date().toLocaleDateString('en-CA'));
                                    }
                                }}
                                className={input}
                            >
                                <option value="active">Active</option>
                                <option value="pending">Pending</option>
                                <option value="inactive">Inactive</option>
                            </select>
                        </div>
                        <div>
                            <label className={label}>Move-in Date</label>
                            <input
                                type="date"
                                value={data.move_in_date}
                                onChange={(e) => setData('move_in_date', e.target.value)}
                                className={input}
                            />
                            {err(errors.move_in_date)}
                        </div>
                    </div>

                    <div className="flex gap-3 pt-2">
                        <button
                            type="button"
                            onClick={onClose}
                            className="flex-1 py-2.5 rounded-lg border border-neutral-300 text-sm text-neutral-600"
                        >
                            Cancel
                        </button>
                        <button
                            type="submit"
                            disabled={processing}
                            className="flex-1 py-2.5 rounded-lg text-white text-sm font-medium disabled:opacity-60"
                            style={{ background: 'linear-gradient(90deg, #b3395a 0%, #862846 100%)' }}
                        >
                            {processing ? 'Saving...' : editing ? 'Save Changes' : 'Add Tenant'}
                        </button>
                    </div>
                </form>
            </div>
        </div>
    );
}

function DeleteModal({ tenant, onClose }: { tenant: Tenant; onClose: () => void }) {
    const [processing, setProcessing] = useState(false);

    const confirmDelete = () => {
        router.delete(`/admin/tenants/${tenant.tenant_id}`, {
            preserveScroll: true,
            onStart: () => setProcessing(true),
            onFinish: () => setProcessing(false),
            onSuccess: () => onClose(),
        });
    };

    return (
        <div className="fixed inset-0 bg-black/40 flex items-center justify-center p-4 z-50">
            <div className="relative bg-white rounded-2xl w-full max-w-sm p-6 text-center">
                <button
                    onClick={onClose}
                    aria-label="Close"
                    className="absolute top-4 right-4 text-neutral-400 hover:text-neutral-600"
                >
                    <X className="w-4 h-4" />
                </button>

                <div className="w-14 h-14 rounded-full bg-rose-50 flex items-center justify-center mx-auto mb-4">
                    <div className="w-8 h-8 rounded-full bg-red-600 text-white flex items-center justify-center">
                        <AlertCircle className="w-5 h-5" />
                    </div>
                </div>

                <h2 className="text-base font-semibold text-neutral-900 mb-2">
                    Remove {tenant.user.full_name}
                    {tenant.room ? ` from ${tenant.room.room_number}` : ''}?
                </h2>
                <p className="text-sm text-neutral-500 mb-6">
                    This will permanently delete their account, payments, and maintenance requests, and free up their bed space.
                    This cannot be undone.
                </p>

                <div className="flex gap-3">
                    <button
                        onClick={onClose}
                        className="flex-1 py-2.5 rounded-lg bg-neutral-100 text-sm font-medium text-neutral-700 hover:bg-neutral-200"
                    >
                        Cancel
                    </button>
                    <button
                        onClick={confirmDelete}
                        disabled={processing}
                        className="flex-1 flex items-center justify-center gap-1.5 py-2.5 rounded-lg bg-red-700 text-white text-sm font-medium hover:bg-red-800 disabled:opacity-60"
                    >
                        <Trash2 className="w-4 h-4" />
                        {processing ? 'Deleting...' : 'Delete'}
                    </button>
                </div>
            </div>
        </div>
    );
}

function ResetPasswordModal({ tenant, onClose }: { tenant: Tenant; onClose: () => void }) {
    const [processing, setProcessing] = useState(false);

    const confirmReset = () => {
        router.post(
            `/admin/tenants/${tenant.tenant_id}/reset-password`,
            {},
            {
                preserveScroll: true,
                onStart: () => setProcessing(true),
                onFinish: () => setProcessing(false),
                onSuccess: () => onClose(),
            },
        );
    };

    return (
        <div className="fixed inset-0 bg-black/40 flex items-center justify-center p-4 z-50">
            <div className="relative bg-white rounded-2xl w-full max-w-sm p-6 text-center">
                <button
                    onClick={onClose}
                    aria-label="Close"
                    className="absolute top-4 right-4 text-neutral-400 hover:text-neutral-600"
                >
                    <X className="w-4 h-4" />
                </button>

                <div className="w-14 h-14 rounded-full bg-amber-50 flex items-center justify-center mx-auto mb-4">
                    <div className="w-8 h-8 rounded-full bg-amber-500 text-white flex items-center justify-center">
                        <KeyRound className="w-4 h-4" />
                    </div>
                </div>

                <h2 className="text-base font-semibold text-neutral-900 mb-2">Reset password for {tenant.user.full_name}?</h2>
                <p className="text-sm text-neutral-500 mb-6">
                    A new temporary password will be generated. Their old password will stop working right away.
                </p>

                <div className="flex gap-3">
                    <button
                        onClick={onClose}
                        className="flex-1 py-2.5 rounded-lg bg-neutral-100 text-sm font-medium text-neutral-700 hover:bg-neutral-200"
                    >
                        Cancel
                    </button>
                    <button
                        onClick={confirmReset}
                        disabled={processing}
                        className="flex-1 flex items-center justify-center gap-1.5 py-2.5 rounded-lg text-white text-sm font-medium disabled:opacity-60"
                        style={{ background: 'linear-gradient(90deg, #b3395a 0%, #862846 100%)' }}
                    >
                        <KeyRound className="w-4 h-4" />
                        {processing ? 'Resetting...' : 'Reset password'}
                    </button>
                </div>
            </div>
        </div>
    );
}

function CredentialsModal({ creds, onClose }: { creds: Credentials; onClose: () => void }) {
    const [copied, setCopied] = useState(false);
    const loginUrl = `${window.location.origin}/login`;
    const firstName = creds.full_name.split(' ')[0];

    const message = `Hi ${firstName}, here are your DormEase login details.\nLogin: ${loginUrl}\nUsername: ${creds.username}\nTemporary password: ${creds.password}\nYou can change your password anytime in Settings.`;

    const copy = async () => {
        await navigator.clipboard.writeText(message);
        setCopied(true);
        setTimeout(() => setCopied(false), 2000);
    };

    return (
        <div className="fixed inset-0 bg-black/40 flex items-center justify-center p-4 z-[60]">
            <div className="bg-white rounded-2xl w-full max-w-md p-6">
                <h2 className="text-lg font-semibold text-neutral-900 mb-1">Login details for {creds.full_name}</h2>
                <p className="text-sm text-neutral-500 mb-4">
                    Send this to the tenant. The password is shown only once, so copy it now. If it gets lost, use Reset password to
                    make a new one.
                </p>

                <div className="rounded-xl bg-neutral-50 border border-neutral-200 p-4 space-y-2 text-sm mb-4">
                    <div className="flex justify-between gap-3">
                        <span className="text-neutral-500">Login page</span>
                        <span className="font-mono text-xs text-neutral-900 break-all text-right">{loginUrl}</span>
                    </div>
                    <div className="flex justify-between">
                        <span className="text-neutral-500">Username</span>
                        <span className="font-mono font-medium text-neutral-900">{creds.username}</span>
                    </div>
                    <div className="flex justify-between">
                        <span className="text-neutral-500">Temporary password</span>
                        <span className="font-mono font-medium text-neutral-900">{creds.password}</span>
                    </div>
                </div>

                <div className="flex gap-3">
                    <button
                        onClick={copy}
                        className="flex-1 flex items-center justify-center gap-2 py-2.5 rounded-lg border border-neutral-300 text-sm text-neutral-700"
                    >
                        {copied ? <Check className="w-4 h-4" /> : <Copy className="w-4 h-4" />}
                        {copied ? 'Copied' : 'Copy message'}
                    </button>
                    <button
                        onClick={onClose}
                        className="flex-1 py-2.5 rounded-lg text-white text-sm font-medium"
                        style={{ background: 'linear-gradient(90deg, #b3395a 0%, #862846 100%)' }}
                    >
                        Done
                    </button>
                </div>
            </div>
        </div>
    );
}
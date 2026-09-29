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
    Search,
    Trash2,
    Users,
    X,
} from 'lucide-react';
import { FormEventHandler, useEffect, useState } from 'react';

interface Tenant {
    tenant_id: number;
    room_id: number | null;
    bed_number: string | null;
    emergency_contact: string | null;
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

export default function TenantsIndex({ tenants, rooms, filters, summary, status, credentials }: Props) {
    const [search, setSearch] = useState(filters.search ?? '');
    const [roomFilter, setRoomFilter] = useState(filters.room ?? 'all');
    const [statusFilter, setStatusFilter] = useState(filters.status ?? 'all');
    const [modal, setModal] = useState<{ open: boolean; tenant: Tenant | null }>({ open: false, tenant: null });
    const [creds, setCreds] = useState<Credentials | null>(credentials ?? null);
    const [deleting, setDeleting] = useState<Tenant | null>(null);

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

    const resetPassword = (t: Tenant) => {
        if (confirm(`Generate a new temporary password for ${t.user.full_name}? Their old password will stop working.`)) {
            router.post(`/admin/tenants/${t.tenant_id}/reset-password`, {}, { preserveScroll: true });
        }
    };

    return (
        <AdminLayout breadcrumb="Tenants">
            <Head title="Tenants Management" />

            {/* Hero */}
            <div
                className="rounded-2xl p-8 text-white mb-6 flex items-center justify-between"
                style={{ background: 'linear-gradient(120deg, #4a1226 0%, #862846 100%)' }}
            >
                <div>
                    <p className="text-xs text-white/60 uppercase tracking-wide mb-2">Residential Inventory</p>
                    <h1 className="text-2xl font-semibold mb-1">Tenants Management</h1>
                    <p className="text-white/70 text-sm max-w-sm">
                        Manage boarder accounts, room placements, and emergency contacts.
                    </p>
                </div>
                <button
                    onClick={() => setModal({ open: true, tenant: null })}
                    className="flex items-center gap-1.5 px-4 py-2.5 rounded-lg bg-white text-[#7a2440] text-sm font-medium shrink-0"
                >
                    <Plus className="w-4 h-4" /> Add Tenant
                </button>
            </div>

            {status && <div className="mb-4 rounded-lg bg-emerald-50 text-emerald-700 text-sm px-4 py-2.5">{status}</div>}

            {/* Summary */}
            <div className="grid grid-cols-1 md:grid-cols-4 gap-4 mb-6">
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
            <div className="flex flex-wrap items-center gap-3 mb-4">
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
                            <th className="px-5 py-3 font-medium">Emergency Contact</th>
                            <th className="px-5 py-3 font-medium">Status</th>
                            <th className="px-5 py-3 font-medium text-right">Actions</th>
                        </tr>
                    </thead>
                    <tbody className="divide-y divide-neutral-100">
                        {tenants.data.map((t) => (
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
                                        <span className="text-xs px-2.5 py-1 rounded-md bg-neutral-100 text-neutral-700">
                                            {t.room.room_number}
                                            {t.bed_number ? ` · Bed ${t.bed_number}` : ''}
                                        </span>
                                    ) : (
                                        <span className="text-neutral-400">Unassigned</span>
                                    )}
                                </td>
                                <td className="px-5 py-4 text-neutral-600">{t.user.contact_number ?? '—'}</td>
                                <td className="px-5 py-4 text-neutral-600">{t.emergency_contact ?? '—'}</td>
                                <td className="px-5 py-4">
                                    <span className={`text-xs px-2.5 py-1 rounded-full capitalize ${statusStyle[t.status]}`}>{t.status}</span>
                                </td>
                                <td className="px-5 py-4">
                                    <div className="flex items-center justify-end gap-1.5">
                                        <button
                                            title="Reset password"
                                            onClick={() => resetPassword(t)}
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
                        ))}
                        {tenants.data.length === 0 && (
                            <tr>
                                <td colSpan={6} className="px-5 py-10 text-center text-neutral-400">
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
                    <div className="flex gap-1">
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
                    onClose={() => setModal({ open: false, tenant: null })}
                />
            )}

            {deleting && <DeleteModal tenant={deleting} onClose={() => setDeleting(null)} />}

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

function TenantModal({ tenant, rooms, onClose }: { tenant: Tenant | null; rooms: RoomOption[]; onClose: () => void }) {
    const editing = tenant !== null;
    const [usernameTouched, setUsernameTouched] = useState(editing);

    const { data, setData, post, put, processing, errors } = useForm({
        full_name: tenant?.user.full_name ?? '',
        username: tenant?.user.username ?? '',
        contact_number: tenant?.user.contact_number ?? '',
        room_id: tenant?.room_id ? String(tenant.room_id) : '',
        bed_number: tenant?.bed_number ?? '',
        emergency_contact: tenant?.emergency_contact ?? '',
        status: tenant?.status ?? 'active',
        move_in_date: tenant?.move_in_date?.slice(0, 10) ?? '',
    });

    const roomOptions = rooms.filter((r) => r.status !== 'maintenance' && (r.free > 0 || r.room_id === tenant?.room_id));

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
                                placeholder="09171234567"
                                className={input}
                            />
                            {err(errors.contact_number)}
                        </div>
                    </div>

                    <div className="grid grid-cols-2 gap-3">
                        <div>
                            <label className={label}>Room</label>
                            <select value={data.room_id} onChange={(e) => setData('room_id', e.target.value)} className={input}>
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
                            <input
                                value={data.bed_number}
                                onChange={(e) => setData('bed_number', e.target.value)}
                                placeholder="A"
                                className={input}
                            />
                            {err(errors.bed_number)}
                        </div>
                    </div>

                    <div>
                        <label className={label}>Emergency Contact</label>
                        <input
                            value={data.emergency_contact}
                            onChange={(e) => setData('emergency_contact', e.target.value)}
                            placeholder="Gloria Cruz (Aunt) - 09175550193"
                            className={input}
                        />
                        {err(errors.emergency_contact)}
                    </div>

                    <div className="grid grid-cols-2 gap-3">
                        <div>
                            <label className={label}>Status</label>
                            <select
                                value={data.status}
                                onChange={(e) => setData('status', e.target.value as Tenant['status'])}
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
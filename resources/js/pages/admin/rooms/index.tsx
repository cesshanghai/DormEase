import AdminLayout from '@/layouts/admin-layout';
import { Head, Link, router, useForm } from '@inertiajs/react';
import { BedDouble, Download, Pencil, Plus, Printer, QrCode, Search, Trash2, X } from 'lucide-react';
import { QRCodeCanvas } from 'qrcode.react';
import { FormEventHandler, useRef, useState } from 'react';

interface Tenant {
    tenant_id: number;
    bed_number: string | null;
    user: { full_name: string };
}

interface Room {
    room_id: number;
    room_number: string;
    capacity: number;
    monthly_rate: string;
    status: 'available' | 'occupied' | 'maintenance';
    tenants_count: number;
    tenants: Tenant[];
}

interface PaginatedRooms {
    data: Room[];
    current_page: number;
    last_page: number;
    links: { url: string | null; label: string; active: boolean }[];
}

interface RoomsIndexProps {
    rooms: PaginatedRooms;
    filters: { search?: string; status?: string };
    summary: {
        occupancy_rate: number;
        occupied: number;
        total: number;
        avg_rate: number;
        maintenance_count: number;
    };
    base_url?: string;
}

const initials = (name: string) =>
    name
        .split(/\s+/)
        .filter(Boolean)
        .slice(0, 2)
        .map((w) => w[0]?.toUpperCase())
        .join('');

const bedLabels = (capacity: number) =>
    Array.from({ length: Math.max(capacity, 0) }, (_, i) => (i < 26 ? String.fromCharCode(65 + i) : String(i + 1)));

const sameBed = (a: string, b: string) => a.trim().toLowerCase() === b.trim().toLowerCase();

const statusStyle: Record<string, string> = {
    available: 'bg-emerald-50 text-emerald-600',
    occupied: 'bg-sky-50 text-sky-600',
    maintenance: 'bg-amber-50 text-amber-600',
};

export default function RoomsIndex({ rooms, filters, summary, base_url }: RoomsIndexProps) {
    const [search, setSearch] = useState(filters.search ?? '');
    const [status, setStatus] = useState(filters.status ?? 'all');
    const [showAdd, setShowAdd] = useState(false);
    const [editRoom, setEditRoom] = useState<Room | null>(null);
    const [qrRoom, setQrRoom] = useState<Room | null>(null);
    const [deleteTarget, setDeleteTarget] = useState<Room | null>(null);
    const [residentsRoom, setResidentsRoom] = useState<Room | null>(null);

    const applyFilters = (nextSearch: string, nextStatus: string) => {
        router.get(
            '/admin/rooms',
            { search: nextSearch || undefined, status: nextStatus !== 'all' ? nextStatus : undefined },
            { preserveState: true, replace: true },
        );
    };

    return (
        <AdminLayout breadcrumb="Rooms">
            <Head title="Rooms Management" />

            {/* Hero */}
            <div
                className="rounded-2xl p-8 text-white mb-6 flex items-center justify-between"
                style={{ background: 'linear-gradient(120deg, #4a1226 0%, #862846 100%)' }}
            >
                <div>
                    <p className="text-xs text-white/60 uppercase tracking-wide mb-2">Tenant Inventory</p>
                    <h1 className="text-2xl font-semibold mb-1">Rooms Management</h1>
                    <p className="text-white/70 text-sm">Manage room inventories, occupancy rates, and assigned tenants.</p>
                </div>
                <button
                    onClick={() => setShowAdd(true)}
                    className="flex items-center gap-1.5 px-4 py-2.5 rounded-lg bg-white text-[#7a2440] text-sm font-medium shrink-0"
                >
                    <Plus className="w-4 h-4" /> Add Room
                </button>
            </div>

            {/* Summary */}
            <div className="grid grid-cols-1 md:grid-cols-3 gap-4 mb-6">
                <div className="bg-white rounded-xl border border-neutral-200 p-5">
                    <p className="text-2xl font-semibold text-neutral-900">{summary.occupancy_rate}%</p>
                    <p className="text-xs text-neutral-400 uppercase tracking-wide mt-1">Active Occupancy</p>
                    <p className="text-xs text-neutral-500 mt-1">{summary.occupied} of {summary.total} rooms occupied</p>
                </div>
                <div className="bg-white rounded-xl border border-neutral-200 p-5">
                    <p className="text-2xl font-semibold text-neutral-900">₱{summary.avg_rate.toLocaleString()}</p>
                    <p className="text-xs text-neutral-400 uppercase tracking-wide mt-1">Average Monthly Rate</p>
                    <p className="text-xs text-neutral-500 mt-1">Across registered units</p>
                </div>
                <div className="bg-white rounded-xl border border-neutral-200 p-5">
                    <p className="text-2xl font-semibold text-neutral-900">{summary.maintenance_count} Room{summary.maintenance_count !== 1 ? 's' : ''}</p>
                    <p className="text-xs text-neutral-400 uppercase tracking-wide mt-1">Maintenance Queue</p>
                    <p className="text-xs text-neutral-500 mt-1">Currently under repair</p>
                </div>
            </div>

            {/* Table card */}
            <div className="bg-white rounded-2xl border border-neutral-200 overflow-hidden">
                <div className="p-5 flex items-center gap-3 border-b border-neutral-100">
                    <div className="relative flex-1 max-w-xs">
                        <Search className="absolute left-3 top-1/2 -translate-y-1/2 w-4 h-4 text-neutral-400" />
                        <input
                            value={search}
                            onChange={(e) => setSearch(e.target.value)}
                            onKeyDown={(e) => e.key === 'Enter' && applyFilters(search, status)}
                            placeholder="Search by room number..."
                            className="w-full pl-9 pr-3 py-2 rounded-lg border border-neutral-300 text-sm focus:outline-none focus:ring-2 focus:ring-[#862846]"
                        />
                    </div>
                    <select
                        value={status}
                        onChange={(e) => {
                            setStatus(e.target.value);
                            applyFilters(search, e.target.value);
                        }}
                        className="px-3 py-2 rounded-lg border border-neutral-300 text-sm"
                    >
                        <option value="all">All Statuses</option>
                        <option value="available">Available</option>
                        <option value="occupied">Occupied</option>
                        <option value="maintenance">Maintenance</option>
                    </select>
                </div>

                <table className="w-full text-sm">
                    <thead>
                        <tr className="text-left text-xs text-neutral-400 uppercase tracking-wide bg-neutral-50">
                            <th className="px-5 py-3 font-medium">Room Number</th>
                            <th className="px-5 py-3 font-medium">Bed Spaces</th>
                            <th className="px-5 py-3 font-medium">Monthly Rate</th>
                            <th className="px-5 py-3 font-medium">Assigned Tenants</th>
                            <th className="px-5 py-3 font-medium">Status</th>
                            <th className="px-5 py-3 font-medium text-right">Actions</th>
                        </tr>
                    </thead>
                    <tbody className="divide-y divide-neutral-100">
                        {rooms.data.map((room) => (
                            <tr key={room.room_id}>
                                <td className="px-5 py-4 font-medium text-neutral-900">{room.room_number}</td>
                                <td className="px-5 py-4 text-neutral-600">{room.capacity} Person{room.capacity > 1 ? 's' : ''}</td>
                                <td className="px-5 py-4 text-neutral-600">₱{Number(room.monthly_rate).toLocaleString()}</td>
                                <td className="px-5 py-4 text-neutral-600">
                                    <button
                                        type="button"
                                        onClick={() => setResidentsRoom(room)}
                                        title="View residents"
                                        className="block rounded-lg p-1 -m-1 text-left hover:bg-neutral-50"
                                    >
                                        {room.tenants.length > 0 ? (
                                            <div className="flex items-center gap-1">
                                                {room.tenants.slice(0, 3).map((t) => (
                                                    <span
                                                        key={t.tenant_id}
                                                        title={t.user.full_name}
                                                        className="flex h-7 w-7 items-center justify-center rounded-full border border-rose-200 bg-rose-50 text-[10px] font-semibold text-rose-500"
                                                    >
                                                        {initials(t.user.full_name)}
                                                    </span>
                                                ))}
                                                {room.tenants.length > 3 && (
                                                    <span className="rounded-full border border-rose-200 bg-rose-50 px-2 py-1 text-[10px] font-medium text-rose-500">
                                                        +{room.tenants.length - 3} more
                                                    </span>
                                                )}
                                            </div>
                                        ) : (
                                            <span className="text-neutral-400">No tenants</span>
                                        )}
                                        <div className="mt-1 text-xs text-neutral-400">
                                            {room.tenants_count} of {room.capacity} beds occupied
                                        </div>
                                    </button>
                                </td>
                                <td className="px-5 py-4">
                                    <span className={`text-xs px-2.5 py-1 rounded-full capitalize ${statusStyle[room.status]}`}>
                                        {room.status}
                                    </span>
                                </td>
                                <td className="px-5 py-4">
                                    <div className="flex items-center justify-end gap-2">
                                        <button
                                            title="QR code"
                                            onClick={() => setQrRoom(room)}
                                            className="p-1.5 rounded-md hover:bg-rose-50 text-[#862846]"
                                        >
                                            <QrCode className="w-4 h-4" />
                                        </button>
                                        <button
                                            title="Edit"
                                            onClick={() => setEditRoom(room)}
                                            className="p-1.5 rounded-md hover:bg-neutral-100 text-neutral-500"
                                        >
                                            <Pencil className="w-4 h-4" />
                                        </button>
                                        <button
                                            title="Delete"
                                            onClick={() => setDeleteTarget(room)}
                                            className="p-1.5 rounded-md hover:bg-rose-50 text-rose-500"
                                        >
                                            <Trash2 className="w-4 h-4" />
                                        </button>
                                    </div>
                                </td>
                            </tr>
                        ))}
                        {rooms.data.length === 0 && (
                            <tr>
                                <td colSpan={6} className="px-5 py-10 text-center text-neutral-400">
                                    No rooms found. Click "Add Room" to create one.
                                </td>
                            </tr>
                        )}
                    </tbody>
                </table>

                <div className="p-4 flex items-center justify-between border-t border-neutral-100">
                    <p className="text-xs text-neutral-400">
                        Showing {rooms.data.length} of {summary.total} registered rooms
                    </p>
                    <div className="flex gap-1">
                        {rooms.links.map((link, i) => (
                            <button
                                key={i}
                                disabled={!link.url}
                                onClick={() => link.url && router.visit(link.url, { preserveState: true })}
                                className={`w-8 h-8 rounded-md text-xs flex items-center justify-center ${
                                    link.active ? 'bg-[#862846] text-white' : 'text-neutral-500 hover:bg-neutral-100'
                                } disabled:opacity-30`}
                                dangerouslySetInnerHTML={{ __html: link.label }}
                            />
                        ))}
                    </div>
                </div>
            </div>

            {showAdd && <AddRoomModal onClose={() => setShowAdd(false)} />}
            {editRoom && <EditRoomModal room={editRoom} onClose={() => setEditRoom(null)} />}
            {qrRoom && <QrModal room={qrRoom} baseUrl={base_url} onClose={() => setQrRoom(null)} />}
            {deleteTarget && <DeleteRoomModal room={deleteTarget} onClose={() => setDeleteTarget(null)} />}
            {residentsRoom && <ResidentsModal room={residentsRoom} onClose={() => setResidentsRoom(null)} />}
        </AdminLayout>
    );
}

function ResidentsModal({ room, onClose }: { room: Room; onClose: () => void }) {
    // One row per bed; residents without a matching bed are listed after.
    const beds = bedLabels(room.capacity).map((label) => ({
        label,
        tenant: room.tenants.find((t) => t.bed_number && sameBed(t.bed_number, label)) ?? null,
    }));
    const unplaced = room.tenants.filter((t) => !beds.some((b) => b.tenant?.tenant_id === t.tenant_id));

    return (
        <div className="fixed inset-0 bg-black/40 flex items-center justify-center p-4 z-50">
            <div className="relative bg-white rounded-2xl w-full max-w-sm p-5">
                <button onClick={onClose} aria-label="Close" className="absolute top-4 right-4 text-neutral-400 hover:text-neutral-600">
                    <X className="w-4 h-4" />
                </button>

                <h2 className="text-base font-semibold text-neutral-900">Room {room.room_number} — Residents</h2>
                <p className="text-xs text-neutral-500 mt-0.5">
                    {room.tenants_count} of {room.capacity} beds occupied
                </p>

                <div className="mt-4 max-h-80 space-y-2 overflow-y-auto">
                    {[...beds.filter((b) => b.tenant), ...unplaced.map((t) => ({ label: '', tenant: t })), ...beds.filter((b) => !b.tenant)].map((b, i) =>
                        b.tenant ? (
                            <div key={`t-${b.tenant.tenant_id}`} className="flex items-center gap-3 rounded-lg border border-neutral-100 bg-neutral-50 px-3 py-2.5">
                                <span className="flex h-9 w-9 shrink-0 items-center justify-center rounded-full border border-rose-200 bg-rose-50 text-xs font-semibold text-rose-500">
                                    {initials(b.tenant.user.full_name)}
                                </span>
                                <div className="min-w-0 flex-1">
                                    <p className="truncate text-sm font-medium text-neutral-900">{b.tenant.user.full_name}</p>
                                    <p className="text-xs text-neutral-500">{b.label ? `Bed ${b.label}` : 'No bed assigned'}</p>
                                </div>
                                <span className="rounded-full bg-emerald-50 px-2.5 py-1 text-[10px] font-medium text-emerald-600">Occupied</span>
                            </div>
                        ) : (
                            <div key={`b-${i}`} className="flex items-center gap-3 rounded-lg border border-neutral-100 bg-neutral-50 px-3 py-2.5">
                                <span className="flex h-9 w-9 shrink-0 items-center justify-center rounded-full border border-dashed border-neutral-300 text-neutral-400">
                                    <BedDouble className="h-4 w-4" />
                                </span>
                                <div className="min-w-0 flex-1">
                                    <p className="text-sm font-medium text-neutral-700">Unassigned</p>
                                    <p className="text-xs text-neutral-500">Bed {b.label}</p>
                                </div>
                                <span className="rounded-full bg-neutral-200 px-2.5 py-1 text-[10px] font-medium text-neutral-600">Available</span>
                            </div>
                        ),
                    )}
                </div>

                <button
                    onClick={onClose}
                    className="mt-4 w-full rounded-lg border border-neutral-300 py-2.5 text-sm text-neutral-700 hover:bg-neutral-50"
                >
                    Close
                </button>
            </div>
        </div>
    );
}

function DeleteRoomModal({ room, onClose }: { room: Room; onClose: () => void }) {
    const [processing, setProcessing] = useState(false);
    const hasTenants = room.tenants_count > 0;

    const confirmDelete = () => {
        router.delete(`/admin/rooms/${room.room_id}`, {
            preserveScroll: true,
            onStart: () => setProcessing(true),
            onFinish: () => {
                setProcessing(false);
                onClose();
            },
        });
    };

    return (
        <div className="fixed inset-0 bg-black/40 flex items-center justify-center p-4 z-50">
            <div className="relative bg-white rounded-2xl w-full max-w-sm p-6 text-center">
                <button
                    onClick={onClose}
                    disabled={processing}
                    aria-label="Close"
                    className="absolute top-4 right-4 text-neutral-400 hover:text-neutral-600"
                >
                    <X className="w-4 h-4" />
                </button>

                <div className="mx-auto w-12 h-12 rounded-full bg-rose-50 flex items-center justify-center">
                    <Trash2 className="w-5 h-5 text-rose-500" />
                </div>

                <h2 className="text-lg font-semibold text-neutral-900 mt-4">Delete room {room.room_number}?</h2>
                <p className="text-sm text-neutral-500 mt-1">
                    This action cannot be undone. The room will be permanently removed from the inventory.
                </p>

                {hasTenants && (
                    <div className="mt-4 rounded-lg bg-amber-50 border border-amber-200 px-3 py-2 text-xs text-amber-700 text-left">
                        This room still has {room.tenants_count} active tenant{room.tenants_count > 1 ? 's' : ''} assigned.
                        Please reassign them before deleting.
                    </div>
                )}

                <div className="mt-6 flex gap-3">
                    <button
                        onClick={onClose}
                        disabled={processing}
                        className="flex-1 py-2.5 rounded-lg border border-neutral-300 text-sm text-neutral-600 hover:bg-neutral-50 disabled:opacity-60"
                    >
                        Cancel
                    </button>
                    <button
                        onClick={confirmDelete}
                        disabled={processing || hasTenants}
                        className="flex-1 py-2.5 rounded-lg bg-rose-600 hover:bg-rose-700 text-white text-sm font-medium disabled:opacity-60 disabled:cursor-not-allowed"
                    >
                        {processing ? 'Deleting...' : 'Delete'}
                    </button>
                </div>
            </div>
        </div>
    );
}

function QrModal({ room, baseUrl, onClose }: { room: Room; baseUrl?: string; onClose: () => void }) {
    const wrapRef = useRef<HTMLDivElement>(null);
    // Uses APP_URL from the server; falls back to the browser address if it's missing.
    const url = `${(baseUrl || window.location.origin).replace(/\/$/, '')}/portal/room/${room.room_id}`;
    const fileName = `qr-${room.room_number.replace(/[^a-z0-9]+/gi, '-').toLowerCase()}`;

    const getDataUrl = () => wrapRef.current?.querySelector('canvas')?.toDataURL('image/png') ?? '';

    const download = () => {
        const a = document.createElement('a');
        a.href = getDataUrl();
        a.download = `${fileName}.png`;
        a.click();
    };

    const print = () => {
        const img = getDataUrl();
        const w = window.open('', '_blank', 'width=480,height=640');
        if (!w) return;
        w.document.write(`<!doctype html><html><head><title>${room.room_number} QR</title>
<style>
  body{font-family:Arial,sans-serif;text-align:center;padding:40px;color:#222}
  h1{margin:0 0 4px;font-size:32px;color:#862846}
  p{margin:0 0 24px;color:#666;font-size:14px}
  img{width:320px;height:320px}
  small{display:block;margin-top:16px;color:#888;font-size:12px}
</style></head><body>
  <h1>${room.room_number}</h1>
  <p>Scan to report an issue, check rent, or view announcements</p>
  <img src="${img}" />
  <small>DormEase · A simpler, smarter way to run a dormitory</small>
  <script>window.onload=function(){window.print();}</script>
</body></html>`);
        w.document.close();
    };

    return (
        <div className="fixed inset-0 bg-black/40 flex items-center justify-center p-4 z-50">
            <div className="relative bg-white rounded-2xl w-full max-w-sm p-6 text-center">
                <button onClick={onClose} aria-label="Close" className="absolute top-4 right-4 text-neutral-400 hover:text-neutral-600">
                    <X className="w-4 h-4" />
                </button>

                <p className="text-xs text-rose-500 font-medium uppercase tracking-wide">Room QR Code</p>
                <h2 className="text-xl font-semibold text-neutral-900 mt-1">{room.room_number}</h2>
                <p className="text-xs text-neutral-500 mt-1">Tenants scan this to open the room page.</p>

                <div ref={wrapRef} className="mt-5 inline-block rounded-2xl border border-neutral-200 p-3 bg-white">
                    <QRCodeCanvas
                        value={url}
                        size={512}
                        level="H"
                        marginSize={1}
                        fgColor="#4a1226"
                        style={{ width: 224, height: 224 }}
                    />
                </div>

                <p className="mt-3 text-[11px] text-neutral-400 break-all">{url}</p>

                <div className="mt-5 flex gap-3">
                    <button
                        onClick={download}
                        className="flex-1 flex items-center justify-center gap-1.5 py-2.5 rounded-lg border border-neutral-300 text-sm text-neutral-700 hover:bg-neutral-50"
                    >
                        <Download className="w-4 h-4" /> Download PNG
                    </button>
                    <button
                        onClick={print}
                        className="flex-1 flex items-center justify-center gap-1.5 py-2.5 rounded-lg text-white text-sm font-medium"
                        style={{ background: 'linear-gradient(90deg, #b3395a 0%, #862846 100%)' }}
                    >
                        <Printer className="w-4 h-4" /> Print
                    </button>
                </div>
            </div>
        </div>
    );
}

function EditRoomModal({ room, onClose }: { room: Room; onClose: () => void }) {
    const { data, setData, put, processing, errors } = useForm({
        room_number: room.room_number,
        capacity: room.capacity,
        monthly_rate: String(room.monthly_rate),
        status: room.status as string,
    });

    const submit: FormEventHandler = (e) => {
        e.preventDefault();
        put(`/admin/rooms/${room.room_id}`, { preserveScroll: true, onSuccess: () => onClose() });
    };

    const input =
        'w-full px-3 py-2 rounded-lg border border-neutral-300 bg-white text-sm text-neutral-900 focus:outline-none focus:ring-2 focus:ring-[#862846]';

    return (
        <div className="fixed inset-0 bg-black/40 flex items-center justify-center p-4 z-50">
            <div className="bg-white rounded-2xl w-full max-w-md p-6 max-h-[92vh] overflow-y-auto">
                <h2 className="text-lg font-semibold text-neutral-900 mb-1">Edit Room</h2>
                <p className="text-sm text-neutral-500 mb-5">Update the room details and its status.</p>

                <form onSubmit={submit} className="space-y-4">
                    <div>
                        <label className="block text-sm font-medium text-neutral-700 mb-1">Room Number</label>
                        <input value={data.room_number} onChange={(e) => setData('room_number', e.target.value)} className={input} />
                        {errors.room_number && <p className="text-rose-500 text-xs mt-1">{errors.room_number}</p>}
                    </div>

                    <div className="grid grid-cols-2 gap-3">
                        <div>
                            <label className="block text-sm font-medium text-neutral-700 mb-1">Bed Capacity</label>
                            <input
                                type="number"
                                min={1}
                                max={20}
                                value={data.capacity}
                                onChange={(e) => setData('capacity', Number(e.target.value))}
                                className={input}
                            />
                            {errors.capacity && <p className="text-rose-500 text-xs mt-1">{errors.capacity}</p>}
                        </div>
                        <div>
                            <label className="block text-sm font-medium text-neutral-700 mb-1">Monthly Rate (₱)</label>
                            <input
                                type="number"
                                min={0}
                                step="0.01"
                                value={data.monthly_rate}
                                onChange={(e) => setData('monthly_rate', e.target.value)}
                                className={input}
                            />
                            {errors.monthly_rate && <p className="text-rose-500 text-xs mt-1">{errors.monthly_rate}</p>}
                        </div>
                    </div>

                    <div>
                        <label className="block text-sm font-medium text-neutral-700 mb-1">Status</label>
                        <select value={data.status} onChange={(e) => setData('status', e.target.value)} className={input}>
                            <option value="available">Available</option>
                            <option value="occupied">Occupied</option>
                            <option value="maintenance">Maintenance</option>
                        </select>
                        {errors.status && <p className="text-rose-500 text-xs mt-1">{errors.status}</p>}
                    </div>

                    <div className="flex gap-3 pt-2">
                        <button
                            type="button"
                            onClick={onClose}
                            className="flex-1 py-2.5 rounded-lg border border-neutral-300 text-sm text-neutral-600 hover:bg-neutral-50"
                        >
                            Cancel
                        </button>
                        <button
                            type="submit"
                            disabled={processing}
                            className="flex-1 py-2.5 rounded-lg text-white text-sm font-medium disabled:opacity-60"
                            style={{ background: 'linear-gradient(90deg, #b3395a 0%, #862846 100%)' }}
                        >
                            {processing ? 'Saving...' : 'Save Changes'}
                        </button>
                    </div>
                </form>
            </div>
        </div>
    );
}

function AddRoomModal({ onClose }: { onClose: () => void }) {
    const { data, setData, post, processing, errors, reset } = useForm({
        room_number: '',
        capacity: 2,
        monthly_rate: '',
        status: 'available',
    });

    const submit: FormEventHandler = (e) => {
        e.preventDefault();
        post('/admin/rooms', {
            onSuccess: () => {
                reset();
                onClose();
            },
        });
    };

    return (
        <div className="fixed inset-0 bg-black/40 flex items-center justify-center p-4 z-50">
            <div className="bg-white rounded-2xl w-full max-w-md p-6">
                <h2 className="text-lg font-semibold text-neutral-900 mb-1">Add Room</h2>
                <p className="text-sm text-neutral-500 mb-5">Register a new room to the dormitory inventory.</p>

                <form onSubmit={submit} className="space-y-4">
                    <div>
                        <label className="block text-sm font-medium text-neutral-700 mb-1">Room Number</label>
                        <input
                            value={data.room_number}
                            onChange={(e) => setData('room_number', e.target.value)}
                            placeholder="e.g. R-101"
                            className="w-full px-3 py-2 rounded-lg border border-neutral-300 text-sm focus:outline-none focus:ring-2 focus:ring-[#862846]"
                        />
                        {errors.room_number && <p className="text-rose-500 text-xs mt-1">{errors.room_number}</p>}
                    </div>

                    <div>
                        <label className="block text-sm font-medium text-neutral-700 mb-1">Bed Capacity</label>
                        <input
                            type="number"
                            min={1}
                            max={20}
                            value={data.capacity}
                            onChange={(e) => setData('capacity', Number(e.target.value))}
                            className="w-full px-3 py-2 rounded-lg border border-neutral-300 text-sm focus:outline-none focus:ring-2 focus:ring-[#862846]"
                        />
                        {errors.capacity && <p className="text-rose-500 text-xs mt-1">{errors.capacity}</p>}
                    </div>

                    <div>
                        <label className="block text-sm font-medium text-neutral-700 mb-1">Monthly Rate (₱)</label>
                        <input
                            type="number"
                            min={0}
                            step="0.01"
                            value={data.monthly_rate}
                            onChange={(e) => setData('monthly_rate', e.target.value)}
                            placeholder="1500"
                            className="w-full px-3 py-2 rounded-lg border border-neutral-300 text-sm focus:outline-none focus:ring-2 focus:ring-[#862846]"
                        />
                        {errors.monthly_rate && <p className="text-rose-500 text-xs mt-1">{errors.monthly_rate}</p>}
                    </div>

                    <div>
                        <label className="block text-sm font-medium text-neutral-700 mb-1">Status</label>
                        <select
                            value={data.status}
                            onChange={(e) => setData('status', e.target.value)}
                            className="w-full px-3 py-2 rounded-lg border border-neutral-300 text-sm"
                        >
                            <option value="available">Available</option>
                            <option value="occupied">Occupied</option>
                            <option value="maintenance">Maintenance</option>
                        </select>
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
                            {processing ? 'Saving...' : 'Add Room'}
                        </button>
                    </div>
                </form>
            </div>
        </div>
    );
}
import AdminLayout from '@/layouts/admin-layout';
import { Head, router, useForm } from '@inertiajs/react';
import { AlertCircle, Check, Copy, Headset, KeyRound, Pencil, Plus, Search, ShieldCheck, Trash2, Users, Wrench, X } from 'lucide-react';
import { FormEventHandler, useEffect, useState } from 'react';

interface Staff {
    staff_id: number;
    position: string;
    status: 'active' | 'inactive';
    hired_date: string | null;
    user: { full_name: string; username: string; contact_number: string | null };
}

interface Credentials {
    full_name: string;
    username: string;
    password: string;
}

interface Props {
    staff: { data: Staff[]; total: number; links: { url: string | null; label: string; active: boolean }[] };
    positions: string[];
    filters: { search?: string; position?: string; status?: string };
    counts: { total: number; active: number; inactive: number; coverage: number; maintenance: number; desk: number };
    status?: string | null;
    credentials?: Credentials | null;
}

const statusStyle: Record<string, string> = {
    active: 'bg-emerald-50 text-emerald-600',
    inactive: 'bg-neutral-100 text-neutral-500',
};

// Only these two roles are available in the filter AND in the Add/Edit form.
// Spelling must match the position names saved in the database.
const ROLES = ['Caretaker', 'Maintenance Staff'];

const initials = (name: string) =>
    name
        .split(' ')
        .filter(Boolean)
        .slice(0, 2)
        .map((p) => p[0])
        .join('')
        .toUpperCase();

const staffCode = (id: number) => `#STF-${String(id).padStart(3, '0')}`;

export default function StaffIndex({ staff, filters, counts, status, credentials }: Props) {
    const [search, setSearch] = useState(filters.search ?? '');
    const [position, setPosition] = useState(filters.position ?? 'all');
    const [statusFilter, setStatusFilter] = useState(filters.status ?? 'all');
    const [modal, setModal] = useState<{ open: boolean; staff: Staff | null }>({ open: false, staff: null });
    const [deleting, setDeleting] = useState<Staff | null>(null);
    const [resetting, setResetting] = useState<Staff | null>(null);
    const [creds, setCreds] = useState<Credentials | null>(credentials ?? null);

    useEffect(() => {
        setCreds(credentials ?? null);
    }, [credentials]);

    const applyFilters = (s: string, p: string, st: string) => {
        router.get(
            '/admin/staff',
            { search: s || undefined, position: p !== 'all' ? p : undefined, status: st !== 'all' ? st : undefined },
            { preserveState: true, replace: true },
        );
    };

    const tabs = [
        { key: 'all', label: `All (${counts.total})` },
        { key: 'active', label: `Active (${counts.active})` },
        { key: 'inactive', label: `Inactive (${counts.inactive})` },
    ];

    return (
        <AdminLayout breadcrumb="Staff">
            <Head title="Staff Management" />

            <div
                className="rounded-2xl p-8 text-white mb-6 flex items-center justify-between"
                style={{ background: 'linear-gradient(120deg, #4a1226 0%, #862846 100%)' }}
            >
                <div>
                    <p className="text-xs text-white/60 uppercase tracking-wide mb-2">Tenant Inventory</p>
                    <h1 className="text-2xl font-semibold mb-1">Staff</h1>
                    <p className="text-white/70 text-sm max-w-sm">Manage staff accounts who help run day-to-day dorm operations.</p>
                </div>
                <button
                    onClick={() => setModal({ open: true, staff: null })}
                    className="flex items-center gap-1.5 px-4 py-2.5 rounded-lg bg-white text-[#7a2440] text-sm font-medium shrink-0"
                >
                    <Plus className="w-4 h-4" /> Add Staff
                </button>
            </div>

            {status && <div className="mb-4 rounded-lg bg-emerald-50 text-emerald-700 text-sm px-4 py-2.5">{status}</div>}

            <div className="grid grid-cols-1 md:grid-cols-4 gap-4 mb-6">
                <SummaryCard icon={<Users className="w-4 h-4" />} label="Total Staff" value={counts.total} sub="Dorm residence team" />
                <SummaryCard icon={<ShieldCheck className="w-4 h-4" />} label="Active on Duty" value={counts.active} sub={`${counts.coverage}% operational coverage`} />
                <SummaryCard icon={<Wrench className="w-4 h-4" />} label="Maintenance" value={counts.maintenance} sub="Repairs & facilities" />
                <SummaryCard icon={<Headset className="w-4 h-4" />} label="Desk & Caretaking" value={counts.desk} sub="Front desk & security" />
            </div>

            <div className="flex flex-wrap items-center gap-3 mb-4">
                <div className="relative flex-1 min-w-[220px] max-w-md">
                    <Search className="absolute left-3 top-1/2 -translate-y-1/2 w-4 h-4 text-neutral-400" />
                    <input
                        value={search}
                        onChange={(e) => setSearch(e.target.value)}
                        onKeyDown={(e) => e.key === 'Enter' && applyFilters(search, position, statusFilter)}
                        placeholder="Search staff by name, position, or phone..."
                        className="w-full pl-9 pr-3 py-2 rounded-lg border border-neutral-300 bg-white text-sm focus:outline-none focus:ring-2 focus:ring-[#862846]"
                    />
                </div>

                <div className="flex gap-1.5">
                    {tabs.map((t) => (
                        <button
                            key={t.key}
                            onClick={() => {
                                setStatusFilter(t.key);
                                applyFilters(search, position, t.key);
                            }}
                            className={`text-xs px-3 py-1.5 rounded-full border ${
                                statusFilter === t.key
                                    ? 'bg-[#862846] text-white border-[#862846]'
                                    : 'bg-white text-neutral-600 border-neutral-300 hover:bg-neutral-50'
                            }`}
                        >
                            {t.label}
                        </button>
                    ))}
                </div>

                <select
                    value={position}
                    onChange={(e) => {
                        setPosition(e.target.value);
                        applyFilters(search, e.target.value, statusFilter);
                    }}
                    className="px-3 py-2 rounded-lg border border-neutral-300 bg-white text-sm"
                >
                    <option value="all">Filter Roles</option>
                    {ROLES.map((p) => (
                        <option key={p} value={p}>
                            {p}
                        </option>
                    ))}
                </select>
            </div>

            <div className="bg-white rounded-2xl border border-neutral-200 overflow-hidden">
                <table className="w-full text-sm">
                    <thead>
                        <tr className="text-left text-xs text-neutral-400 uppercase tracking-wide bg-neutral-50">
                            <th className="px-5 py-3 font-medium">Full Name</th>
                            <th className="px-5 py-3 font-medium">Position</th>
                            <th className="px-5 py-3 font-medium">Contact Number</th>
                            <th className="px-5 py-3 font-medium">Status</th>
                            <th className="px-5 py-3 font-medium text-right">Actions</th>
                        </tr>
                    </thead>
                    <tbody className="divide-y divide-neutral-100">
                        {staff.data.map((s) => (
                            <tr key={s.staff_id}>
                                <td className="px-5 py-4">
                                    <div className="flex items-center gap-3">
                                        <div className="w-9 h-9 rounded-full bg-rose-100 text-[#862846] flex items-center justify-center text-xs font-semibold">
                                            {initials(s.user.full_name)}
                                        </div>
                                        <div>
                                            <p className="font-medium text-neutral-900">{s.user.full_name}</p>
                                            <p className="text-xs text-neutral-400">{staffCode(s.staff_id)}</p>
                                        </div>
                                    </div>
                                </td>
                                <td className="px-5 py-4">
                                    <span className="text-xs px-2.5 py-1 rounded-md bg-neutral-100 text-neutral-700">{s.position}</span>
                                </td>
                                <td className="px-5 py-4 text-neutral-600">{s.user.contact_number ?? '—'}</td>
                                <td className="px-5 py-4">
                                    <span className={`text-xs px-2.5 py-1 rounded-full capitalize ${statusStyle[s.status]}`}>{s.status}</span>
                                </td>
                                <td className="px-5 py-4">
                                    <div className="flex items-center justify-end gap-1.5">
                                        <button title="Reset password" onClick={() => setResetting(s)} className="p-1.5 rounded-md hover:bg-amber-50 text-amber-600">
                                            <KeyRound className="w-4 h-4" />
                                        </button>
                                        <button title="Edit" onClick={() => setModal({ open: true, staff: s })} className="p-1.5 rounded-md hover:bg-neutral-100 text-neutral-500">
                                            <Pencil className="w-4 h-4" />
                                        </button>
                                        <button title="Delete" onClick={() => setDeleting(s)} className="p-1.5 rounded-md hover:bg-rose-50 text-rose-500">
                                            <Trash2 className="w-4 h-4" />
                                        </button>
                                    </div>
                                </td>
                            </tr>
                        ))}
                        {staff.data.length === 0 && (
                            <tr>
                                <td colSpan={5} className="px-5 py-10 text-center text-neutral-400">
                                    No staff found. Click "Add Staff" to create an account.
                                </td>
                            </tr>
                        )}
                    </tbody>
                </table>

                <div className="p-4 flex items-center justify-between border-t border-neutral-100">
                    <p className="text-xs text-neutral-400">
                        Showing {staff.data.length} of {staff.total} staff
                    </p>
                    <div className="flex gap-1">
                        {staff.links.map((link, i) => (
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
                <StaffModal
                    key={modal.staff?.staff_id ?? 'new'}
                    staff={modal.staff}
                    onClose={() => setModal({ open: false, staff: null })}
                />
            )}
            {deleting && <DeleteModal staff={deleting} onClose={() => setDeleting(null)} />}
            {resetting && <ResetPasswordModal staff={resetting} onClose={() => setResetting(null)} />}
            {creds && <CredentialsModal creds={creds} onClose={() => setCreds(null)} />}
        </AdminLayout>
    );
}

function SummaryCard({ icon, label, value, sub }: { icon: React.ReactNode; label: string; value: number; sub: string }) {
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

function StaffModal({ staff, onClose }: { staff: Staff | null; onClose: () => void }) {
    const editing = staff !== null;

    const { data, setData, post, put, processing, errors } = useForm({
        full_name: staff?.user.full_name ?? '',
        username: staff?.user.username ?? '',
        contact_number: staff?.user.contact_number ?? '',
        position: staff?.position ?? '',
        status: staff?.status ?? 'active',
        hired_date: staff?.hired_date?.slice(0, 10) ?? '',
    });

    // Only the two allowed roles. If an existing staff has an older position
    // (e.g. Front Desk), keep it visible so the edit form doesn't go blank.
    const roleOptions = staff?.position && !ROLES.includes(staff.position) ? [...ROLES, staff.position] : ROLES;

    const submit: FormEventHandler = (e) => {
        e.preventDefault();
        const options = { preserveScroll: true, onSuccess: () => onClose() };
        if (editing) {
            put(`/admin/staff/${staff.staff_id}`, options);
        } else {
            post('/admin/staff', options);
        }
    };

    const input = 'w-full px-3 py-2 rounded-lg border border-neutral-300 text-sm focus:outline-none focus:ring-2 focus:ring-[#862846]';
    const label = 'block text-sm font-medium text-neutral-700 mb-1';
    const err = (msg?: string) => msg && <p className="text-rose-500 text-xs mt-1">{msg}</p>;

    return (
        <div className="fixed inset-0 bg-black/40 flex items-center justify-center p-4 z-50">
            <div className="bg-white rounded-2xl w-full max-w-lg p-6 max-h-[90vh] overflow-y-auto">
                <h2 className="text-lg font-semibold text-neutral-900 mb-1">{editing ? 'Edit Staff' : 'Add Staff'}</h2>
                <p className="text-sm text-neutral-500 mb-5">
                    {editing ? 'Update the staff details.' : 'A temporary password will be generated after saving.'}
                </p>

                <form onSubmit={submit} className="space-y-4">
                    <div>
                        <label className={label}>Full Name</label>
                        <input value={data.full_name} onChange={(e) => setData('full_name', e.target.value)} className={input} />
                        {err(errors.full_name)}
                    </div>

                    <div className="grid grid-cols-2 gap-3">
                        <div>
                            <label className={label}>Username</label>
                            <input value={data.username} onChange={(e) => setData('username', e.target.value)} className={input} />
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
                            <label className={label}>Position</label>
                            <select value={data.position} onChange={(e) => setData('position', e.target.value)} className={input}>
                                <option value="">Select a position</option>
                                {roleOptions.map((p) => (
                                    <option key={p} value={p}>
                                        {p}
                                    </option>
                                ))}
                            </select>
                            {err(errors.position)}
                        </div>
                        <div>
                            <label className={label}>Status</label>
                            <select
                                value={data.status}
                                onChange={(e) => setData('status', e.target.value as Staff['status'])}
                                className={input}
                            >
                                <option value="active">Active</option>
                                <option value="inactive">Inactive</option>
                            </select>
                        </div>
                    </div>

                    <div>
                        <label className={label}>Hired Date</label>
                        <input type="date" value={data.hired_date} onChange={(e) => setData('hired_date', e.target.value)} className={input} />
                        {err(errors.hired_date)}
                    </div>

                    <div className="flex gap-3 pt-2">
                        <button type="button" onClick={onClose} className="flex-1 py-2.5 rounded-lg border border-neutral-300 text-sm text-neutral-600">
                            Cancel
                        </button>
                        <button
                            type="submit"
                            disabled={processing}
                            className="flex-1 py-2.5 rounded-lg text-white text-sm font-medium disabled:opacity-60"
                            style={{ background: 'linear-gradient(90deg, #b3395a 0%, #862846 100%)' }}
                        >
                            {processing ? 'Saving...' : editing ? 'Save Changes' : 'Add Staff'}
                        </button>
                    </div>
                </form>
            </div>
        </div>
    );
}

function DeleteModal({ staff, onClose }: { staff: Staff; onClose: () => void }) {
    const [processing, setProcessing] = useState(false);

    const confirmDelete = () => {
        router.delete(`/admin/staff/${staff.staff_id}`, {
            preserveScroll: true,
            onStart: () => setProcessing(true),
            onFinish: () => setProcessing(false),
            onSuccess: () => onClose(),
        });
    };

    return (
        <div className="fixed inset-0 bg-black/40 flex items-center justify-center p-4 z-50">
            <div className="relative bg-white rounded-2xl w-full max-w-sm p-6 text-center">
                <button onClick={onClose} aria-label="Close" className="absolute top-4 right-4 text-neutral-400 hover:text-neutral-600">
                    <X className="w-4 h-4" />
                </button>

                <div className="w-14 h-14 rounded-full bg-rose-50 flex items-center justify-center mx-auto mb-4">
                    <div className="w-8 h-8 rounded-full bg-red-600 text-white flex items-center justify-center">
                        <AlertCircle className="w-5 h-5" />
                    </div>
                </div>

                <h2 className="text-base font-semibold text-neutral-900 mb-2">Remove {staff.user.full_name}?</h2>
                <p className="text-sm text-neutral-500 mb-6">
                    This will permanently delete their staff account. This cannot be undone. To keep the record, set their status to Inactive instead.
                </p>

                <div className="flex gap-3">
                    <button onClick={onClose} className="flex-1 py-2.5 rounded-lg bg-neutral-100 text-sm font-medium text-neutral-700 hover:bg-neutral-200">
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

function ResetPasswordModal({ staff, onClose }: { staff: Staff; onClose: () => void }) {
    const [processing, setProcessing] = useState(false);

    const confirmReset = () => {
        router.post(
            `/admin/staff/${staff.staff_id}/reset-password`,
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
                <button onClick={onClose} aria-label="Close" className="absolute top-4 right-4 text-neutral-400 hover:text-neutral-600">
                    <X className="w-4 h-4" />
                </button>

                <div className="w-14 h-14 rounded-full bg-amber-50 flex items-center justify-center mx-auto mb-4">
                    <div className="w-8 h-8 rounded-full bg-amber-500 text-white flex items-center justify-center">
                        <KeyRound className="w-4 h-4" />
                    </div>
                </div>

                <h2 className="text-base font-semibold text-neutral-900 mb-2">Reset password for {staff.user.full_name}?</h2>
                <p className="text-sm text-neutral-500 mb-6">
                    A new temporary password will be generated. Their old password will stop working right away.
                </p>

                <div className="flex gap-3">
                    <button onClick={onClose} className="flex-1 py-2.5 rounded-lg bg-neutral-100 text-sm font-medium text-neutral-700 hover:bg-neutral-200">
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

    const copy = async () => {
        await navigator.clipboard.writeText(`Username: ${creds.username}\nTemporary password: ${creds.password}`);
        setCopied(true);
        setTimeout(() => setCopied(false), 2000);
    };

    return (
        <div className="fixed inset-0 bg-black/40 flex items-center justify-center p-4 z-[60]">
            <div className="bg-white rounded-2xl w-full max-w-md p-6">
                <h2 className="text-lg font-semibold text-neutral-900 mb-1">Temporary credentials</h2>
                <p className="text-sm text-neutral-500 mb-4">
                    Give these to {creds.full_name}. The password is shown only once, so copy it now.
                </p>

                <div className="rounded-xl bg-neutral-50 border border-neutral-200 p-4 space-y-2 text-sm mb-4">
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
                        {copied ? 'Copied' : 'Copy'}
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
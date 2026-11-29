import { AddressPicker, SelectOrOther } from '@/components/apply-fields';
import AdminLayout from '@/layouts/admin-layout';
import { COURSES, SCHOOLS } from '@/lib/apply-options';
import { Head, Link, router } from '@inertiajs/react';
import { Check, CheckCircle2, ClipboardCheck, Copy, Eye, Printer, Search, UserPlus, X, XCircle } from 'lucide-react';
import { ReactNode, useEffect, useState } from 'react';

interface Application {
    application_id: number;
    reference: string;
    full_name: string;
    gender: string;
    age: number;
    birth_date: string | null;
    mobile_number: string;
    email: string | null;
    address: string;
    father_name: string | null;
    father_contact: string | null;
    mother_maiden_name: string | null;
    mother_contact: string | null;
    medical_conditions: string | null;
    course: string | null;
    school: string | null;
    room_id: number | null;
    room_number: string | null;
    room_rate: number | null;
    deposit: number | null;
    status: 'pending' | 'approved' | 'rejected';
    admin_remarks: string | null;
    tenant_id: number | null;
    created_at: string | null;
    reviewed_at: string | null;
}

interface RoomOption {
    room_id: number;
    room_number: string;
    status: string;
    monthly_rate: number;
    free: number;
}

interface Credentials {
    full_name: string;
    username: string;
    password: string;
}

interface Props {
    applications: {
        data: Application[];
        total: number;
        links: { url: string | null; label: string; active: boolean }[];
    };
    rooms: RoomOption[];
    filters: { search?: string; status?: string };
    counts: { pending: number; approved: number; rejected: number };
    status?: string | null;
    contractId?: number | null;
    credentials?: Credentials | null;
}

type Errors = Record<string, string>;

const badge: Record<string, string> = {
    pending: 'bg-amber-50 text-amber-600',
    approved: 'bg-emerald-50 text-emerald-600',
    rejected: 'bg-rose-50 text-rose-600',
};

const date = (iso: string | null) =>
    iso ? new Date(iso).toLocaleDateString('en-PH', { month: 'short', day: 'numeric', year: 'numeric' }) : '—';

const btn = 'px-3 py-1.5 rounded-lg text-xs font-medium';
const gradient = { background: 'linear-gradient(90deg, #b3395a 0%, #862846 100%)' };

export default function ApplicationsIndex({ applications, rooms, filters, counts, status, contractId, credentials }: Props) {
    const [search, setSearch] = useState(filters.search ?? '');
    const [tab, setTab] = useState(filters.status ?? 'all');
    const [viewing, setViewing] = useState<Application | null>(null);
    const [approving, setApproving] = useState<Application | null>(null);
    const [rejecting, setRejecting] = useState<Application | null>(null);
    const [walkIn, setWalkIn] = useState(false);
    const [creds, setCreds] = useState<Credentials | null>(credentials ?? null);

    useEffect(() => setCreds(credentials ?? null), [credentials]);

    const apply = (s: string, st: string) =>
        router.get(
            '/admin/applications',
            { search: s || undefined, status: st !== 'all' ? st : undefined },
            { preserveState: true, replace: true },
        );

    const tabs = [
        { key: 'all', label: 'All' },
        { key: 'pending', label: `Pending (${counts.pending})` },
        { key: 'approved', label: `Approved (${counts.approved})` },
        { key: 'rejected', label: `Rejected (${counts.rejected})` },
    ];

    return (
        <AdminLayout breadcrumb="Applications">
            <Head title="Tenant Applications" />

            <div
                className="rounded-2xl p-8 text-white mb-6"
                style={{ background: 'linear-gradient(120deg, #4a1226 0%, #862846 100%)' }}
            >
                <p className="text-xs text-white/60 uppercase tracking-wide mb-2">Online Applications</p>
                <h1 className="text-2xl font-semibold mb-1">Tenant Applications</h1>
                <p className="text-white/70 text-sm max-w-md">
                    Review visitors’ applications. Approving one adds them as a tenant automatically.
                </p>
                <button
                    onClick={() => setWalkIn(true)}
                    className="mt-4 inline-flex items-center gap-2 rounded-lg bg-white px-4 py-2 text-sm font-medium text-[#862846] hover:bg-rose-50"
                >
                    <UserPlus className="h-4 w-4" /> Walk-in application
                </button>
            </div>

            {status && (
                <div className="mb-4 flex flex-wrap items-center justify-between gap-2 rounded-lg bg-emerald-50 text-emerald-700 text-sm px-4 py-2.5">
                    <span>{status}</span>
                    {contractId && (
                        <a
                            href={`/admin/applications/${contractId}/contract`}
                            target="_blank"
                            rel="noreferrer"
                            className="inline-flex items-center gap-1.5 rounded-md bg-emerald-600 px-3 py-1 text-xs font-medium text-white hover:bg-emerald-700"
                        >
                            <Printer className="h-3.5 w-3.5" /> Print contract
                        </a>
                    )}
                </div>
            )}

            <div className="flex flex-wrap items-center gap-3 mb-4">
                <div className="flex gap-1 rounded-lg bg-white border border-neutral-200 p-1">
                    {tabs.map((t) => (
                        <button
                            key={t.key}
                            onClick={() => {
                                setTab(t.key);
                                apply(search, t.key);
                            }}
                            className={`px-3 py-1.5 rounded-md text-sm ${
                                tab === t.key ? 'bg-[#862846] text-white' : 'text-neutral-600 hover:bg-neutral-50'
                            }`}
                        >
                            {t.label}
                        </button>
                    ))}
                </div>
                <div className="relative flex-1 min-w-[220px] max-w-md">
                    <Search className="w-4 h-4 text-neutral-400 absolute left-3 top-1/2 -translate-y-1/2" />
                    <input
                        value={search}
                        onChange={(e) => setSearch(e.target.value)}
                        onKeyDown={(e) => e.key === 'Enter' && apply(search, tab)}
                        placeholder="Search name, reference or mobile…"
                        className="w-full h-10 pl-9 pr-3 rounded-lg border border-neutral-200 bg-white text-sm focus:outline-none focus:border-[#862846]"
                    />
                </div>
            </div>

            <div className="rounded-2xl bg-white border border-neutral-200 overflow-hidden">
                {applications.data.length === 0 ? (
                    <div className="py-16 text-center text-sm text-neutral-500">
                        <ClipboardCheck className="w-8 h-8 mx-auto mb-2 text-neutral-300" />
                        No applications yet.
                    </div>
                ) : (
                    <table className="w-full text-sm">
                        <thead className="text-left text-xs text-neutral-500 border-b border-neutral-100">
                            <tr>
                                <th className="px-5 py-3 font-medium">Applicant</th>
                                <th className="px-5 py-3 font-medium">Room</th>
                                <th className="px-5 py-3 font-medium">Applied</th>
                                <th className="px-5 py-3 font-medium">Status</th>
                                <th className="px-5 py-3 font-medium text-right">Actions</th>
                            </tr>
                        </thead>
                        <tbody>
                            {applications.data.map((a) => (
                                <tr key={a.application_id} className="border-b border-neutral-50 last:border-0">
                                    <td className="px-5 py-4">
                                        <p className="font-medium text-neutral-900">{a.full_name}</p>
                                        <p className="text-xs text-neutral-500">
                                            {a.reference} · {a.mobile_number}
                                        </p>
                                    </td>
                                    <td className="px-5 py-4 text-neutral-700">{a.room_number ?? '—'}</td>
                                    <td className="px-5 py-4 text-neutral-700">{date(a.created_at)}</td>
                                    <td className="px-5 py-4">
                                        <span className={`text-xs px-2.5 py-1 rounded-full capitalize ${badge[a.status]}`}>
                                            {a.status}
                                        </span>
                                    </td>
                                    <td className="px-5 py-4">
                                        <div className="flex justify-end flex-wrap gap-1.5">
                                            <button
                                                onClick={() => setViewing(a)}
                                                className={`${btn} border border-neutral-200 text-neutral-700 flex items-center gap-1`}
                                            >
                                                <Eye className="w-3.5 h-3.5" /> View
                                            </button>
                                            {a.status !== 'rejected' && (
                                                <a
                                                    href={`/admin/applications/${a.application_id}/contract`}
                                                    target="_blank"
                                                    rel="noreferrer"
                                                    className={`${btn} border border-neutral-200 text-neutral-700 flex items-center gap-1`}
                                                >
                                                    <Printer className="w-3.5 h-3.5" /> Contract
                                                </a>
                                            )}
                                            {a.status === 'pending' && (
                                                <>
                                                    <button
                                                        onClick={() => setRejecting(a)}
                                                        className={`${btn} bg-rose-50 text-rose-600`}
                                                    >
                                                        Reject
                                                    </button>
                                                    <button
                                                        onClick={() => setApproving(a)}
                                                        className={`${btn} text-white`}
                                                        style={gradient}
                                                    >
                                                        Approve
                                                    </button>
                                                </>
                                            )}
                                            {a.status === 'approved' && (
                                                <Link href="/admin/tenants" className={`${btn} bg-emerald-50 text-emerald-600`}>
                                                    View tenant
                                                </Link>
                                            )}
                                        </div>
                                    </td>
                                </tr>
                            ))}
                        </tbody>
                    </table>
                )}
            </div>

            {applications.links.length > 3 && (
                <div className="flex gap-1 mt-4 justify-end">
                    {applications.links.map((l, i) => (
                        <button
                            key={i}
                            disabled={!l.url}
                            onClick={() => l.url && router.get(l.url, {}, { preserveState: true })}
                            className={`px-3 py-1.5 rounded-md text-sm ${
                                l.active ? 'bg-[#862846] text-white' : 'bg-white border border-neutral-200 text-neutral-600'
                            } disabled:opacity-40`}
                            dangerouslySetInnerHTML={{ __html: l.label }}
                        />
                    ))}
                </div>
            )}

            {viewing && <DetailsModal a={viewing} onClose={() => setViewing(null)} />}
            {walkIn && <WalkInModal rooms={rooms} onClose={() => setWalkIn(false)} />}
            {approving && <ApproveModal a={approving} rooms={rooms} onClose={() => setApproving(null)} />}
            {rejecting && <RejectModal a={rejecting} onClose={() => setRejecting(null)} />}
            {creds && <CredentialsModal creds={creds} onClose={() => setCreds(null)} />}
        </AdminLayout>
    );
}

function Modal({ title, onClose, children, wide }: { title: string; onClose: () => void; children: ReactNode; wide?: boolean }) {
    return (
        <div className="fixed inset-0 bg-black/40 flex items-center justify-center p-4 z-50">
            <div className={`relative bg-white rounded-2xl w-full ${wide ? 'max-w-xl' : 'max-w-md'} max-h-[90vh] overflow-y-auto p-6`}>
                <button onClick={onClose} aria-label="Close" className="absolute top-4 right-4 text-neutral-400 hover:text-neutral-600">
                    <X className="w-4 h-4" />
                </button>
                <h2 className="text-lg font-semibold text-neutral-900 mb-4 pr-6">{title}</h2>
                {children}
            </div>
        </div>
    );
}

const Row = ({ label, value }: { label: string; value: ReactNode }) => (
    <div className="flex justify-between gap-4 py-1.5 text-sm border-b border-neutral-50 last:border-0">
        <span className="text-neutral-500 shrink-0">{label}</span>
        <span className="text-neutral-900 text-right">{value || '—'}</span>
    </div>
);

function DetailsModal({ a, onClose }: { a: Application; onClose: () => void }) {
    return (
        <Modal title={a.full_name} onClose={onClose} wide>
            <Row label="Reference" value={a.reference} />
            <Row label="Gender / Age" value={`${a.gender} · ${a.age}`} />
            <Row label="Date of birth" value={date(a.birth_date)} />
            <Row label="Mobile" value={a.mobile_number} />
            <Row label="Email" value={a.email} />
            <Row label="Address" value={a.address} />
            <Row label="Father" value={a.father_name && `${a.father_name} · ${a.father_contact}`} />
            <Row label="Mother (maiden name)" value={a.mother_maiden_name && `${a.mother_maiden_name} · ${a.mother_contact}`} />
            <Row label="Medical conditions" value={a.medical_conditions} />
            <Row label="Course" value={a.course} />
            <Row label="School" value={a.school} />
            <Row label="Requested room" value={a.room_number} />
            {a.admin_remarks && <Row label="Remarks" value={a.admin_remarks} />}
        </Modal>
    );
}

function ApproveModal({ a, rooms, onClose }: { a: Application; rooms: RoomOption[]; onClose: () => void }) {
    const selectable = rooms.filter((r) => r.status !== 'maintenance' && (r.free > 0 || r.room_id === a.room_id));
    const [roomId, setRoomId] = useState(String(a.room_id ?? selectable[0]?.room_id ?? ''));
    const [bed, setBed] = useState('');
    const [deposit, setDeposit] = useState(String(a.room_rate ?? ''));
    const [moveIn, setMoveIn] = useState('');
    const [errors, setErrors] = useState<Errors>({});
    const [processing, setProcessing] = useState(false);

    const onRoom = (id: string) => {
        setRoomId(id);
        const r = rooms.find((x) => String(x.room_id) === id);
        if (r) setDeposit(String(r.monthly_rate)); // deposit matches the monthly rate
    };

    const submit = () =>
        router.post(
            `/admin/applications/${a.application_id}/approve`,
            { room_id: roomId, bed_number: bed || null, deposit: deposit || null, move_in_date: moveIn || null },
            {
                preserveScroll: true,
                onStart: () => setProcessing(true),
                onFinish: () => setProcessing(false),
                onError: (e) => setErrors(e as Errors),
                onSuccess: onClose,
            },
        );

    const field = 'w-full h-10 rounded-lg border border-neutral-300 px-3 text-sm focus:outline-none focus:border-[#862846]';

    return (
        <Modal title={`Approve ${a.full_name}?`} onClose={onClose}>
            <p className="text-sm text-neutral-500 mb-4">
                They will be added as a tenant (Pending move-in) using the username and password they chose, and will see the
                “proceed to the dormitory” message. Set the room and deposit for the contract.
            </p>
            {(errors.application || errors.room_id) && (
                <p className="text-sm text-rose-600 bg-rose-50 rounded-lg px-3 py-2 mb-3">
                    {errors.application ?? errors.room_id}
                </p>
            )}
            <div className="space-y-3">
                <label className="block text-xs font-medium text-neutral-600">
                    Room
                    <select className={`${field} mt-1`} value={roomId} onChange={(e) => onRoom(e.target.value)}>
                        {selectable.map((r) => (
                            <option key={r.room_id} value={r.room_id}>
                                {r.room_number} · {r.free} free
                            </option>
                        ))}
                    </select>
                </label>
                <div className="grid grid-cols-2 gap-3">
                    <label className="block text-xs font-medium text-neutral-600">
                        Bed (optional)
                        <input className={`${field} mt-1`} value={bed} onChange={(e) => setBed(e.target.value)} placeholder="A" />
                    </label>
                    <label className="block text-xs font-medium text-neutral-600">
                        Deposit (₱)
                        <input
                            type="number"
                            min="0"
                            className={`${field} mt-1`}
                            value={deposit}
                            onChange={(e) => setDeposit(e.target.value)}
                        />
                    </label>
                </div>
                <label className="block text-xs font-medium text-neutral-600">
                    Move-in date (optional, defaults to today)
                    <input type="date" className={`${field} mt-1`} value={moveIn} onChange={(e) => setMoveIn(e.target.value)} />
                </label>
            </div>
            <div className="flex gap-3 mt-6">
                <button onClick={onClose} className="flex-1 py-2.5 rounded-lg bg-neutral-100 text-sm font-medium text-neutral-700">
                    Cancel
                </button>
                <button
                    onClick={submit}
                    disabled={processing || !roomId}
                    className="flex-1 flex items-center justify-center gap-1.5 py-2.5 rounded-lg text-white text-sm font-medium disabled:opacity-60"
                    style={gradient}
                >
                    <CheckCircle2 className="w-4 h-4" /> {processing ? 'Approving…' : 'Approve'}
                </button>
            </div>
        </Modal>
    );
}

const emptyWalkIn = {
    last_name: '',
    first_name: '',
    middle_name: '',
    gender: '',
    birth_date: '',
    mobile_number: '',
    email: '',
    address: '',
    father_name: '',
    father_contact: '',
    mother_maiden_name: '',
    mother_contact: '',
    medical_conditions: '',
    course: '',
    school: '',
    room_id: '',
    bed_number: '',
    deposit: '',
    move_in_date: '',
    approve_now: true,
};

function WalkLabel({
    text,
    name,
    errors,
    children,
    full,
}: {
    text: string;
    name: string;
    errors: Errors;
    children: ReactNode;
    full?: boolean;
}) {
    return (
        <label className={`block text-xs font-medium text-neutral-600 ${full ? 'sm:col-span-2' : ''}`}>
            {text}
            <div className="mt-1">{children}</div>
            {errors[name] && <span className="mt-1 block text-xs text-rose-600">{errors[name]}</span>}
        </label>
    );
}

/** Front-desk form for someone who comes in person: same sheet as the online application. */
function WalkInModal({ rooms, onClose }: { rooms: RoomOption[]; onClose: () => void }) {
    const [f, setF] = useState(emptyWalkIn);
    const [errors, setErrors] = useState<Errors>({});
    const [processing, setProcessing] = useState(false);

    const selectable = rooms.filter((r) => r.status !== 'maintenance' && r.free > 0);
    const field = 'w-full h-10 rounded-lg border border-neutral-300 bg-white px-3 text-sm text-neutral-900 focus:outline-none focus:border-[#862846]';
    const set = (k: keyof typeof emptyWalkIn) => ({
        value: f[k] as string,
        onChange: (e: { target: { value: string } }) => setF((prev) => ({ ...prev, [k]: e.target.value })),
    });

    const pickRoom = (id: string) => {
        const room = rooms.find((r) => String(r.room_id) === id);
        setF((prev) => ({ ...prev, room_id: id, deposit: prev.deposit || (room ? String(room.monthly_rate) : '') }));
    };

    const submit = () =>
        router.post('/admin/applications/walk-in', f, {
            preserveScroll: true,
            onStart: () => {
                setProcessing(true);
                setErrors({});
            },
            onFinish: () => setProcessing(false),
            onError: (e) => setErrors(e as Errors),
            onSuccess: onClose,
        });

    return (
        <Modal title="Walk-in application" onClose={onClose} wide>
            <p className="mb-4 text-sm text-neutral-500">
                Fill in the Tenant Information Sheet for someone who came in person. Tick “Approve right away” to make them a
                tenant now, then print the contract.
            </p>

            <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
                <WalkLabel errors={errors} text="Last name *" name="last_name"><input className={field} {...set('last_name')} /></WalkLabel>
                <WalkLabel errors={errors} text="First name *" name="first_name"><input className={field} {...set('first_name')} /></WalkLabel>
                <WalkLabel errors={errors} text="Middle name" name="middle_name"><input className={field} {...set('middle_name')} /></WalkLabel>
                <WalkLabel errors={errors} text="Gender *" name="gender">
                    <select className={field} {...set('gender')}>
                        <option value="">Select…</option>
                        <option>Male</option>
                        <option>Female</option>
                    </select>
                </WalkLabel>
                <WalkLabel errors={errors} text="Date of birth *" name="birth_date"><input type="date" className={field} {...set('birth_date')} /></WalkLabel>
                <WalkLabel errors={errors} text="Mobile number *" name="mobile_number"><input className={field} inputMode="tel" {...set('mobile_number')} /></WalkLabel>
                <WalkLabel errors={errors} text="Email (optional, login details are sent here)" name="email" full>
                    <input type="email" className={field} {...set('email')} />
                </WalkLabel>
                <WalkLabel errors={errors} text="Permanent home address *" name="address" full>
                    <AddressPicker onChange={(address) => setF((prev) => ({ ...prev, address }))} />
                </WalkLabel>
                <WalkLabel errors={errors} text="Full name of father" name="father_name"><input className={field} {...set('father_name')} /></WalkLabel>
                <WalkLabel errors={errors} text="Father’s contact number" name="father_contact"><input className={field} inputMode="tel" {...set('father_contact')} /></WalkLabel>
                <WalkLabel errors={errors} text="Mother’s maiden name" name="mother_maiden_name"><input className={field} {...set('mother_maiden_name')} /></WalkLabel>
                <WalkLabel errors={errors} text="Mother’s contact number" name="mother_contact"><input className={field} inputMode="tel" {...set('mother_contact')} /></WalkLabel>
                <WalkLabel errors={errors} text="Course" name="course">
                    <SelectOrOther options={COURSES} placeholder="Select course" onChange={(v) => setF((p) => ({ ...p, course: v }))} />
                </WalkLabel>
                <WalkLabel errors={errors} text="School" name="school">
                    <SelectOrOther options={SCHOOLS} placeholder="Select school" onChange={(v) => setF((p) => ({ ...p, school: v }))} />
                </WalkLabel>
                <WalkLabel errors={errors} text="Medical conditions (write “None” if none)" name="medical_conditions" full>
                    <textarea rows={2} className="w-full rounded-lg border border-neutral-300 bg-white px-3 py-2 text-sm text-neutral-900 focus:outline-none focus:border-[#862846]" {...set('medical_conditions')} />
                </WalkLabel>
            </div>

            <div className="mt-5 border-t border-neutral-100 pt-4">
                <p className="mb-3 text-sm font-semibold text-[#862846]">Room and contract</p>
                <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
                    <WalkLabel errors={errors} text="Room *" name="room_id" full>
                        <select className={field} value={f.room_id} onChange={(e) => pickRoom(e.target.value)}>
                            <option value="">{selectable.length ? 'Select a room…' : 'No rooms with a free bed'}</option>
                            {selectable.map((r) => (
                                <option key={r.room_id} value={r.room_id}>
                                    {r.room_number} · {r.free} free
                                </option>
                            ))}
                        </select>
                    </WalkLabel>
                    <WalkLabel errors={errors} text="Bed (optional)" name="bed_number"><input className={field} placeholder="A" {...set('bed_number')} /></WalkLabel>
                    <WalkLabel errors={errors} text="Deposit (₱)" name="deposit"><input type="number" min="0" className={field} {...set('deposit')} /></WalkLabel>
                    <WalkLabel errors={errors} text="Move-in date (defaults to today)" name="move_in_date" full>
                        <input type="date" className={field} {...set('move_in_date')} />
                    </WalkLabel>
                </div>

                <label className="mt-4 flex items-start gap-2.5 text-sm text-neutral-700">
                    <input
                        type="checkbox"
                        className="mt-0.5 h-4 w-4 accent-[#862846]"
                        checked={f.approve_now}
                        onChange={(e) => setF((prev) => ({ ...prev, approve_now: e.target.checked }))}
                    />
                    <span>Approve right away (make them a tenant now and create their account)</span>
                </label>
            </div>

            <div className="mt-6 flex gap-3">
                <button onClick={onClose} className="flex-1 rounded-lg bg-neutral-100 py-2.5 text-sm font-medium text-neutral-700">
                    Cancel
                </button>
                <button
                    onClick={submit}
                    disabled={processing || !f.room_id}
                    className="flex-1 rounded-lg py-2.5 text-sm font-medium text-white disabled:opacity-60"
                    style={gradient}
                >
                    {processing ? 'Saving…' : f.approve_now ? 'Save and approve' : 'Save as pending'}
                </button>
            </div>
        </Modal>
    );
}

function RejectModal({ a, onClose }: { a: Application; onClose: () => void }) {
    const [remarks, setRemarks] = useState('');
    const [processing, setProcessing] = useState(false);

    const submit = () =>
        router.post(
            `/admin/applications/${a.application_id}/reject`,
            { admin_remarks: remarks || null },
            {
                preserveScroll: true,
                onStart: () => setProcessing(true),
                onFinish: () => setProcessing(false),
                onSuccess: onClose,
            },
        );

    return (
        <Modal title={`Reject ${a.full_name}?`} onClose={onClose}>
            <label className="block text-xs font-medium text-neutral-600">
                Reason (optional, the applicant can see this)
                <textarea
                    rows={3}
                    value={remarks}
                    onChange={(e) => setRemarks(e.target.value)}
                    className="w-full mt-1 rounded-lg border border-neutral-300 px-3 py-2 text-sm focus:outline-none focus:border-[#862846]"
                />
            </label>
            <div className="flex gap-3 mt-6">
                <button onClick={onClose} className="flex-1 py-2.5 rounded-lg bg-neutral-100 text-sm font-medium text-neutral-700">
                    Cancel
                </button>
                <button
                    onClick={submit}
                    disabled={processing}
                    className="flex-1 flex items-center justify-center gap-1.5 py-2.5 rounded-lg bg-rose-600 text-white text-sm font-medium disabled:opacity-60"
                >
                    <XCircle className="w-4 h-4" /> {processing ? 'Rejecting…' : 'Reject'}
                </button>
            </div>
        </Modal>
    );
}

function CredentialsModal({ creds, onClose }: { creds: Credentials; onClose: () => void }) {
    const [copied, setCopied] = useState(false);
    const loginUrl = `${window.location.origin}/login`;
    const first = creds.full_name.split(' ')[0];
    const message = `Hi ${first}, here are your DormEase login details.\nLogin: ${loginUrl}\nUsername: ${creds.username}\nTemporary password: ${creds.password}\nYou will set your own password on first login.`;

    const copy = async () => {
        await navigator.clipboard.writeText(message);
        setCopied(true);
        setTimeout(() => setCopied(false), 2000);
    };

    return (
        <div className="fixed inset-0 bg-black/40 flex items-center justify-center p-4 z-[60]">
            <div className="bg-white rounded-2xl w-full max-w-md p-6">
                <h2 className="text-lg font-semibold text-neutral-900 mb-1">Email not sent</h2>
                <p className="text-sm text-neutral-500 mb-4">
                    {creds.full_name} is now a tenant, but we couldn’t email their login details. Please give these to them
                    yourself. The password is shown only once.
                </p>
                <div className="rounded-xl bg-neutral-50 border border-neutral-200 p-4 space-y-2 text-sm mb-4">
                    <div className="flex justify-between">
                        <span className="text-neutral-500">Username</span>
                        <span className="font-mono font-medium">{creds.username}</span>
                    </div>
                    <div className="flex justify-between">
                        <span className="text-neutral-500">Temporary password</span>
                        <span className="font-mono font-medium">{creds.password}</span>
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
                    <button onClick={onClose} className="flex-1 py-2.5 rounded-lg text-white text-sm font-medium" style={gradient}>
                        Done
                    </button>
                </div>
            </div>
        </div>
    );
}
import AdminLayout from '@/layouts/admin-layout';
import { Head, router, useForm } from '@inertiajs/react';
import { AlertCircle, Building2, Clock, Globe, Lock, Megaphone, Pencil, Plus, Send, Trash2, UserRound, Users, X } from 'lucide-react';
import { FormEventHandler, ReactNode, useState } from 'react';

type Audience = 'public' | 'tenants' | 'guests';

interface AnnouncementItem {
    announcement_id: number;
    title: string;
    message: string;
    audience?: Audience;
    posted_at: string;
    poster: { user_id: number; full_name: string } | null;
}

interface Props {
    announcements?: AnnouncementItem[];
    tenantCount?: number;
    postedToday?: number;
    status?: string | null;
}

const audienceOptions: { value: Audience; label: string; short: string; help: string; badge: string; icon: ReactNode; reach: string }[] = [
    {
        value: 'public',
        label: 'Public',
        short: 'Public · Everyone',
        help: 'Shown to everyone: guests on the room portal and logged-in tenants.',
        badge: 'bg-sky-50 text-sky-600',
        icon: <Globe className="w-3 h-3" />,
        reach: 'both the guest room portal and every tenant dashboard',
    },
    {
        value: 'tenants',
        label: 'Private',
        short: 'Private · Tenants only',
        help: 'Shown only to logged-in tenants. Guests will not see it.',
        badge: 'bg-rose-50 text-rose-600',
        icon: <Lock className="w-3 h-3" />,
        reach: 'every tenant dashboard',
    },
    {
        value: 'guests',
        label: 'Guests only',
        short: 'Guests only',
        help: 'Shown only to visitors who are not logged in (room portal).',
        badge: 'bg-amber-50 text-amber-600',
        icon: <UserRound className="w-3 h-3" />,
        reach: 'the guest room portal',
    },
];

const getAudience = (value?: Audience) => audienceOptions.find((o) => o.value === value) ?? audienceOptions[0];

const formatDate = (date: string) => {
    const d = new Date(date);
    return `${d.toLocaleDateString([], { month: 'long', day: 'numeric', year: 'numeric' })} · ${d.toLocaleTimeString([], {
        hour: 'numeric',
        minute: '2-digit',
    })}`;
};

export default function AnnouncementsIndex({ announcements = [], tenantCount = 0, postedToday = 0, status }: Props) {
    const [editing, setEditing] = useState<AnnouncementItem | null>(null);
    const [creating, setCreating] = useState(false);
    const [deleting, setDeleting] = useState<AnnouncementItem | null>(null);

    const statCard = (label: string, value: string, sub: string, icon: ReactNode) => (
        <div className="flex items-center justify-between bg-white border border-neutral-200 rounded-xl p-4">
            <div>
                <p className="text-[10px] text-neutral-400 uppercase tracking-wide mb-1">{label}</p>
                <p className="text-2xl font-semibold text-[#862846] leading-none">{value}</p>
                <p className="text-[11px] text-neutral-400 mt-1.5">{sub}</p>
            </div>
            <div className="w-9 h-9 rounded-lg bg-neutral-100 text-neutral-500 flex items-center justify-center">{icon}</div>
        </div>
    );

    return (
        <AdminLayout breadcrumb="Announcements">
            <Head title="Announcements" />

            <div
                className="rounded-2xl p-8 text-white mb-6 flex items-center justify-between"
                style={{ background: 'linear-gradient(120deg, #4a1226 0%, #862846 100%)' }}
            >
                <div>
                    <p className="flex items-center gap-1.5 text-[10px] text-white/70 uppercase tracking-wider mb-2">
                        <Building2 className="w-3.5 h-3.5" /> Tenant Inventory
                    </p>
                    <h1 className="text-2xl font-semibold mb-1">Announcements &amp; Bulletins</h1>
                    <p className="text-white/70 text-sm max-w-md">
                        Broadcast notices, curfew reminders, and maintenance schedules to tenants, guests, or everyone.
                    </p>
                </div>
                <button
                    onClick={() => setCreating(true)}
                    className="flex items-center gap-1.5 px-4 py-2.5 rounded-lg text-white text-sm font-medium shrink-0"
                    style={{ background: 'linear-gradient(90deg, #e8557a 0%, #c23a5f 100%)' }}
                >
                    <Plus className="w-4 h-4" /> New Announcement
                </button>
            </div>

            {status && <div className="mb-4 rounded-lg bg-emerald-50 text-emerald-700 text-sm px-4 py-2.5">{status}</div>}

            <div className="grid grid-cols-1 sm:grid-cols-3 gap-4 mb-6">
                {statCard('Active Bulletins', String(announcements.length), 'Across all audiences', <Megaphone className="w-4 h-4" />)}
                {statCard('Posted Today', String(postedToday), 'Since midnight', <Clock className="w-4 h-4" />)}
                {statCard('Tenants Registered', String(tenantCount), 'Broadcast scope', <Users className="w-4 h-4" />)}
            </div>

            <div className="bg-white border border-neutral-200 rounded-2xl divide-y divide-neutral-100">
                {announcements.map((a) => {
                    const audience = getAudience(a.audience);
                    return (
                        <div key={a.announcement_id} className="flex gap-4 p-5">
                            <div className="w-10 h-10 rounded-lg bg-rose-50 text-[#862846] border border-rose-200 flex items-center justify-center shrink-0">
                                <Megaphone className="w-4 h-4" />
                            </div>

                            <div className="flex-1 min-w-0">
                                <div className="flex items-start justify-between gap-3">
                                    <div className="min-w-0">
                                        <h3 className="text-base font-semibold text-neutral-900">{a.title}</h3>
                                        <p className="flex items-center gap-1.5 text-[11px] text-neutral-400 mt-0.5">
                                            <Clock className="w-3 h-3" /> {formatDate(a.posted_at)}
                                            {a.poster && <span> · Posted by {a.poster.full_name}</span>}
                                        </p>
                                    </div>
                                    <div className="flex items-center gap-2 shrink-0">
                                        <button onClick={() => setEditing(a)} className="text-neutral-400 hover:text-[#862846]" title="Edit">
                                            <Pencil className="w-4 h-4" />
                                        </button>
                                        <button onClick={() => setDeleting(a)} className="text-rose-400 hover:text-rose-600" title="Delete">
                                            <Trash2 className="w-4 h-4" />
                                        </button>
                                    </div>
                                </div>

                                <p className="text-sm text-neutral-600 mt-2 whitespace-pre-line">{a.message}</p>

                                <span className={`inline-flex items-center gap-1 mt-3 text-[11px] px-2 py-0.5 rounded-full ${audience.badge}`}>
                                    {audience.icon} {audience.short}
                                </span>
                            </div>
                        </div>
                    );
                })}
                {announcements.length === 0 && <p className="text-center text-sm text-neutral-400 py-12">No announcements yet.</p>}
            </div>

            {(creating || editing) && (
                <AnnouncementModal
                    announcement={editing}
                    onClose={() => {
                        setCreating(false);
                        setEditing(null);
                    }}
                />
            )}

            {deleting && <DeleteAnnouncementModal announcement={deleting} onClose={() => setDeleting(null)} />}
        </AdminLayout>
    );
}

function DeleteAnnouncementModal({ announcement, onClose }: { announcement: AnnouncementItem; onClose: () => void }) {
    const [processing, setProcessing] = useState(false);
    const audience = getAudience(announcement.audience);

    const confirmDelete = () => {
        router.delete(`/admin/announcements/${announcement.announcement_id}`, {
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

                <h2 className="text-base font-semibold text-neutral-900 mb-2">Delete this announcement?</h2>

                <div className="rounded-lg border border-neutral-200 bg-neutral-50 p-3 mb-3 text-left">
                    <p className="text-sm font-medium text-neutral-900 line-clamp-2">{announcement.title}</p>
                    <p className="text-[11px] text-neutral-400 mt-0.5">{formatDate(announcement.posted_at)}</p>
                    <span className={`inline-flex items-center gap-1 mt-2 text-[11px] px-2 py-0.5 rounded-full ${audience.badge}`}>
                        {audience.icon} {audience.short}
                    </span>
                </div>

                <p className="text-sm text-neutral-500 mb-6">
                    It will be removed from {audience.reach} right away. Anyone who has not read it yet will no longer see it. This cannot
                    be undone.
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

function AnnouncementModal({ announcement, onClose }: { announcement: AnnouncementItem | null; onClose: () => void }) {
    const isEdit = announcement !== null;

    const { data, setData, post, put, processing, errors } = useForm<{ title: string; message: string; audience: Audience }>({
        title: announcement?.title ?? '',
        message: announcement?.message ?? '',
        audience: announcement?.audience ?? 'public',
    });

    const submit: FormEventHandler = (e) => {
        e.preventDefault();
        const options = { preserveScroll: true, onSuccess: () => onClose() };
        if (isEdit) {
            put(`/admin/announcements/${announcement.announcement_id}`, options);
        } else {
            post('/admin/announcements', options);
        }
    };

    const input = 'w-full px-3 py-2.5 rounded-lg bg-neutral-100 border border-transparent text-sm focus:outline-none focus:ring-2 focus:ring-[#862846] focus:bg-white';
    const label = 'block text-sm font-medium text-neutral-800 mb-1.5';
    const err = (msg?: string) => msg && <p className="text-rose-500 text-xs mt-1">{msg}</p>;

    return (
        <div className="fixed inset-0 bg-black/40 flex items-center justify-center p-4 z-50">
            <div className="relative bg-white rounded-2xl w-full max-w-lg p-6 max-h-[92vh] overflow-y-auto">
                <button onClick={onClose} className="absolute top-5 right-5 text-neutral-400 hover:text-neutral-600">
                    <X className="w-4 h-4" />
                </button>

                <span className="inline-flex items-center gap-1 text-[10px] px-2 py-0.5 rounded-full bg-rose-100 text-rose-600 font-semibold uppercase tracking-wide mb-3">
                    <Megaphone className="w-3 h-3" /> Community Notice
                </span>
                <h2 className="text-xl font-semibold text-neutral-900">{isEdit ? 'Edit Announcement' : 'Create New Announcement'}</h2>
                <p className="text-xs text-neutral-500 mt-1 mb-5">
                   
                </p>

                <form onSubmit={submit} className="space-y-4">
                    <div>
                        <label className={label}>Announcement Title *</label>
                        <input
                            value={data.title}
                            onChange={(e) => setData('title', e.target.value)}
                            placeholder="e.g., Scheduled Generator Testing & Elevator Maintenance"
                            className={input}
                        />
                        {err(errors.title)}
                    </div>

                    <div>
                        <label className={label}>Message Body *</label>
                        <textarea
                            value={data.message}
                            onChange={(e) => setData('message', e.target.value)}
                            rows={5}
                            placeholder="Provide clear details including dates, affected rooms or floors, and emergency instructions for boarders..."
                            className={input}
                        />
                        {err(errors.message)}
                    </div>

                    <div>
                        <label className={label}>Who can see this? *</label>
                        <div className="space-y-2">
                            {audienceOptions.map((o) => {
                                const selected = data.audience === o.value;
                                return (
                                    <label
                                        key={o.value}
                                        className={`flex items-start gap-3 rounded-lg border p-3 cursor-pointer transition ${
                                            selected ? 'border-[#862846] bg-rose-50/60' : 'border-neutral-200 hover:bg-neutral-50'
                                        }`}
                                    >
                                        <input
                                            type="radio"
                                            name="audience"
                                            value={o.value}
                                            checked={selected}
                                            onChange={() => setData('audience', o.value)}
                                            className="mt-1 accent-[#862846]"
                                        />
                                        <div>
                                            <p className="flex items-center gap-1.5 text-sm font-medium text-neutral-900">
                                                {o.icon} {o.label}
                                            </p>
                                            <p className="text-xs text-neutral-500 mt-0.5">{o.help}</p>
                                        </div>
                                    </label>
                                );
                            })}
                        </div>
                        {err(errors.audience)}
                    </div>

                    <div className="flex items-center justify-end gap-2 pt-1">
                        <button type="button" onClick={onClose} className="py-2.5 px-4 text-sm text-neutral-600">
                            Cancel
                        </button>
                        <button
                            type="submit"
                            disabled={processing}
                            className="flex items-center gap-1.5 py-2.5 px-5 rounded-lg text-white text-sm font-medium disabled:opacity-60"
                            style={{ background: 'linear-gradient(90deg, #e8557a 0%, #c23a5f 100%)' }}
                        >
                            <Send className="w-3.5 h-3.5" />
                            {processing ? 'Saving...' : isEdit ? 'Save Changes' : 'Post Announcement'}
                        </button>
                    </div>
                </form>
            </div>
        </div>
    );
}
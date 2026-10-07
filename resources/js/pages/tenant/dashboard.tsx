import { Head, router, useForm, usePage } from '@inertiajs/react';
import { Bell, Building2, ChevronRight, Heart, LoaderCircle, LogOut, Megaphone, Sparkles, Upload, Wrench, X } from 'lucide-react';
import { FormEventHandler, ReactNode, useState } from 'react';

interface Announcement {
    id: number;
    title: string;
    body: string;
    date: string;
}
interface Props {
    room?: { number: string; bed: string; occupied: number; capacity: number } | null;
    rent?: { amount: number; status: 'pending' | 'review' | 'paid' } | null;
    announcements?: Announcement[];
}
interface Shared {
    auth: { user: { full_name: string } };
    [key: string]: unknown;
}

const maroon = 'linear-gradient(135deg, #862846 0%, #5a1029 100%)';
const input =
    'w-full rounded-lg border border-neutral-200 bg-neutral-100 px-3 py-2.5 text-sm focus:bg-white focus:outline-none focus:ring-2 focus:ring-[#862846]';

function Modal({ title, onClose, children }: { title: string; onClose: () => void; children: ReactNode }) {
    return (
        <div className="fixed inset-0 z-50 flex items-end justify-center bg-black/40 p-0 md:items-center md:p-6">
            <div className="w-full max-w-md rounded-t-2xl bg-white p-5 md:rounded-2xl">
                <div className="mb-4 flex items-center justify-between">
                    <h2 className="text-base font-semibold text-neutral-900">{title}</h2>
                    <button onClick={onClose} aria-label="Close" className="text-neutral-500 hover:text-neutral-700">
                        <X className="h-5 w-5" />
                    </button>
                </div>
                {children}
            </div>
        </div>
    );
}

const Submit = ({ busy, children }: { busy: boolean; children: ReactNode }) => (
    <button
        type="submit"
        disabled={busy}
        style={{ background: maroon }}
        className="flex w-full items-center justify-center gap-2 rounded-lg py-3 text-sm font-medium text-white disabled:opacity-50"
    >
        {busy && <LoaderCircle className="h-4 w-4 animate-spin" />}
        {children}
    </button>
);

export default function Dashboard({ room = null, rent = null, announcements = [] }: Props) {
    const { auth } = usePage<Shared>().props;
    const fullName = auth?.user?.full_name ?? 'Resident';
    const firstName = fullName.split(' ')[0];

    const [menu, setMenu] = useState(false);
    const [modal, setModal] = useState<'issue' | 'proof' | null>(null);
    const [showAll, setShowAll] = useState(false);

    const issue = useForm<{ category: string; description: string; photo: File | null }>({
        category: 'Plumbing',
        description: '',
        photo: null,
    });
    const proof = useForm<{ proof: File | null }>({ proof: null });

    const sendIssue: FormEventHandler = (e) => {
        e.preventDefault();
        issue.post('/tenant/maintenance', {
            forceFormData: true,
            onSuccess: () => {
                issue.reset();
                setModal(null);
            },
        });
    };
    const sendProof: FormEventHandler = (e) => {
        e.preventDefault();
        proof.post('/tenant/payments/proof', {
            forceFormData: true,
            onSuccess: () => {
                proof.reset();
                setModal(null);
            },
        });
    };

    const badge =
        rent?.status === 'paid'
            ? { text: 'PAID', cls: 'bg-emerald-50 text-emerald-600' }
            : rent?.status === 'review'
              ? { text: 'IN REVIEW', cls: 'bg-sky-50 text-sky-600' }
              : { text: 'PENDING', cls: 'bg-amber-50 text-amber-600' };

    const shown = showAll ? announcements : announcements.slice(0, 3);

    return (
        <div className="min-h-screen bg-neutral-50">
            <Head title="Dashboard" />

            {/* Top bar */}
            <header className="sticky top-0 z-40 border-b border-rose-100 bg-rose-50/90 backdrop-blur">
                <div className="mx-auto flex max-w-sm items-center justify-between px-5 py-3 md:max-w-2xl lg:max-w-6xl lg:px-8">
                    <div className="flex items-center gap-2.5">
                        <div className="flex h-8 w-8 items-center justify-center rounded-lg bg-[#862846] text-white">
                            <Building2 className="h-4 w-4" />
                        </div>
                        <div className="leading-tight">
                            <p className="text-sm font-semibold text-[#862846]">DormEase</p>
                            <p className="text-[10px] text-neutral-500">Resident Dashboard</p>
                        </div>
                    </div>
                    <div className="relative flex items-center gap-2">
                        <span className="relative flex h-8 w-8 items-center justify-center rounded-full bg-white text-neutral-500">
                            <Bell className="h-4 w-4" />
                            {announcements.length > 0 && <span className="absolute right-1.5 top-1.5 h-1.5 w-1.5 rounded-full bg-rose-500" />}
                        </span>
                        <button
                            onClick={() => setMenu(!menu)}
                            aria-label="Account menu"
                            className="flex h-8 w-8 items-center justify-center rounded-full bg-[#862846] text-xs font-semibold text-white"
                        >
                            {firstName.charAt(0).toUpperCase()}
                        </button>
                        {menu && (
                            <div className="absolute right-0 top-10 w-44 rounded-xl border border-neutral-200 bg-white p-1 shadow-lg">
                                <p className="truncate px-3 py-2 text-xs text-neutral-500">{fullName}</p>
                                <button
                                    onClick={() => router.post('/logout')}
                                    className="flex w-full items-center gap-2 rounded-lg px-3 py-2 text-sm text-neutral-700 hover:bg-neutral-100"
                                >
                                    <LogOut className="h-4 w-4" /> Log out
                                </button>
                            </div>
                        )}
                    </div>
                </div>
            </header>

            <main className="mx-auto max-w-sm px-5 py-5 md:max-w-2xl lg:grid lg:max-w-6xl lg:grid-cols-5 lg:gap-6 lg:px-8 lg:py-8">
                <div className="space-y-4 lg:col-span-3">
                    {/* Banner */}
                    <section style={{ background: maroon }} className="rounded-2xl p-5 text-white shadow-md lg:p-7">
                        <div className="flex gap-2 text-[10px] font-medium">
                            <span className="rounded-full bg-white/20 px-2.5 py-1">RESIDENT PORTAL</span>
                            {room && <span className="rounded-full bg-white/20 px-2.5 py-1">ROOM {room.number}</span>}
                        </div>
                        <h1 className="mt-3 text-xl font-semibold lg:text-3xl">Welcome back, {firstName}</h1>
                        <p className="mt-1 text-xs text-rose-100">Ladies Residence</p>
                    </section>

                    {/* Report issue */}
                    <button
                        onClick={() => setModal('issue')}
                        className="flex w-full items-center justify-center gap-2 rounded-xl bg-rose-400 py-3.5 text-sm font-semibold text-white shadow-md hover:bg-rose-500 lg:w-auto lg:px-8"
                    >
                        <Wrench className="h-4 w-4" /> Report an Issue <Sparkles className="h-3.5 w-3.5" />
                    </button>

                    {/* Room + rent */}
                    <div className="grid grid-cols-2 gap-3">
                        <section className="rounded-2xl border border-neutral-200 bg-white p-4">
                            <p className="text-[11px] text-neutral-500">Your Room</p>
                            <p className="mt-2 text-xl font-semibold text-neutral-900">{room ? `Room ${room.number}` : 'No room yet'}</p>
                            {room && (
                                <>
                                    <p className="mt-0.5 text-xs text-neutral-500">{room.bed} (Bed Spacer)</p>
                                    <p className="mt-3 inline-flex items-center gap-1.5 rounded-full bg-neutral-100 px-2.5 py-1 text-[11px] text-neutral-600">
                                        <span className="h-1.5 w-1.5 rounded-full bg-emerald-500" />
                                        Occupied ({room.occupied}/{room.capacity} Beds)
                                    </p>
                                </>
                            )}
                        </section>

                        <section className="rounded-2xl border border-neutral-200 bg-white p-4">
                            <div className="flex items-center justify-between">
                                <p className="text-[11px] text-neutral-500">Rent Status</p>
                                <span className={`rounded px-1.5 py-0.5 text-[9px] font-semibold ${badge.cls}`}>{badge.text}</span>
                            </div>
                            <p className="mt-2 text-xl font-semibold text-neutral-900">₱{(rent?.amount ?? 0).toLocaleString()}</p>
                            <p className="text-xs text-neutral-500">per bed space</p>
                            {rent?.status === 'pending' && (
                                <button
                                    onClick={() => setModal('proof')}
                                    className="mt-3 flex w-full items-center justify-center gap-1.5 rounded-lg border border-rose-200 bg-rose-50 py-2 text-xs font-medium text-[#862846] hover:bg-rose-100"
                                >
                                    <Upload className="h-3.5 w-3.5" /> Upload Proof
                                </button>
                            )}
                        </section>
                    </div>
                </div>

                {/* Announcements */}
                <section className="mt-6 lg:col-span-2 lg:mt-0 lg:self-start lg:rounded-2xl lg:border lg:border-neutral-200 lg:bg-white lg:p-5">
                    <div className="flex items-center justify-between">
                        <h2 className="flex items-center gap-1.5 text-base font-semibold text-neutral-900">
                            Announcements <span className="h-1.5 w-1.5 rounded-full bg-rose-500" />
                        </h2>
                        {announcements.length > 3 && (
                            <button onClick={() => setShowAll(!showAll)} className="flex items-center text-xs font-medium text-[#862846]">
                                {showAll ? 'Show less' : 'View all'} <ChevronRight className="h-3.5 w-3.5" />
                            </button>
                        )}
                    </div>
                    <ul className="mt-3 divide-y divide-neutral-200">
                        {shown.length === 0 && <li className="py-6 text-center text-sm text-neutral-500">No announcements yet.</li>}
                        {shown.map((a) => (
                            <li key={a.id} className="flex gap-3 py-3">
                                <div className="min-w-0 flex-1">
                                    <p className="text-sm font-semibold text-neutral-900">{a.title}</p>
                                    <p className="text-[11px] text-neutral-400">{a.date}</p>
                                    <p className="mt-1 text-xs text-neutral-600">{a.body}</p>
                                </div>
                                <Megaphone className="mt-0.5 h-4 w-4 shrink-0 text-rose-300" />
                            </li>
                        ))}
                    </ul>
                    <p className="mt-4 flex items-center justify-center gap-1.5 text-[11px] text-neutral-400">
                        <Heart className="h-3 w-3" /> Curated with care for your peaceful stay
                    </p>
                </section>
            </main>

            {modal === 'issue' && (
                <Modal title="Report an Issue" onClose={() => setModal(null)}>
                    <form onSubmit={sendIssue} className="space-y-3">
                        <select value={issue.data.category} onChange={(e) => issue.setData('category', e.target.value)} className={input}>
                            {['Plumbing', 'Electrical', 'Furniture', 'Cleaning', 'Other'].map((c) => (
                                <option key={c}>{c}</option>
                            ))}
                        </select>
                        <textarea
                            required
                            rows={4}
                            placeholder="Describe the problem"
                            value={issue.data.description}
                            onChange={(e) => issue.setData('description', e.target.value)}
                            className={input}
                        />
                        <input type="file" accept="image/*" onChange={(e) => issue.setData('photo', e.target.files?.[0] ?? null)} className="text-xs" />
                        {Object.values(issue.errors).map((m) => (
                            <p key={m} className="text-xs text-rose-500">{m}</p>
                        ))}
                        <Submit busy={issue.processing}>Send report</Submit>
                    </form>
                </Modal>
            )}

            {modal === 'proof' && (
                <Modal title="Upload Proof of Payment" onClose={() => setModal(null)}>
                    <form onSubmit={sendProof} className="space-y-3">
                        <input
                            required
                            type="file"
                            accept="image/*,.pdf"
                            onChange={(e) => proof.setData('proof', e.target.files?.[0] ?? null)}
                            className="text-xs"
                        />
                        {Object.values(proof.errors).map((m) => (
                            <p key={m} className="text-xs text-rose-500">{m}</p>
                        ))}
                        <Submit busy={proof.processing}>Send proof</Submit>
                    </form>
                </Modal>
            )}
        </div>
    );
}
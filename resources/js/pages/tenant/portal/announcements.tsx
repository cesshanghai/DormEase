import { Head, Link } from '@inertiajs/react';
import { Building2, ChevronLeft, Megaphone } from 'lucide-react';

interface Announcement {
    id: number;
    title: string;
    message: string;
    posted_at: string | null;
}

interface Props {
    announcements: Announcement[];
}

const fmtDate = (d: string | null) =>
    d ? new Date(d).toLocaleDateString('en-US', { month: 'short', day: '2-digit', year: 'numeric' }) : '';

export default function PortalAnnouncements({ announcements = [] }: Props) {
    return (
        <div className="min-h-screen bg-white md:bg-neutral-50 flex md:items-start md:justify-center md:p-6">
            <Head title="Announcements · DormEase" />

            <div className="w-full max-w-sm md:max-w-2xl bg-white md:rounded-2xl md:shadow-xl md:overflow-hidden min-h-screen md:min-h-0">
                {/* Header */}
                <div className="flex items-center gap-2 px-5 py-4 bg-rose-50/60">
                    <div className="w-7 h-7 rounded-md bg-[#862846] text-white flex items-center justify-center">
                        <Building2 className="w-4 h-4" />
                    </div>
                    <span className="font-semibold text-[#862846]">DormEase</span>
                </div>

                <div className="px-5 md:px-8 pt-5">
                    <button
                        type="button"
                        onClick={() => window.history.back()}
                        className="mb-4 flex items-center gap-1 text-xs font-medium text-[#862846] hover:underline"
                    >
                        <ChevronLeft className="w-3.5 h-3.5" /> Back
                    </button>

                    <div
                        className="rounded-2xl py-7 text-center text-white"
                        style={{ background: 'linear-gradient(180deg, #862846 0%, #4a1226 100%)' }}
                    >
                        <Megaphone className="w-6 h-6 mx-auto mb-2 text-rose-200" />
                        <h1 className="text-2xl font-semibold">Announcements</h1>
                        <p className="text-xs text-rose-100 mt-1">Latest news from the dormitory</p>
                    </div>
                </div>

                {/* List */}
                <ul className="px-5 md:px-8 py-6 space-y-3">
                    {announcements.length === 0 && (
                        <li className="rounded-xl border border-dashed border-neutral-300 py-10 text-center text-sm text-neutral-500">
                            No announcements yet.
                        </li>
                    )}

                    {announcements.map((a) => (
                        <li key={a.id} className="flex gap-3 rounded-xl border border-neutral-200 bg-white p-4 shadow-sm">
                            <div className="mt-0.5 flex h-9 w-9 shrink-0 items-center justify-center rounded-full bg-rose-50 text-[#862846]">
                                <Megaphone className="w-4 h-4" />
                            </div>
                            <div className="min-w-0 flex-1">
                                <p className="text-sm font-semibold text-neutral-900">{a.title}</p>
                                <p className="text-[11px] text-neutral-400">{fmtDate(a.posted_at)}</p>
                                <p className="mt-1.5 whitespace-pre-line text-sm text-neutral-600">{a.message}</p>
                            </div>
                        </li>
                    ))}
                </ul>

                <div className="pb-8 text-center text-xs text-neutral-500">
                    <Link href="/login" className="text-[#862846] font-medium">
                        Tenant Portal Sign-in →
                    </Link>
                </div>
            </div>
        </div>
    );
}
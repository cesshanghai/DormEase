import { Head, Link, router } from '@inertiajs/react';
import { ArrowLeft, Building2, CheckCircle2, Clock, XCircle } from 'lucide-react';
import { FormEventHandler, useState } from 'react';

interface Application {
    reference: string;
    name: string;
    status: 'pending' | 'approved' | 'rejected';
    room: string | null;
    username: string | null;
    remarks: string | null;
    submitted_at: string | null;
    reviewed_at: string | null;
    just_applied: boolean;
}

interface Props {
    application: Application | null;
    notFound: boolean;
    query: { reference: string; mobile: string };
}

const fmt = (iso: string | null) =>
    iso ? new Date(iso).toLocaleDateString('en-PH', { month: 'long', day: 'numeric', year: 'numeric' }) : '';

export default function ApplicationStatus({ application, notFound, query }: Props) {
    const [reference, setReference] = useState(query.reference);
    const [mobile, setMobile] = useState(query.mobile);

    const search: FormEventHandler = (e) => {
        e.preventDefault();
        router.get('/portal/apply/status', { reference, mobile }, { preserveState: true });
    };

    const view = application && {
        pending: {
            icon: Clock,
            tone: 'bg-amber-50 text-amber-600',
            title: 'Under review',
            body: 'Management is reviewing your application. Check back here or watch your email for the result.',
        },
        approved: {
            icon: CheckCircle2,
            tone: 'bg-emerald-50 text-emerald-600',
            title: 'Approved!',
            body: 'You can proceed to the dormitory for your contract. Please bring a valid ID and mention your reference number.',
        },
        rejected: {
            icon: XCircle,
            tone: 'bg-rose-50 text-rose-600',
            title: 'Not approved',
            body: 'Sorry, we couldn’t approve your application this time.',
        },
    }[application.status];

    return (
        <div className="min-h-screen bg-neutral-50 text-neutral-900">
            <Head title="Application Status · DormEase" />

            <header className="bg-rose-50/70 border-b border-rose-100">
                <div className="max-w-md mx-auto px-5 py-4 flex items-center justify-between">
                    <div className="flex items-center gap-2">
                        <div className="w-7 h-7 rounded-md bg-[#862846] text-white flex items-center justify-center">
                            <Building2 className="w-4 h-4" />
                        </div>
                        <span className="font-semibold text-[#862846]">DormEase</span>
                    </div>
                    <Link href="/login" className="flex items-center gap-1 text-sm text-neutral-700">
                        <ArrowLeft className="w-4 h-4" /> Back
                    </Link>
                </div>
            </header>

            <div className="max-w-md mx-auto px-5 py-6 space-y-5">
                {application?.just_applied && (
                    <div className="rounded-xl bg-emerald-50 text-emerald-700 text-sm px-4 py-3">
                        Application submitted! Save your reference number below to check your status later.
                    </div>
                )}

                {application && view && (
                    <div className="rounded-2xl bg-white border border-neutral-200 p-6 text-center">
                        <div className={`w-14 h-14 rounded-full flex items-center justify-center mx-auto ${view.tone}`}>
                            <view.icon className="w-7 h-7" />
                        </div>
                        <h1 className="text-xl font-semibold text-neutral-900 mt-4">{view.title}</h1>
                        <p className="text-sm text-neutral-600 mt-2">{view.body}</p>

                        {application.status === 'approved' && application.username && (
                            <div className="text-sm text-left bg-emerald-50 text-emerald-800 rounded-lg p-3 mt-3">
                                Your account is ready. Log in with username{' '}
                                <span className="font-mono font-semibold">{application.username}</span> and the password you
                                created.{' '}
                                <Link href="/login" className="font-medium underline">
                                    Go to login
                                </Link>
                            </div>
                        )}

                        {application.remarks && (
                            <p className="text-sm text-neutral-700 bg-neutral-50 rounded-lg p-3 mt-3 text-left">
                                <span className="font-medium">Note from management:</span> {application.remarks}
                            </p>
                        )}

                        <dl className="text-sm text-left mt-5 space-y-2 border-t border-neutral-100 pt-4">
                            <div className="flex justify-between">
                                <dt className="text-neutral-500">Reference</dt>
                                <dd className="font-mono font-semibold text-[#862846]">{application.reference}</dd>
                            </div>
                            <div className="flex justify-between">
                                <dt className="text-neutral-500">Applicant</dt>
                                <dd className="text-neutral-900">{application.name}</dd>
                            </div>
                            {application.room && (
                                <div className="flex justify-between">
                                    <dt className="text-neutral-500">Requested room</dt>
                                    <dd className="text-neutral-900">{application.room}</dd>
                                </div>
                            )}
                            <div className="flex justify-between">
                                <dt className="text-neutral-500">Submitted</dt>
                                <dd className="text-neutral-900">{fmt(application.submitted_at)}</dd>
                            </div>
                            {application.reviewed_at && (
                                <div className="flex justify-between">
                                    <dt className="text-neutral-500">Reviewed</dt>
                                    <dd className="text-neutral-900">{fmt(application.reviewed_at)}</dd>
                                </div>
                            )}
                        </dl>
                    </div>
                )}

                {!application?.just_applied && (
                    <form onSubmit={search} className="rounded-2xl bg-white border border-neutral-200 p-5 space-y-3">
                        <h2 className="text-sm font-semibold text-[#862846]">Check application status</h2>
                        {notFound && (
                            <p className="text-sm text-rose-600">
                                We couldn’t find an application with that reference and mobile number.
                            </p>
                        )}
                        <input
                            value={reference}
                            onChange={(e) => setReference(e.target.value)}
                            placeholder="Reference number (DE-XXXXXX)"
                            className="w-full h-11 rounded-xl border border-neutral-300 bg-white px-3.5 text-sm text-neutral-800 uppercase focus:outline-none focus:border-[#862846]"
                        />
                        <input
                            value={mobile}
                            onChange={(e) => setMobile(e.target.value)}
                            inputMode="tel"
                            placeholder="Mobile number you applied with"
                            className="w-full h-11 rounded-xl border border-neutral-300 bg-white px-3.5 text-sm text-neutral-800 focus:outline-none focus:border-[#862846]"
                        />
                        <button
                            type="submit"
                            className="w-full h-11 rounded-xl text-white text-sm font-semibold"
                            style={{ background: 'linear-gradient(90deg, #b3395a 0%, #862846 100%)' }}
                        >
                            Check status
                        </button>
                    </form>
                )}

                <p className="text-center text-xs text-neutral-500">
                    <Link href="/portal/apply" className="text-[#862846] font-medium">
                        Start a new application →
                    </Link>
                </p>
            </div>
        </div>
    );
}
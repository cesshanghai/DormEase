import { Head, Link, router } from '@inertiajs/react';
import { Building2, LogOut, Megaphone, Receipt, Wrench } from 'lucide-react';
import { usePage } from '@inertiajs/react';

interface PageProps {
    auth: {
        user: {
            full_name: string;
            username: string;
        };
    };
    [key: string]: unknown;
}

export default function TenantDashboard() {
    const { auth } = usePage<PageProps>().props;

    const logout = () => router.post('/logout');

    return (
        <div className="min-h-screen bg-neutral-50 flex justify-center">
            <Head title="Dashboard" />
            <div className="w-full max-w-sm flex flex-col">
                <div className="flex items-center justify-between px-5 py-4 bg-rose-50/60">
                    <div className="flex items-center gap-2">
                        <div className="w-7 h-7 rounded-md bg-[#862846] text-white flex items-center justify-center">
                            <Building2 className="w-4 h-4" />
                        </div>
                        <span className="font-semibold text-[#862846]">DormEase</span>
                    </div>
                    <button onClick={logout} className="text-neutral-500 hover:text-neutral-700">
                        <LogOut className="w-4 h-4" />
                    </button>
                </div>

                <div className="px-5 py-6">
                    <h1 className="text-lg font-semibold text-neutral-900">Hi, {auth.user.full_name}</h1>
                    <p className="text-sm text-neutral-500 mt-1">@{auth.user.username}</p>

                    <div className="mt-6 space-y-3">
                        <Link
                            href="/tenant/report"
                            className="flex items-center gap-3 rounded-xl bg-white border border-neutral-200 px-4 py-3.5 text-sm font-medium"
                        >
                            <Wrench className="w-4 h-4 text-[#862846]" /> Report an Issue
                        </Link>
                        <Link
                            href="/tenant/rent"
                            className="flex items-center gap-3 rounded-xl bg-white border border-neutral-200 px-4 py-3.5 text-sm font-medium"
                        >
                            <Receipt className="w-4 h-4 text-[#862846]" /> View Rent Status
                        </Link>
                        <Link
                            href="/tenant/announcements"
                            className="flex items-center gap-3 rounded-xl bg-white border border-neutral-200 px-4 py-3.5 text-sm font-medium"
                        >
                            <Megaphone className="w-4 h-4 text-[#862846]" /> View Announcements
                        </Link>
                    </div>
                </div>
            </div>
        </div>
    );
}
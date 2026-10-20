import { Head, Link, router, usePage } from '@inertiajs/react';
import { ArrowRight, Building2, Info, Receipt, X } from 'lucide-react';
import { useState } from 'react';

interface Props {
    room: { id: number; name: string };
}

interface SharedProps {
    auth?: { user?: { role?: string } | null };
    [key: string]: unknown;
}

export default function RoomPortal({ room }: Props) {
    const { auth } = usePage<SharedProps>().props;
    const user = auth?.user ?? null;
    const isLoggedIn = Boolean(user);
    const isTenant = !user?.role || user.role === 'tenant';
    const [showLogin, setShowLogin] = useState(false);

    const viewRent = () => {
        if (!isLoggedIn) {
            setShowLogin(true);
            return;
        }
        // Admin/staff accounts can't open the tenant dashboard
        router.visit(isTenant ? '/tenant/dashboard' : '/admin/dashboard');
    };

    return (
        <main className="flex min-h-screen items-center justify-center bg-rose-50 px-5 py-10">
            <Head title={`Room ${room.name} | DormEase`} />

            <section className="w-full max-w-md rounded-2xl bg-white p-7 shadow-sm ring-1 ring-rose-100">
                <div className="mb-6 flex h-12 w-12 items-center justify-center rounded-xl bg-[#862846] text-white">
                    <Building2 className="h-6 w-6" />
                </div>

                <p className="text-xs font-semibold uppercase tracking-wider text-[#862846]">DormEase Resident Portal</p>
                <h1 className="mt-2 text-2xl font-semibold text-neutral-900">Room {room.name}</h1>
                <p className="mt-2 text-sm leading-6 text-neutral-600">
                    Sign in to your resident account to access room services and manage your stay.
                </p>

                <div className="mt-7 space-y-3">
                    {!isLoggedIn && (
                        <Link
                            href="/login"
                            className="flex w-full items-center justify-center gap-2 rounded-lg bg-[#862846] px-4 py-3 text-sm font-semibold text-white hover:bg-[#6e2039]"
                        >
                            Resident sign in <ArrowRight className="h-4 w-4" />
                        </Link>
                    )}

                    <button
                        type="button"
                        onClick={viewRent}
                        className="flex w-full items-center justify-center gap-2 rounded-lg border border-neutral-200 px-4 py-3 text-sm font-medium text-neutral-700 hover:bg-neutral-50"
                    >
                        <Receipt className="h-4 w-4" /> View rent status
                    </button>

                    <Link
                        href={`/portal/room/${room.id}/info`}
                        className="flex w-full items-center justify-center gap-2 rounded-lg border border-neutral-200 px-4 py-3 text-sm font-medium text-neutral-700 hover:bg-neutral-50"
                    >
                        <Info className="h-4 w-4" /> Room information
                    </Link>
                </div>
            </section>

            {showLogin && (
                <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/40 p-4">
                    <div className="relative w-full max-w-sm rounded-2xl bg-white p-6 text-center">
                        <button
                            type="button"
                            onClick={() => setShowLogin(false)}
                            aria-label="Close"
                            className="absolute right-4 top-4 text-neutral-400 hover:text-neutral-600"
                        >
                            <X className="h-4 w-4" />
                        </button>

                        <div className="mx-auto mb-3 flex h-11 w-11 items-center justify-center rounded-full bg-rose-50 text-[#862846]">
                            <Receipt className="h-5 w-5" />
                        </div>
                        <h2 className="text-lg font-semibold text-neutral-900">Login required</h2>
                        <p className="mt-1 text-sm text-neutral-500">
                            You need to log in to view your rent status.
                        </p>

                        <div className="mt-5 flex gap-3">
                            <button
                                type="button"
                                onClick={() => setShowLogin(false)}
                                className="flex-1 rounded-lg border border-neutral-300 py-2.5 text-sm text-neutral-600 hover:bg-neutral-50"
                            >
                                Cancel
                            </button>
                            <Link
                                href="/tenant/dashboard"
                                className="flex-1 rounded-lg bg-[#862846] py-2.5 text-center text-sm font-medium text-white hover:bg-[#6e2039]"
                            >
                                Log in
                            </Link>
                        </div>
                    </div>
                </div>
            )}
        </main>
    );
}
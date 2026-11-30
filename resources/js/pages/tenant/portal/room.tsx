import { Head, Link, usePage } from '@inertiajs/react';
import { Building2, ChevronRight, ClipboardCheck, DoorOpen, Lock, Megaphone, Receipt, Wrench } from 'lucide-react';

interface Props {
    room: { id: number; name: string };
}

export default function PortalRoom({ room }: Props) {
    // The tenant-only buttons cannot work for an admin/staff account that is signed in on this browser.
    const { auth } = usePage<{ auth?: { user?: { role?: string } | null } }>().props;
    const otherRole = auth?.user && auth.user.role !== 'tenant' ? auth.user.role : null;

    const items = [
        { label: 'View Room Info', href: `/portal/room/${room.id}/info`, icon: DoorOpen },
        { label: 'Report an Issue', href: '/tenant/report', icon: Wrench },
        { label: 'View Rent Status', href: '/tenant/rent', icon: Receipt },
        { label: 'View Announcements', href: '/portal/announcements', icon: Megaphone },
        { label: 'Apply as Tenant', href: `/portal/apply?room=${room.id}`, icon: ClipboardCheck },
    ];

    return (
        <div className="min-h-screen bg-white md:bg-neutral-50 flex md:items-center md:justify-center md:p-6">
            <Head title={`${room.name} · DormEase`} />

            <div className="w-full md:max-w-4xl md:grid md:grid-cols-2 md:rounded-2xl md:overflow-hidden md:shadow-xl flex justify-center md:block">
                {/* Desktop side panel */}
                <div
                    className="hidden md:flex flex-col justify-between p-10 text-white"
                    style={{ background: 'linear-gradient(160deg, #2b0a12 0%, #5c1327 55%, #8a1c3b 100%)' }}
                >
                    <div>
                        <div className="flex items-center gap-2 mb-10">
                            <div className="w-9 h-9 rounded-lg bg-white/10 flex items-center justify-center">
                                <Building2 className="w-5 h-5 text-rose-300" />
                            </div>
                            <span className="font-semibold text-lg">DormEase</span>
                        </div>
                        <p className="text-sm text-white/50 mb-3">Room Portal</p>
                        <h1 className="text-3xl font-semibold leading-snug mb-6">Scan a room, get things done in seconds.</h1>
                        <p className="text-sm text-white/60 leading-relaxed max-w-xs">
                            No account needed to check a room's status. Sign in only when you need to report an issue or check your rent.
                        </p>
                    </div>
                    <div className="rounded-xl bg-rose-500/10 border border-rose-500/20 p-4 text-sm">
                        <p className="font-medium mb-1 text-rose-200">{room.name}</p>
                        <p className="text-white/60 leading-relaxed">You're viewing this room's public page.</p>
                    </div>
                </div>

                {/* Card */}
                <div className="w-full max-w-sm md:max-w-none bg-white flex flex-col md:justify-center md:px-12 md:py-10 min-h-screen md:min-h-0">
                    <div className="flex items-center gap-2 px-5 py-4 md:hidden bg-rose-50/60">
                        <div className="w-7 h-7 rounded-md bg-[#862846] text-white flex items-center justify-center">
                            <Building2 className="w-4 h-4" />
                        </div>
                        <span className="font-semibold text-[#862846]">DormEase</span>
                    </div>

                    <div className="px-5 md:px-0 pt-5 md:pt-0">
                        <div
                            className="rounded-2xl py-7 text-center text-white text-2xl font-semibold"
                            style={{ background: 'linear-gradient(180deg, #862846 0%, #4a1226 100%)' }}
                        >
                            {room.name}
                        </div>
                    </div>

                    {otherRole && (
                        <div className="px-5 md:px-0 pt-4">
                            <div className="rounded-xl border border-amber-200 bg-amber-50 p-3 text-xs leading-relaxed text-amber-800">
                                You are signed in as <strong className="capitalize">{otherRole}</strong> in this browser.{' '}
                                <em>Report an Issue</em> and <em>View Rent Status</em> are for tenants only.
                                <br />
                                <Link href="/logout" method="post" as="button" className="mt-1 font-medium underline">
                                    Sign out to see this page as a visitor
                                </Link>
                            </div>
                        </div>
                    )}

                    <div className="px-5 md:px-0 py-8 space-y-3 flex-1">
                        {items.map(({ label, href, icon: Icon }) => (
                            <Link
                                key={label}
                                href={href}
                                className="group flex items-center gap-3 rounded-full px-4 py-3.5 text-sm font-medium shadow-sm transition-colors bg-white text-neutral-900 border border-neutral-200 [-webkit-tap-highlight-color:transparent] active:bg-[#e8557a] active:text-white active:border-[#e8557a] md:hover:bg-rose-50"
                            >
                                <span className="w-9 h-9 rounded-full flex items-center justify-center bg-rose-50 text-[#862846] group-active:bg-white/25 group-active:text-white">
                                    <Icon className="w-4 h-4" />
                                </span>
                                <span className="flex-1">{label}</span>
                                <ChevronRight className="w-4 h-4 opacity-60" />
                            </Link>
                        ))}
                    </div>

                    <div className="pb-8 md:pb-0 text-center text-xs text-neutral-500">
                        <p className="flex items-center justify-center gap-1">
                            <Lock className="w-3 h-3" /> Log in to your account for full access
                        </p>
                        <Link href="/login" className="text-[#862846] font-medium">
                            Tenant Portal Sign-in →
                        </Link>
                    </div>
                </div>
            </div>
        </div>
    );
}
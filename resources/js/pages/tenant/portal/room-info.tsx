import { Head, Link } from '@inertiajs/react';
import { ArrowLeft, Building2 } from 'lucide-react';

interface Props {
    room: { id: number; name: string; capacity: number; occupied: number; maintenance: boolean };
}

export default function PortalRoomInfo({ room }: Props) {
    const badge = room.maintenance
        ? { text: 'Under Maintenance', cls: 'bg-amber-50 text-amber-600' }
        : room.occupied > 0
          ? { text: 'Occupied', cls: 'bg-rose-50 text-[#862846]' }
          : { text: 'Available', cls: 'bg-emerald-50 text-emerald-600' };

    return (
        <div className="min-h-screen bg-white md:bg-neutral-50 flex md:items-center md:justify-center md:p-6">
            <Head title={`${room.name} Info`} />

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
                        <p className="text-sm text-white/50 mb-3">Room Details</p>
                        <h1 className="text-3xl font-semibold leading-snug">Everything about {room.name}, at a glance.</h1>
                    </div>
                </div>

                {/* Card */}
                <div className="w-full max-w-sm md:max-w-none bg-white px-5 md:px-12 py-5 md:py-10 flex flex-col min-h-screen md:min-h-0">
                    <Link href={`/portal/room/${room.id}`} className="flex items-center gap-2 text-sm text-neutral-800 mb-6">
                        <ArrowLeft className="w-4 h-4" /> Room Info
                    </Link>

                    <div
                        className="rounded-2xl py-7 text-center text-white"
                        style={{ background: 'linear-gradient(180deg, #862846 0%, #4a1226 100%)' }}
                    >
                        <p className="text-3xl font-semibold">{room.name}</p>
                        <p className="text-[10px] text-white/60 mt-1">Resident Details</p>
                    </div>

                    <div className="mt-4 rounded-xl border border-neutral-200 p-4 text-sm">
                        <span className={`inline-flex items-center gap-1.5 text-xs px-2.5 py-1 rounded-full ${badge.cls}`}>
                            <span className="w-1.5 h-1.5 rounded-full bg-current" /> {badge.text}
                        </span>
                        <p className="mt-3 text-neutral-700">
                            {room.occupied} of {room.capacity} bed spaces occupied
                        </p>
                    </div>

                    <div className="mt-auto pt-8">
                        <Link
                            href={`/portal/room/${room.id}`}
                            className="block py-3 rounded-lg border border-neutral-300 text-center text-sm text-neutral-800 hover:bg-neutral-50"
                        >
                            Back
                        </Link>

                        <div className="mt-5 flex flex-col items-center text-center text-[11px] text-neutral-400">
                            <span className="flex items-center gap-1 font-semibold tracking-wide text-[#862846]">
                                <Building2 className="w-3 h-3" /> DORMEASE
                            </span>
                            <span className="mt-0.5">A simpler, smarter way to run a dormitory</span>
                        </div>
                    </div>
                </div>
            </div>
        </div>
    );
}
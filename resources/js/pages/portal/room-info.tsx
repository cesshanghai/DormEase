import { Head, Link } from '@inertiajs/react';
import { ArrowLeft, Building2 } from 'lucide-react';

interface Props {
    room: {
        id: number;
        name: string;
        capacity: number;
        occupied: number;
        maintenance: boolean;
    };
}

export default function RoomInfo({ room }: Props) {
    const available = Math.max(0, room.capacity - room.occupied);

    return (
        <main className="flex min-h-screen items-center justify-center bg-rose-50 px-5 py-10">
            <Head title={`Room ${room.name} Information | DormEase`} />

            <section className="w-full max-w-md rounded-2xl bg-white p-7 shadow-sm ring-1 ring-rose-100">
                <Link
                    href={`/portal/room/${room.id}`}
                    className="mb-6 inline-flex items-center gap-2 text-sm font-medium text-neutral-600 hover:text-[#862846]"
                >
                    <ArrowLeft className="h-4 w-4" /> Back to room portal
                </Link>

                <div className="flex items-center gap-3">
                    <div className="flex h-11 w-11 items-center justify-center rounded-xl bg-[#862846] text-white">
                        <Building2 className="h-5 w-5" />
                    </div>
                    <div>
                        <p className="text-xs font-semibold uppercase tracking-wider text-[#862846]">Room information</p>
                        <h1 className="text-xl font-semibold text-neutral-900">Room {room.name}</h1>
                    </div>
                </div>

                <dl className="mt-7 divide-y divide-neutral-100 rounded-xl border border-neutral-100 px-4">
                    <div className="flex justify-between py-4 text-sm">
                        <dt className="text-neutral-500">Capacity</dt>
                        <dd className="font-medium text-neutral-900">
                            {room.occupied} of {room.capacity} occupied
                        </dd>
                    </div>
                    <div className="flex justify-between py-4 text-sm">
                        <dt className="text-neutral-500">Availability</dt>
                        <dd className="font-medium text-neutral-900">{available} {available === 1 ? 'bed' : 'beds'} available</dd>
                    </div>
                    <div className="flex justify-between py-4 text-sm">
                        <dt className="text-neutral-500">Room status</dt>
                        <dd className={`font-medium ${room.maintenance ? 'text-amber-700' : 'text-emerald-700'}`}>
                            {room.maintenance ? 'Under maintenance' : 'Available'}
                        </dd>
                    </div>
                </dl>
            </section>
        </main>
    );
}

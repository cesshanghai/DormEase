import AdminLayout from '@/layouts/admin-layout';
import { Head, Link, useForm } from '@inertiajs/react';
import { FormEventHandler } from 'react';

interface Room {
    room_id: number;
    room_number: string;
    capacity: number;
    monthly_rate: string;
    status: string;
}

export default function EditRoom({ room }: { room: Room }) {
    const { data, setData, put, processing, errors } = useForm({
        room_number: room.room_number,
        capacity: room.capacity,
        monthly_rate: room.monthly_rate,
        status: room.status,
    });

    const submit: FormEventHandler = (e) => {
        e.preventDefault();
        put(`/admin/rooms/${room.room_id}`);
    };

    return (
        <AdminLayout breadcrumb="Rooms">
            <Head title={`Edit ${room.room_number}`} />
            {/* mx-auto centers the card horizontally */}
            <div className="mx-auto max-w-md bg-white rounded-2xl border border-neutral-200 p-6">
                <h2 className="text-lg font-semibold text-neutral-900 mb-1">Edit Room</h2>
                <p className="text-sm text-neutral-500 mb-5">Update the room details and its status.</p>
                <form onSubmit={submit} className="space-y-4">
                    <div>
                        <label className="block text-sm font-medium text-neutral-700 mb-1">Room Number</label>
                        <input
                            value={data.room_number}
                            onChange={(e) => setData('room_number', e.target.value)}
                            className="w-full px-3 py-2 rounded-lg border border-neutral-300 text-sm"
                        />
                        {errors.room_number && <p className="text-rose-500 text-xs mt-1">{errors.room_number}</p>}
                    </div>
                    <div>
                        <label className="block text-sm font-medium text-neutral-700 mb-1">Bed Capacity</label>
                        <input
                            type="number"
                            value={data.capacity}
                            onChange={(e) => setData('capacity', Number(e.target.value))}
                            className="w-full px-3 py-2 rounded-lg border border-neutral-300 text-sm"
                        />
                    </div>
                    <div>
                        <label className="block text-sm font-medium text-neutral-700 mb-1">Monthly Rate (₱)</label>
                        <input
                            type="number"
                            step="0.01"
                            value={data.monthly_rate}
                            onChange={(e) => setData('monthly_rate', e.target.value)}
                            className="w-full px-3 py-2 rounded-lg border border-neutral-300 text-sm"
                        />
                    </div>
                    <div>
                        <label className="block text-sm font-medium text-neutral-700 mb-1">Status</label>
                        <select
                            value={data.status}
                            onChange={(e) => setData('status', e.target.value)}
                            className="w-full px-3 py-2 rounded-lg border border-neutral-300 text-sm"
                        >
                            <option value="available">Available</option>
                            <option value="occupied">Occupied</option>
                            <option value="maintenance">Maintenance</option>
                        </select>
                    </div>
                    <div className="flex gap-3 pt-2">
                        <Link
                            href="/admin/rooms"
                            className="flex-1 py-2.5 rounded-lg border border-neutral-300 text-center text-sm text-neutral-600 hover:bg-neutral-50"
                        >
                            Cancel
                        </Link>
                        <button
                            type="submit"
                            disabled={processing}
                            className="flex-1 py-2.5 rounded-lg text-white text-sm font-medium disabled:opacity-60"
                            style={{ background: 'linear-gradient(90deg, #b3395a 0%, #862846 100%)' }}
                        >
                            {processing ? 'Saving...' : 'Save Changes'}
                        </button>
                    </div>
                </form>
            </div>
        </AdminLayout>
    );
}
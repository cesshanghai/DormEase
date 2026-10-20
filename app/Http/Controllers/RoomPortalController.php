<?php

namespace App\Http\Controllers;

use App\Models\Room;
use App\Models\TenantProfile;
use Inertia\Inertia;
use Inertia\Response;

class RoomPortalController extends Controller
{
    public function show(int $id): Response
    {
        $room = Room::where('room_id', $id)->firstOrFail();
        session(['portal_room' => ['id' => $room->room_id, 'name' => $room->room_number]]);

        return Inertia::render('tenant/portal/room', [
            'room' => ['id' => $room->room_id, 'name' => $room->room_number],
        ]);
    }

    public function info(int $id): Response
    {
        $room = Room::where('room_id', $id)->firstOrFail();

        $occupied = TenantProfile::where('room_id', $room->room_id)
            ->whereIn('status', ['active', 'pending'])
            ->count();

        return Inertia::render('tenant/portal/room-info', [
            'room' => [
                'id' => $room->room_id,
                'name' => $room->room_number,
                'capacity' => $room->capacity,
                'occupied' => $occupied,
                'maintenance' => $room->status === 'maintenance',
            ],
        ]);
    }
}
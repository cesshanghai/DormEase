<?php

namespace App\Http\Controllers\Admin;

use App\Http\Controllers\Controller;
use App\Models\Room;
use App\Rules\UniqueRoomNumber;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Inertia\Inertia;
use Inertia\Response;

class RoomController extends Controller
{
    public function index(Request $request): Response
    {
        $rooms = Room::query()
            ->withCount(['tenants' => fn ($q) => $q->where('status', 'active')])
            ->with(['tenants' => fn ($q) => $q->where('status', 'active')->with('user:user_id,full_name')])
            ->when($request->search, fn ($q, $search) => $q->where('room_number', 'like', "%{$search}%"))
            ->when($request->status && $request->status !== 'all', fn ($q) => $q->where('status', $request->status))
            ->orderBy('room_number')
            ->paginate(6)
            ->withQueryString();

        return Inertia::render('admin/rooms/index', [
            'rooms' => $rooms,
            'filters' => $request->only('search', 'status'),
            'summary' => [
                'occupancy_rate' => Room::count() > 0
                    ? round((Room::where('status', 'occupied')->count() / Room::count()) * 100, 1)
                    : 0,
                'occupied' => Room::where('status', 'occupied')->count(),
                'total' => Room::count(),
                'avg_rate' => (int) Room::avg('monthly_rate'),
                'maintenance_count' => Room::where('status', 'maintenance')->count(),
            ],
            'base_url' => rtrim(config('app.url'), '/'),
        ]);
    }

    public function create(): Response
    {
        return Inertia::render('admin/rooms/create');
    }

    public function store(Request $request): RedirectResponse
    {
        // Trim muna bago i-validate
        $request->merge(['room_number' => trim((string) $request->room_number)]);

        $validated = $request->validate([
            'room_number' => ['required', 'string', 'max:50', new UniqueRoomNumber()],
            'capacity' => 'required|integer|min:1|max:20',
            'monthly_rate' => 'required|numeric|min:0',
            'status' => 'required|in:available,occupied,maintenance',
        ]);

        Room::create($validated);

        return redirect()->route('admin.rooms.index')->with('status', 'Room added successfully.');
    }

    public function edit(Room $room): Response
    {
        return Inertia::render('admin/rooms/edit', ['room' => $room]);
    }

    public function update(Request $request, Room $room): RedirectResponse
    {
        $request->merge(['room_number' => trim((string) $request->room_number)]);

        $validated = $request->validate([
            'room_number' => ['required', 'string', 'max:50', new UniqueRoomNumber($room->room_id)],
            'capacity' => 'required|integer|min:1|max:20',
            'monthly_rate' => 'required|numeric|min:0',
            'status' => 'required|in:available,occupied,maintenance',
        ]);

        $room->update($validated);

        return redirect()->route('admin.rooms.index')->with('status', 'Room updated successfully.');
    }

    public function destroy(Room $room): RedirectResponse
    {
        $room->delete();

        return redirect()->route('admin.rooms.index')->with('status', 'Room deleted.');
    }
}
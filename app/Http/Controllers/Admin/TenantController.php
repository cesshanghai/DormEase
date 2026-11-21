<?php

namespace App\Http\Controllers\Admin;

use App\Http\Controllers\Controller;
use App\Models\Room;
use App\Models\TenantProfile;
use App\Models\User;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use Illuminate\Validation\Rule;
use Illuminate\Validation\ValidationException;
use Inertia\Inertia;
use Inertia\Response;

class TenantController extends Controller
{
    private const OCCUPYING = ['active', 'pending'];

    public function index(Request $request): Response
    {
        $tenants = TenantProfile::query()
            ->with([
                'user:user_id,full_name,username,contact_number',
                'room:room_id,room_number',
            ])
            ->when($request->search, function ($query, $search) {
                $query->where(function ($q) use ($search) {
                    $q->whereHas('user', function ($u) use ($search) {
                        $u->where('full_name', 'like', "%{$search}%")
                            ->orWhere('username', 'like', "%{$search}%");
                    })->orWhereHas('room', fn ($r) => $r->where('room_number', 'like', "%{$search}%"));
                });
            })
            ->when($request->room && $request->room !== 'all', fn ($q) => $q->where('room_id', $request->room))
            ->when($request->status && $request->status !== 'all', fn ($q) => $q->where('status', $request->status))
            ->orderByDesc('tenant_id')
            ->paginate(8)
            ->withQueryString();

        $rooms = Room::withCount(['tenants as occupied_count' => fn ($q) => $q->whereIn('status', self::OCCUPYING)])
            ->orderBy('room_number')
            ->get()
            ->map(fn ($r) => [
                'room_id' => $r->room_id,
                'room_number' => $r->room_number,
                'capacity' => $r->capacity,
                'status' => $r->status,
                'free' => max(0, $r->capacity - $r->occupied_count),
            ]);

        $totalCapacity = (int) Room::sum('capacity');
        $active = TenantProfile::where('status', 'active')->count();
        $bookableBeds = (int) Room::where('status', '!=', 'maintenance')->sum('capacity');
        $occupiedBeds = TenantProfile::whereIn('status', self::OCCUPYING)->whereNotNull('room_id')->count();

        return Inertia::render('admin/tenants/index', [
            'tenants' => $tenants,
            'rooms' => $rooms,
            'filters' => $request->only('search', 'room', 'status'),
            'summary' => [
                'total_capacity' => $totalCapacity,
                'rooms_configured' => Room::count(),
                'active' => $active,
                'occupancy_rate' => $totalCapacity > 0 ? round(($active / $totalCapacity) * 100, 1) : 0,
                'pending' => TenantProfile::where('status', 'pending')->count(),
                'available_slots' => max(0, $bookableBeds - $occupiedBeds),
            ],
            'status' => $request->session()->get('status'),
            'credentials' => $request->session()->get('temp_credentials'),
        ]);
    }

    public function store(Request $request): RedirectResponse
    {
        $data = $request->validate($this->rules());

        $this->ensureRoomHasFreeBed((int) $data['room_id'], $data['status']);

        $tempPassword = Str::password(10, symbols: false);

        DB::transaction(function () use ($data, $tempPassword) {
            $user = User::create([
                'username' => $data['username'],
                'password_hash' => $tempPassword,
                'role' => 'tenant',
                'full_name' => $data['full_name'],
                'contact_number' => $data['contact_number'],
            ]);

            // New tenants must set their own password on first login
            $user->forceFill(['must_change_password' => true])->save();

            TenantProfile::create(
                $this->profileData($data) + [
                    'user_id' => $user->user_id,
                    'move_in_date' => $data['move_in_date'] ?? now()->toDateString(),
                ]
            );
        });

        $this->syncRoomStatus((int) $data['room_id']);

        return back()
            ->with('status', 'Tenant account created.')
            ->with('temp_credentials', [
                'full_name' => $data['full_name'],
                'username' => $data['username'],
                'password' => $tempPassword,
            ]);
    }

    public function update(Request $request, TenantProfile $tenant): RedirectResponse
    {
        $data = $request->validate($this->rules($tenant));

        $this->ensureRoomHasFreeBed((int) $data['room_id'], $data['status'], $tenant->tenant_id);

        $oldRoomId = $tenant->room_id;
        $wasActive = $tenant->status === 'active';
        $oldMoveIn = optional($tenant->move_in_date)->toDateString();

        // Newly activated and the date wasn't changed by hand: move-in is today.
        if (! $wasActive && $data['status'] === 'active' && (($data['move_in_date'] ?? null) === null || $data['move_in_date'] === $oldMoveIn)) {
            $data['move_in_date'] = now()->toDateString();
        }

        DB::transaction(function () use ($data, $tenant) {
            $tenant->user->update([
                'full_name' => $data['full_name'],
                'username' => $data['username'],
                'contact_number' => $data['contact_number'],
            ]);

            $tenant->update(
                $this->profileData($data) + [
                    'move_in_date' => $data['move_in_date'] ?? $tenant->move_in_date,
                ]
            );
        });

        $this->syncRoomStatus($oldRoomId);
        $this->syncRoomStatus((int) $data['room_id']);

        return back()->with('status', 'Tenant updated.');
    }

    public function destroy(TenantProfile $tenant): RedirectResponse
    {
        $roomId = $tenant->room_id;

        $tenant->user->delete();

        $this->syncRoomStatus($roomId);

        return back()->with('status', 'Tenant deleted.');
    }

    public function resetPassword(TenantProfile $tenant): RedirectResponse
    {
        $tempPassword = Str::password(10, symbols: false);

        // The tenant must choose a new password again after a reset
        $tenant->user->forceFill([
            'password_hash' => $tempPassword,
            'must_change_password' => true,
        ])->save();

        return back()
            ->with('status', 'Password reset.')
            ->with('temp_credentials', [
                'full_name' => $tenant->user->full_name,
                'username' => $tenant->user->username,
                'password' => $tempPassword,
            ]);
    }

    /**
     * Validation rules shared by store() and update().
     * Pass the tenant when editing so unique rules ignore their own record.
     */
    private function rules(?TenantProfile $tenant = null): array
    {
        $username = Rule::unique('users', 'username');
        $contact = Rule::unique('users', 'contact_number');

        if ($tenant) {
            $username->ignore($tenant->user_id, 'user_id');
            $contact->ignore($tenant->user_id, 'user_id');
        }

        return [
            'full_name' => ['required', 'string', 'max:150'],
            'username' => ['required', 'string', 'max:100', $username],
            'contact_number' => ['required', 'string', 'max:20', 'regex:/^[0-9+\s-]+$/', $contact],
            'room_id' => ['required', 'exists:rooms,room_id'],
            'bed_number' => ['nullable', 'string', 'max:50'],
            'address' => ['nullable', 'string', 'max:255'],
            'emergency_contact_name' => ['nullable', 'string', 'max:150'],
            'emergency_contact_relationship' => ['nullable', 'string', 'max:100'],
            'emergency_contact_number' => ['nullable', 'string', 'max:20', 'regex:/^[0-9+\s-]+$/'],
            'status' => ['required', 'in:active,pending,inactive'],
            'move_in_date' => ['nullable', 'date'],
        ];
    }

    /**
     * The tenant_profiles columns, built from validated input.
     * Also keeps the old single "emergency_contact" text in sync so the page
     * never falls back to stale legacy text after someone clears the new fields.
     */
    private function profileData(array $data): array
    {
        $name = $data['emergency_contact_name'] ?? null;
        $relationship = $data['emergency_contact_relationship'] ?? null;
        $number = $data['emergency_contact_number'] ?? null;

        $legacy = null;
        if ($name || $number) {
            $legacy = trim(($name ?? '') . ($relationship ? " ({$relationship})" : ''));
            if ($number) {
                $legacy = $legacy !== '' ? "{$legacy} - {$number}" : $number;
            }
        }

        return [
            'room_id' => $data['room_id'],
            'bed_number' => $data['bed_number'] ?? null,
            'address' => $data['address'] ?? null,
            'emergency_contact' => $legacy,
            'emergency_contact_name' => $name,
            'emergency_contact_relationship' => $relationship,
            'emergency_contact_number' => $number,
            'status' => $data['status'],
        ];
    }

    private function ensureRoomHasFreeBed(int $roomId, string $status, ?int $ignoreTenantId = null): void
    {
        if (! in_array($status, self::OCCUPYING)) {
            return;
        }

        $room = Room::findOrFail($roomId);

        $occupied = TenantProfile::where('room_id', $roomId)
            ->whereIn('status', self::OCCUPYING)
            ->when($ignoreTenantId, fn ($q) => $q->where('tenant_id', '!=', $ignoreTenantId))
            ->count();

        if ($room->status === 'maintenance' || $occupied >= $room->capacity) {
            throw ValidationException::withMessages([
                'room_id' => 'This room has no free beds.',
            ]);
        }
    }

    private function syncRoomStatus(?int $roomId): void
    {
        if (! $roomId) {
            return;
        }

        $room = Room::find($roomId);

        if (! $room || $room->status === 'maintenance') {
            return;
        }

        $hasTenants = TenantProfile::where('room_id', $roomId)
            ->whereIn('status', self::OCCUPYING)
            ->exists();

        $room->update(['status' => $hasTenants ? 'occupied' : 'available']);
    }
}
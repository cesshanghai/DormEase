<?php

namespace App\Http\Controllers\Admin;

use App\Http\Controllers\Controller;
use App\Models\MaintenanceRequest;
use App\Models\Room;
use App\Models\TenantProfile;
use App\Models\User;
use Illuminate\Database\Eloquent\Collection as EloquentCollection;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Collection;
use Illuminate\Support\Facades\Storage;
use Inertia\Inertia;
use Inertia\Response;

class MaintenanceController extends Controller
{
    private const CATEGORIES = ['Plumbing', 'Electrical', 'Furniture', 'Cleaning'];

    public function index(Request $request): Response
    {
        return Inertia::render('admin/maintenance/index', [
            'requests' => $this->requests($request),
            'categories' => self::CATEGORIES,
            'rooms' => $this->roomsWithTenants(),
            'staffOptions' => $this->staffOptions(),
            'filters' => $request->only('search', 'category'),
            'counts' => $this->counts(),
            'status' => $request->session()->get('status'),
        ]);
    }

    public function store(Request $request): RedirectResponse
    {
        $data = $request->validate([
            'room_id' => 'required|exists:rooms,room_id',
            'tenant_id' => 'nullable|exists:tenant_profiles,tenant_id',
            'category' => 'required|string|max:100',
            'priority' => 'required|in:urgent,routine',
            'description' => 'required|string|max:1000',
            'photo' => 'nullable|image|max:5120',
            'assigned_to' => 'nullable|exists:users,user_id',
        ]);

        $photoUrl = null;
        if ($request->hasFile('photo')) {
            $photoUrl = Storage::url($request->file('photo')->store('maintenance', 'public'));
        }

        MaintenanceRequest::create([
            'room_id' => $data['room_id'],
            'tenant_id' => $data['tenant_id'] ?: null,
            'reported_by' => $data['tenant_id'] ? null : $request->user()->full_name,
            'category' => $data['category'],
            'priority' => $data['priority'],
            'description' => $data['description'],
            'photo_url' => $photoUrl,
            'assigned_to' => $data['assigned_to'] ?: null,
            'status' => ! empty($data['assigned_to']) ? 'in_progress' : 'pending',
        ]);

        return back()->with('status', 'Work order logged.');
    }

    public function assign(Request $request, MaintenanceRequest $maintenance): RedirectResponse
    {
        $data = $request->validate([
            'assigned_to' => 'required|exists:users,user_id',
        ]);

        $maintenance->update([
            'assigned_to' => $data['assigned_to'],
            'status' => 'in_progress',
        ]);

        return back()->with('status', 'Request assigned.');
    }

    public function resolve(MaintenanceRequest $maintenance): RedirectResponse
    {
        $maintenance->update([
            'status' => 'resolved',
            'resolved_at' => now(),
        ]);

        return back()->with('status', 'Request marked as resolved.');
    }

    public function destroy(MaintenanceRequest $maintenance): RedirectResponse
    {
        $maintenance->delete();

        return back()->with('status', 'Request deleted.');
    }

    /* ---------- helpers (split out of index() so it stays small) ---------- */

    private function requests(Request $request): EloquentCollection
    {
        $search = $request->input('search');
        $category = $request->input('category');

        return MaintenanceRequest::query()
            ->with([
                'tenant.user:user_id,full_name',
                'room:room_id,room_number',
                'assignee:user_id,full_name',
                'assignee.staffProfile:staff_id,user_id,position',
            ])
            ->when($search, function ($query) use ($search) {
                $query->where(function ($q) use ($search) {
                    $q->where('description', 'like', "%{$search}%")
                        ->orWhere('reported_by', 'like', "%{$search}%")
                        ->orWhereHas('room', fn ($r) => $r->where('room_number', 'like', "%{$search}%"))
                        ->orWhereHas('tenant.user', fn ($u) => $u->where('full_name', 'like', "%{$search}%"));
                });
            })
            ->when($category && $category !== 'all', fn ($q) => $q->where('category', $category))
            ->orderByDesc('created_at')
            ->get();
    }

    private function staffOptions(): Collection
    {
        return User::where('role', 'staff')
            ->with('staffProfile:staff_id,user_id,position,status')
            ->whereHas('staffProfile', fn ($q) => $q->where('status', 'active'))
            ->get()
            ->map(fn ($u) => [
                'user_id' => $u->user_id,
                'full_name' => $u->full_name,
                'position' => $u->staffProfile->position ?? null,
            ]);
    }

    private function roomsWithTenants(): Collection
    {
        $tenantsByRoom = TenantProfile::with('user:user_id,full_name')
            ->where('status', 'active')
            ->get()
            ->groupBy('room_id');

        return Room::select('room_id', 'room_number')
            ->orderBy('room_number')
            ->get()
            ->map(fn ($r) => [
                'room_id' => $r->room_id,
                'room_number' => $r->room_number,
                'tenants' => ($tenantsByRoom[$r->room_id] ?? collect())->map(fn ($t) => [
                    'tenant_id' => $t->tenant_id,
                    'name' => $t->user->full_name ?? 'Tenant',
                ])->values(),
            ]);
    }

    /** @return array{new: int, in_progress: int, resolved: int} */
    private function counts(): array
    {
        return [
            'new' => MaintenanceRequest::where('status', 'pending')->count(),
            'in_progress' => MaintenanceRequest::where('status', 'in_progress')->count(),
            'resolved' => MaintenanceRequest::where('status', 'resolved')->count(),
        ];
    }
}
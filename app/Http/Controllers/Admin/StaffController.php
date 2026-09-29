<?php

namespace App\Http\Controllers\Admin;

use App\Http\Controllers\Controller;
use App\Models\StaffProfile;
use App\Models\User;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use Illuminate\Validation\Rule;
use Inertia\Inertia;
use Inertia\Response;

class StaffController extends Controller
{
    private const POSITIONS = ['Maintenance Staff', 'Front Desk', 'Caretaker', 'Security'];

    public function index(Request $request): Response
    {
        $staff = StaffProfile::query()
            ->with('user:user_id,full_name,username,contact_number')
            ->when($request->search, function ($query, $search) {
                $query->where(function ($q) use ($search) {
                    $q->where('position', 'like', "%{$search}%")
                        ->orWhereHas('user', fn ($u) => $u
                            ->where('full_name', 'like', "%{$search}%")
                            ->orWhere('username', 'like', "%{$search}%")
                            ->orWhere('contact_number', 'like', "%{$search}%"));
                });
            })
            ->when($request->position && $request->position !== 'all', fn ($q) => $q->where('position', $request->position))
            ->when($request->status && $request->status !== 'all', fn ($q) => $q->where('status', $request->status))
            ->orderBy('staff_id')
            ->paginate(8)
            ->withQueryString();

        $total = StaffProfile::count();
        $active = StaffProfile::where('status', 'active')->count();

        return Inertia::render('admin/staff/index', [
            'staff' => $staff,
            'positions' => self::POSITIONS,
            'filters' => $request->only('search', 'position', 'status'),
            'counts' => [
                'total' => $total,
                'active' => $active,
                'inactive' => $total - $active,
                'coverage' => $total > 0 ? round(($active / $total) * 100) : 0,
                'maintenance' => StaffProfile::where('position', 'Maintenance Staff')->count(),
                'desk' => StaffProfile::whereIn('position', ['Front Desk', 'Caretaker', 'Security'])->count(),
            ],
            'status' => $request->session()->get('status'),
            'credentials' => $request->session()->get('temp_credentials'),
        ]);
    }

    public function store(Request $request): RedirectResponse
    {
        $data = $request->validate([
            'full_name' => 'required|string|max:150',
            'username' => 'required|string|max:100|unique:users,username',
            'contact_number' => 'required|string|max:20|unique:users,contact_number',
            'position' => ['required', Rule::in(self::POSITIONS)],
            'status' => 'required|in:active,inactive',
            'hired_date' => 'nullable|date',
        ]);

        $tempPassword = Str::password(10, symbols: false);

        DB::transaction(function () use ($data, $tempPassword) {
            $user = User::create([
                'username' => $data['username'],
                'password_hash' => $tempPassword,
                'role' => 'staff',
                'full_name' => $data['full_name'],
                'contact_number' => $data['contact_number'],
            ]);

            StaffProfile::create([
                'user_id' => $user->user_id,
                'position' => $data['position'],
                'status' => $data['status'],
                'hired_date' => $data['hired_date'] ?? now()->toDateString(),
            ]);
        });

        return back()
            ->with('status', 'Staff account created.')
            ->with('temp_credentials', [
                'full_name' => $data['full_name'],
                'username' => $data['username'],
                'password' => $tempPassword,
            ]);
    }

    public function update(Request $request, StaffProfile $staff): RedirectResponse
    {
        $data = $request->validate([
            'full_name' => 'required|string|max:150',
            'username' => ['required', 'string', 'max:100', Rule::unique('users', 'username')->ignore($staff->user_id, 'user_id')],
            'contact_number' => ['required', 'string', 'max:20', Rule::unique('users', 'contact_number')->ignore($staff->user_id, 'user_id')],
            'position' => ['required', Rule::in(self::POSITIONS)],
            'status' => 'required|in:active,inactive',
            'hired_date' => 'nullable|date',
        ]);

        DB::transaction(function () use ($data, $staff) {
            $staff->user->update([
                'full_name' => $data['full_name'],
                'username' => $data['username'],
                'contact_number' => $data['contact_number'],
            ]);

            $staff->update([
                'position' => $data['position'],
                'status' => $data['status'],
                'hired_date' => $data['hired_date'] ?? $staff->hired_date,
            ]);
        });

        return back()->with('status', 'Staff updated.');
    }

    public function destroy(StaffProfile $staff): RedirectResponse
    {
        $staff->user->delete();

        return back()->with('status', 'Staff deleted.');
    }

    public function resetPassword(StaffProfile $staff): RedirectResponse
    {
        $tempPassword = Str::password(10, symbols: false);

        $staff->user->update(['password_hash' => $tempPassword]);

        return back()
            ->with('status', 'Password reset.')
            ->with('temp_credentials', [
                'full_name' => $staff->user->full_name,
                'username' => $staff->user->username,
                'password' => $tempPassword,
            ]);
    }
}
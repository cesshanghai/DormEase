<?php

namespace App\Http\Controllers\Admin;

use App\Http\Controllers\Controller;
use App\Models\Room;
use App\Models\TenantApplication;
use App\Models\TenantProfile;
use App\Models\User;
use App\Notifications\TenantApplicationReviewed;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Notification;
use Illuminate\Support\Str;
use Illuminate\Validation\ValidationException;
use Inertia\Inertia;
use Inertia\Response;

class ApplicationController extends Controller
{
    private const OCCUPYING = ['active', 'pending'];

    public function index(Request $request): Response
    {
        $applications = TenantApplication::query()
            ->with('room:room_id,room_number,monthly_rate')
            ->when($request->search, function ($q, $search) {
                $q->where(function ($w) use ($search) {
                    $w->where('first_name', 'like', "%{$search}%")
                        ->orWhere('last_name', 'like', "%{$search}%")
                        ->orWhere('reference', 'like', "%{$search}%")
                        ->orWhere('mobile_number', 'like', "%{$search}%");
                });
            })
            ->when($request->status && $request->status !== 'all', fn ($q) => $q->where('status', $request->status))
            ->orderByRaw("case status when 'pending' then 0 else 1 end")
            ->orderByDesc('application_id')
            ->paginate(8)
            ->withQueryString()
            ->through(fn (TenantApplication $a) => [
                'application_id' => $a->application_id,
                'reference' => $a->reference,
                'full_name' => $a->full_name,
                'gender' => $a->gender,
                'age' => $a->age,
                'birth_date' => $a->birth_date?->toDateString(),
                'mobile_number' => $a->mobile_number,
                'email' => $a->email,
                'address' => $a->address,
                'father_name' => $a->father_name,
                'father_contact' => $a->father_contact,
                'mother_maiden_name' => $a->mother_maiden_name,
                'mother_contact' => $a->mother_contact,
                'medical_conditions' => $a->medical_conditions,
                'course' => $a->course,
                'school' => $a->school,
                'room_id' => $a->room_id,
                'room_number' => $a->room?->room_number,
                'room_rate' => $a->room ? (float) $a->room->monthly_rate : null,
                'deposit' => $a->deposit !== null ? (float) $a->deposit : null,
                'status' => $a->status,
                'admin_remarks' => $a->admin_remarks,
                'tenant_id' => $a->tenant_id,
                'created_at' => $a->created_at?->toISOString(),
                'reviewed_at' => $a->reviewed_at?->toISOString(),
            ]);

        $rooms = Room::withCount(['tenants as occupied_count' => fn ($q) => $q->whereIn('status', self::OCCUPYING)])
            ->orderBy('room_number')
            ->get()
            ->map(fn ($r) => [
                'room_id' => $r->room_id,
                'room_number' => $r->room_number,
                'status' => $r->status,
                'monthly_rate' => (float) $r->monthly_rate,
                'free' => max(0, $r->capacity - $r->occupied_count),
            ]);

        return Inertia::render('admin/applications/index', [
            'applications' => $applications,
            'rooms' => $rooms,
            'filters' => $request->only('search', 'status'),
            'counts' => [
                'pending' => TenantApplication::where('status', 'pending')->count(),
                'approved' => TenantApplication::where('status', 'approved')->count(),
                'rejected' => TenantApplication::where('status', 'rejected')->count(),
            ],
            'status' => $request->session()->get('status'),
            'credentials' => $request->session()->get('temp_credentials'),
        ]);
    }

    /**
     * Approve = the applicant becomes a tenant automatically (user account +
     * tenant profile), reserved as "pending move-in" until the contract is signed.
     */
    public function approve(Request $request, TenantApplication $application): RedirectResponse
    {
        $data = $request->validate([
            'room_id' => ['required', 'exists:rooms,room_id'],
            'bed_number' => ['nullable', 'string', 'max:50'],
            'deposit' => ['nullable', 'numeric', 'min:0', 'max:99999999'],
            'move_in_date' => ['nullable', 'date'],
        ]);

        // A temporary password is created and emailed to the applicant with their username.
        $tempPassword = Str::password(10, symbols: false);
        $credentials = null;

        DB::transaction(function () use ($application, $data, $request, $tempPassword, &$credentials) {
            $app = TenantApplication::whereKey($application->getKey())->lockForUpdate()->firstOrFail();

            if ($app->status !== 'pending') {
                throw ValidationException::withMessages(['application' => 'This application was already reviewed.']);
            }

            $this->ensureRoomHasFreeBed((int) $data['room_id']);
            $this->ensureNotRegistered($app);

            $username = $app->username && ! User::where('username', $app->username)->exists()
                ? $app->username
                : $this->uniqueUsername($app);

            $user = User::create([
                'username' => $username,
                'email' => $app->email && ! User::where('email', $app->email)->exists() ? $app->email : null,
                'password_hash' => $tempPassword,
                'role' => 'tenant',
                'full_name' => $app->full_name,
                'contact_number' => $app->mobile_number,
            ]);

            // They set their own password on first login.
            $user->forceFill(['must_change_password' => true])->save();

            // The first parent on the sheet doubles as the emergency contact.
            $useFather = filled($app->father_name);
            $ecName = $useFather ? $app->father_name : $app->mother_maiden_name;
            $ecRelationship = $useFather ? 'Father' : 'Mother';
            $ecNumber = $useFather ? $app->father_contact : $app->mother_contact;

            $tenant = TenantProfile::create([
                'user_id' => $user->user_id,
                'room_id' => $data['room_id'],
                'bed_number' => $data['bed_number'] ?? null,
                'address' => $app->address,
                'emergency_contact' => "{$ecName} ({$ecRelationship}) - {$ecNumber}",
                'emergency_contact_name' => $ecName,
                'emergency_contact_relationship' => $ecRelationship,
                'emergency_contact_number' => $ecNumber,
                'move_in_date' => $data['move_in_date'] ?? now()->toDateString(),
                'status' => 'pending',
            ]);

            $app->update([
                'status' => 'approved',
                'room_id' => $data['room_id'],
                'deposit' => $data['deposit'] ?? null,
                'tenant_id' => $tenant->tenant_id,
                'reviewed_by' => $request->user()->getKey(),
                'reviewed_at' => now(),
                'admin_remarks' => null,
            ]);

            $credentials = [
                'full_name' => $app->full_name,
                'username' => $username,
                'password' => $tempPassword,
            ];

            $app->update(['username' => $username]);
        });

        $this->syncRoomStatus((int) $data['room_id']);

        $application->refresh();
        $emailed = $this->notifyApplicant($application, $credentials['username'], $credentials['password']);

        return back()
            ->with('status', "{$application->full_name} was approved and added as a tenant. "
                . ($emailed
                    ? "Their username and temporary password were emailed to {$application->email}."
                    : 'The email could not be sent, so please give them the login details below.'))
            // The login details only pop up when the email did not go out (otherwise it would be confusing).
            ->with('temp_credentials', $emailed ? null : $credentials);
    }

    public function reject(Request $request, TenantApplication $application): RedirectResponse
    {
        $data = $request->validate([
            'admin_remarks' => ['nullable', 'string', 'max:500'],
        ]);

        if ($application->status !== 'pending') {
            return back()->with('status', 'This application was already reviewed.');
        }

        $application->update([
            'status' => 'rejected',
            'admin_remarks' => $data['admin_remarks'] ?? null,
            'reviewed_by' => $request->user()->getKey(),
            'reviewed_at' => now(),
        ]);

        $this->notifyApplicant($application);

        return back()->with('status', 'Application rejected.');
    }

    /** Printable contract (house rules + the applicant's filled-in Tenant Information Sheet). */
    public function contract(TenantApplication $application): Response
    {
        $application->load('room:room_id,room_number,monthly_rate');

        return Inertia::render('admin/applications/contract', [
            'application' => [
                'reference' => $application->reference,
                'status' => $application->status,
                'formal_name' => $application->formal_name,
                'gender' => $application->gender,
                'age' => $application->age,
                'birth_date' => $application->birth_date?->format('F j, Y'),
                'mobile_number' => $application->mobile_number,
                'address' => $application->address,
                'father_name' => $application->father_name,
                'father_contact' => $application->father_contact,
                'mother_maiden_name' => $application->mother_maiden_name,
                'mother_contact' => $application->mother_contact,
                'medical_conditions' => $application->medical_conditions,
                'room_number' => $application->room?->room_number,
                'deposit' => $application->deposit !== null
                    ? (float) $application->deposit
                    : ($application->room ? (float) $application->room->monthly_rate : null),
                'course' => $application->course,
                'school' => $application->school,
            ],
        ]);
    }

    /** Returns true when the email went out. A mail problem must never undo the review. */
    private function notifyApplicant(TenantApplication $application, ?string $username = null, ?string $tempPassword = null): bool
    {
        if (! $application->email) {
            return false;
        }

        try {
            Notification::route('mail', $application->email)
                ->notify(new TenantApplicationReviewed($application, $username, $tempPassword));

            return true;
        } catch (\Throwable $e) {
            report($e);

            return false;
        }
    }

    private function ensureRoomHasFreeBed(int $roomId): void
    {
        $room = Room::lockForUpdate()->findOrFail($roomId);

        $occupied = TenantProfile::where('room_id', $roomId)->whereIn('status', self::OCCUPYING)->count();

        if ($room->status === 'maintenance' || $occupied >= $room->capacity) {
            throw ValidationException::withMessages(['room_id' => 'This room has no free beds.']);
        }
    }

    /** Someone may have been added by the admin by hand after this person applied. */
    private function ensureNotRegistered(TenantApplication $app): void
    {
        $digits = fn (?string $n) => substr(preg_replace('/\D/', '', (string) $n), -10);

        $taken = User::whereNotNull('contact_number')->pluck('contact_number')
            ->contains(fn ($n) => $digits($n) === $digits($app->mobile_number));

        if ($taken) {
            throw ValidationException::withMessages([
                'application' => 'A tenant account with this mobile number already exists.',
            ]);
        }
    }

    private function uniqueUsername(TenantApplication $app): string
    {
        $base = Str::of(Str::ascii($app->first_name . '.' . $app->last_name))
            ->lower()
            ->replaceMatches('/\s+/', '')
            ->replaceMatches('/[^a-z0-9.]/', '')
            ->toString();

        $base = $base !== '' && $base !== '.' ? $base : 'tenant';

        $username = $base;
        $i = 1;

        while (User::where('username', $username)->exists()) {
            $username = $base . (++$i);
        }

        return $username;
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

        $room->update([
            'status' => TenantProfile::where('room_id', $roomId)->whereIn('status', self::OCCUPYING)->exists()
                ? 'occupied'
                : 'available',
        ]);
    }
}
<?php

namespace App\Http\Controllers;

use App\Models\Room;
use App\Models\TenantApplication;
use App\Models\TenantProfile;
use App\Models\User;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Hash;
use Illuminate\Validation\Rule;
use Illuminate\Validation\ValidationException;
use Inertia\Inertia;
use Inertia\Response;

/**
 * Public (no login) tenant application: a visitor fills in the Tenant
 * Information Sheet online and can check the result with a reference number.
 */
class ApplicationController extends Controller
{
    private const OCCUPYING = ['active', 'pending'];

    public function create(Request $request): Response
    {
        $rooms = Room::withCount(['tenants as occupied_count' => fn ($q) => $q->whereIn('status', self::OCCUPYING)])
            ->where('status', '!=', 'maintenance')
            ->orderBy('room_number')
            ->get()
            ->map(fn ($r) => [
                'room_id' => $r->room_id,
                'room_number' => $r->room_number,
                'free' => max(0, $r->capacity - $r->occupied_count),
                'monthly_rate' => (float) $r->monthly_rate,
            ])
            ->filter(fn ($r) => $r['free'] > 0)
            ->values();

        // Opened from a room QR code? Pre-select that room.
        $preferred = (int) ($request->query('room') ?: data_get(session('portal_room'), 'id', 0));

        return Inertia::render('tenant/portal/apply', [
            'rooms' => $rooms,
            'preferredRoom' => $rooms->contains('room_id', $preferred) ? $preferred : null,
        ]);
    }

    public function store(Request $request): RedirectResponse
    {
        $data = $request->validate([
            'last_name' => ['required', 'string', 'max:100'],
            'first_name' => ['required', 'string', 'max:100'],
            'middle_name' => ['nullable', 'string', 'max:100'],
            'gender' => ['required', Rule::in(['Male', 'Female'])],
            'birth_date' => ['required', 'date', 'before:today', 'after:1920-01-01'],
            'mobile_number' => ['required', 'string', 'max:20', 'regex:/^[0-9+\s-]+$/'],
            'email' => ['nullable', 'email', 'max:255'],
            'username' => ['required', 'string', 'min:4', 'max:30', 'regex:/^[a-z0-9._]+$/', 'unique:users,username'],
            'password' => ['required', 'string', 'min:8', 'confirmed'],
            'address' => ['required', 'string', 'max:255'],
            'father_name' => ['nullable', 'string', 'max:150', 'required_without:mother_maiden_name'],
            'father_contact' => ['nullable', 'string', 'max:20', 'regex:/^[0-9+\s-]+$/', 'required_with:father_name'],
            'mother_maiden_name' => ['nullable', 'string', 'max:150', 'required_without:father_name'],
            'mother_contact' => ['nullable', 'string', 'max:20', 'regex:/^[0-9+\s-]+$/', 'required_with:mother_maiden_name'],
            'medical_conditions' => ['nullable', 'string', 'max:1000'],
            'course' => ['nullable', 'string', 'max:150'],
            'school' => ['nullable', 'string', 'max:150'],
            'room_id' => ['required', 'exists:rooms,room_id'],
            'agree' => ['accepted'],
        ], [
            'father_name.required_without' => 'Enter your father or your mother (at least one parent/guardian).',
            'mother_maiden_name.required_without' => 'Enter your mother or your father (at least one parent/guardian).',
            'username.regex' => 'Username can only use lowercase letters, numbers, dots and underscores.',
            'username.unique' => 'That username is already taken. Please choose another.',
            'agree.accepted' => 'Please confirm that you have read the house rules.',
        ]);

        $digits = $this->digits($data['mobile_number']);

        // Already a resident?
        $registered = User::whereNotNull('contact_number')->pluck('contact_number')
            ->contains(fn ($n) => $this->digits($n) === $digits);

        if ($registered || (! empty($data['email']) && User::where('email', $data['email'])->exists())) {
            throw ValidationException::withMessages([
                'mobile_number' => 'This mobile number or email is already registered with DormEase.',
            ]);
        }

        // Someone else is already waiting with the same username?
        if (TenantApplication::where('status', 'pending')->where('username', $data['username'])->exists()) {
            throw ValidationException::withMessages(['username' => 'That username is already taken. Please choose another.']);
        }

        // Already waiting for a decision?
        $waiting = TenantApplication::where('status', 'pending')->pluck('mobile_number')
            ->contains(fn ($n) => $this->digits($n) === $digits);

        if ($waiting) {
            throw ValidationException::withMessages([
                'mobile_number' => 'You already have a pending application with this mobile number. Use "Check application status" instead.',
            ]);
        }

        $room = Room::findOrFail($data['room_id']);
        $occupied = TenantProfile::where('room_id', $room->room_id)->whereIn('status', self::OCCUPYING)->count();

        if ($room->status === 'maintenance' || $occupied >= $room->capacity) {
            throw ValidationException::withMessages([
                'room_id' => 'Sorry, that room has no free beds right now. Please choose another room.',
            ]);
        }

        $passwordHash = Hash::make($data['password']);
        unset($data['agree'], $data['password'], $data['password_confirmation']);

        $application = TenantApplication::create($data + [
            'password_hash' => $passwordHash,
            'reference' => TenantApplication::newReference(),
            'status' => 'pending',
        ]);

        // Lets the status page open right after submitting, without asking for the mobile number again.
        session(['applied_reference' => $application->reference]);

        return redirect()->route('portal.apply.status', ['reference' => $application->reference]);
    }

    /**
     * Applicant checks their application with the reference number and the
     * mobile number they applied with.
     */
    public function status(Request $request): Response
    {
        $reference = strtoupper(trim((string) $request->query('reference', '')));
        $mobile = (string) $request->query('mobile', '');

        $application = null;
        $notFound = false;

        if ($reference !== '') {
            $found = TenantApplication::with('room:room_id,room_number')->where('reference', $reference)->first();

            $justApplied = session('applied_reference') === $reference;
            $mobileMatches = $mobile !== '' && $found && $this->digits($found->mobile_number) === $this->digits($mobile);

            if ($found && ($justApplied || $mobileMatches)) {
                $application = [
                    'reference' => $found->reference,
                    'name' => $found->full_name,
                    'status' => $found->status,
                    'room' => $found->room?->room_number,
                    'username' => $found->status === 'approved' ? $found->username : null,
                    'remarks' => $found->status === 'rejected' ? $found->admin_remarks : null,
                    'submitted_at' => $found->created_at?->toISOString(),
                    'reviewed_at' => $found->reviewed_at?->toISOString(),
                    'just_applied' => $justApplied && $found->status === 'pending',
                ];
            } else {
                $notFound = true;
            }
        }

        return Inertia::render('tenant/portal/application-status', [
            'application' => $application,
            'notFound' => $notFound,
            'query' => ['reference' => $reference, 'mobile' => $mobile],
        ]);
    }

    /** Compare phone numbers by their last 10 digits so 0917… and +63917… match. */
    private function digits(?string $number): string
    {
        $d = preg_replace('/\D/', '', (string) $number);

        return strlen($d) > 10 ? substr($d, -10) : $d;
    }
}
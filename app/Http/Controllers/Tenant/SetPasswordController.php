<?php

namespace App\Http\Controllers\Tenant;

use App\Http\Controllers\Controller;
use App\Models\TenantProfile;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Hash;
use Illuminate\Validation\Rules\Password;
use Illuminate\Validation\ValidationException;
use Inertia\Inertia;
use Inertia\Response;

class SetPasswordController extends Controller
{
    public function show(Request $request): Response|RedirectResponse
    {
        $user = $request->user();

        if (! $user->must_change_password) {
            return redirect()->route('tenant.dashboard');
        }

        $profile = TenantProfile::with('room:room_id,room_number')
            ->where('user_id', $user->user_id)
            ->first();

        return Inertia::render('tenant/set-password', [
            'firstName' => explode(' ', trim($user->full_name))[0],
            'room' => $profile?->room?->room_number,
            'bed' => $profile?->bed_number,
        ]);
    }

    public function update(Request $request): RedirectResponse
    {
        $user = $request->user();

        $request->validate([
            'password' => ['required', 'confirmed', Password::min(8)->letters()->numbers()],
        ]);

        if (Hash::check($request->password, $user->password_hash)) {
            throw ValidationException::withMessages([
                'password' => 'Choose a password different from your temporary one.',
            ]);
        }

        $user->forceFill([
            'password_hash' => Hash::make($request->password),
            'must_change_password' => false,
        ])->save();

        return redirect()->route('tenant.dashboard')->with('status', 'Password updated.');
    }
}
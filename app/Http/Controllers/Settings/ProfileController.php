<?php

namespace App\Http\Controllers\Settings;

use App\Http\Controllers\Controller;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Illuminate\Validation\Rule;
use Inertia\Inertia;

class ProfileController extends Controller
{
    /**
     * Admins edit their profile inside the sidebar Settings page (Profile tab).
     * Other roles (e.g. staff) keep the standalone profile page.
     */
    public function edit(Request $request)
    {
        $user = $request->user();

        if ($user->role === 'admin') {
            return redirect('/admin/settings?tab=profile');
        }

        return Inertia::render('settings/profile', [
            'account' => [
                'name' => $user->name,
                'email' => $user->email,
                'full_name' => $user->full_name,
                'username' => $user->username,
                'contact_number' => $user->contact_number,
                'role' => $user->role,
            ],
        ]);
    }

    public function update(Request $request): RedirectResponse
    {
        $user = $request->user();

        $data = $request->validate([
            'name' => ['sometimes', 'required', 'string', 'max:255'],
            'email' => ['sometimes', 'required', 'string', 'email', 'max:255', Rule::unique('users', 'email')->ignore($user->getKey(), $user->getKeyName())],
            'full_name' => ['sometimes', 'nullable', 'string', 'max:255'],
            'username' => [
                'sometimes',
                'required',
                'string',
                'max:50',
                'regex:/^[A-Za-z0-9._-]+$/',
                Rule::unique($user->getTable(), 'username')->ignore($user->getKey(), $user->getKeyName()),
            ],
            'contact_number' => ['nullable', 'string', 'max:20'],
        ], [
            'username.regex' => 'Use letters, numbers, dots, dashes or underscores only.',
            'username.unique' => 'That username is already taken.',
        ]);

        $primaryData = [
            'full_name' => $data['full_name'] ?? $data['name'] ?? $user->full_name,
            'name' => $data['name'] ?? $user->name,
            'email' => $data['email'] ?? $user->email,
            'username' => $data['username'] ?? $user->username,
            'contact_number' => $data['contact_number'] ?? $user->contact_number,
        ];

        if (isset($data['email']) && $data['email'] !== $user->email) {
            $primaryData['email_verified_at'] = null;
        }

        $user->forceFill($primaryData)->save();

        return redirect()->route('profile.edit')->with('status', 'Profile updated.');
    }

    public function destroy(Request $request): RedirectResponse
    {
        $request->validate([
            'password' => ['required', 'current_password'],
        ]);

        $user = $request->user();

        Auth::guard('web')->logout();
        $user->delete();

        $request->session()->invalidate();
        $request->session()->regenerateToken();

        return redirect('/');
    }
}
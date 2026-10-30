<?php

namespace App\Http\Controllers\Settings;

use App\Http\Controllers\Controller;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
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
            'full_name' => ['required', 'string', 'max:255'],
            'username' => [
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

        // Only these three fields are written. Role and status cannot be changed here.
        $user->forceFill($data)->save();

        return back()->with('status', 'Profile updated.');
    }

    /**
     * Self-service account deletion is turned off. Ask an administrator instead.
     */
    public function destroy(): RedirectResponse
    {
        abort(403, 'Account deletion is disabled.');
    }
}
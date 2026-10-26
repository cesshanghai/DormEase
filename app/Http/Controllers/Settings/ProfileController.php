<?php

namespace App\Http\Controllers\Settings;

use App\Http\Controllers\Controller;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Validation\Rule;
use Inertia\Inertia;
use Inertia\Response;

class ProfileController extends Controller
{
    /**
     * Show the user's profile settings page.
     */
    public function edit(Request $request): Response
    {
        $user = $request->user();

        return Inertia::render('settings/profile', [
            'account' => [
                'full_name' => $user->full_name,
                'username' => $user->username,
                'contact_number' => $user->contact_number,
                'role' => $user->role,
            ],
        ]);
    }

    /**
     * Update the user's profile settings.
     */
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

        return back();
    }

    /**
     * Self-service account deletion is turned off. Ask an administrator instead.
     */
    public function destroy(): RedirectResponse
    {
        abort(403, 'Account deletion is disabled.');
    }
}
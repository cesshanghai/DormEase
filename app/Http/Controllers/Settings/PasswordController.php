<?php

namespace App\Http\Controllers\Settings;

use App\Http\Controllers\Controller;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Hash;
use Illuminate\Validation\Rules\Password;
use Inertia\Inertia;

class PasswordController extends Controller
{
    /**
     * Admins change their password inside the sidebar Settings page (Password tab).
     * Other roles (e.g. staff) keep the standalone password page.
     */
    public function edit(Request $request)
    {
        if ($request->user()->role === 'admin') {
            return redirect('/admin/settings?tab=password');
        }

        return Inertia::render('settings/password', [
            'mustVerifyEmail' => false,
            'status' => $request->session()->get('status'),
        ]);
    }

    /**
     * The hash lives in the `password_hash` column (there is no `password` column).
     */
    public function update(Request $request): RedirectResponse
    {
        $validated = $request->validate([
            'current_password' => ['required', 'current_password'],
            'password' => ['required', Password::defaults(), 'confirmed'],
        ]);

        $request->user()->forceFill([
            'password' => $validated['password'],
        ])->save();

        return redirect('/settings/password')->with('status', 'Password updated.');
    }
}
<?php

namespace App\Http\Controllers\Auth;

use App\Http\Controllers\Controller;
use App\Models\User;
use App\Notifications\AdminResetPassword;
use Illuminate\Auth\Events\PasswordReset;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Password;
use Illuminate\Support\Str;
use Illuminate\Validation\ValidationException;
use Inertia\Inertia;

class AdminPasswordResetController extends Controller
{
    /** Page with the "enter your email" form. */
    public function create()
    {
        return Inertia::render('auth/admin-forgot-password', [
            'status' => session('status'),
        ]);
    }

    /** Send the reset link (admins only). */
    public function store(Request $request)
    {
        $request->validate([
            'email' => ['required', 'email'],
        ]);

        $user = User::where('email', $request->email)
            ->where('role', 'admin')
            ->first();

        if ($user) {
            Password::broker()->sendResetLink(
                ['email' => $user->email],
                fn ($u, $token) => $u->notify(new AdminResetPassword($token))
            );
        }

        // Same message whether or not the email exists (prevents account guessing).
        return back()->with(
            'status',
            'If that email belongs to an admin account, a password reset link has been sent.'
        );
    }

    /** Page opened from the emailed link. */
    public function edit(Request $request, string $token)
    {
        return Inertia::render('auth/admin-reset-password', [
            'token' => $token,
            'email' => (string) $request->query('email', ''),
        ]);
    }

    /** Save the new password. */
    public function update(Request $request)
    {
        $request->validate([
            'token'    => ['required'],
            'email'    => ['required', 'email'],
            'password' => ['required', 'string', 'min:8', 'confirmed'],
        ]);

        $invalid = fn () => ValidationException::withMessages([
            'email' => 'This reset link is invalid or has expired.',
        ]);

        $isAdmin = User::where('email', $request->email)
            ->where('role', 'admin')
            ->exists();

        if (! $isAdmin) {
            throw $invalid();
        }

        $status = Password::broker()->reset(
            $request->only('email', 'password', 'password_confirmation', 'token'),
            function ($user, $password) {
                $user->forceFill([
                    'password_hash'        => Hash::make($password),
                    'must_change_password' => 0,
                    'remember_token'       => Str::random(60),
                ])->save();

                event(new PasswordReset($user));
            }
        );

        if ($status !== Password::PASSWORD_RESET) {
            throw $invalid();   // same message for wrong/expired token
        }

        return redirect('/admin/login')
            ->with('status', 'Password updated. You can sign in now.');
    }
}
<?php

use App\Http\Controllers\Auth\AuthenticatedSessionController;
use App\Models\User;
use Illuminate\Auth\Events\PasswordReset;
use Illuminate\Auth\Events\Verified;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Password;
use Illuminate\Support\Facades\Route;
use Illuminate\Support\Str;
use Illuminate\Validation\Rules;

Route::middleware('guest')->group(function () {
    Route::get('login', [AuthenticatedSessionController::class, 'create'])
        ->name('login');

    Route::post('login', [AuthenticatedSessionController::class, 'store']);

    Route::get('register', function () {
        return response('OK', 200);
    })->name('register');

    Route::post('register', function (Request $request) {
        $request->validate([
            'name' => ['required', 'string', 'max:255'],
            'email' => ['required', 'string', 'email', 'max:255', 'unique:users'],
            'password' => ['required', 'confirmed', Rules\Password::defaults()],
        ]);

        $user = User::create([
            'name' => $request->name,
            'email' => $request->email,
            'password' => $request->password,
            'full_name' => $request->name,
            'username' => strtolower(str_replace([' ', '.'], ['_', '_'], $request->name)).'_'.$request->input('email', 'user'),
            'role' => 'tenant',
        ]);

        Auth::login($user);

        return redirect()->route('dashboard');
    });

    Route::get('forgot-password', function () {
        return response('OK', 200);
    })->name('password.request');

    Route::post('forgot-password', function (Request $request) {
        $request->validate(['email' => ['required', 'email']]);

        $status = Password::sendResetLink(['email' => $request->email]);

        return $status === Password::RESET_LINK_SENT
            ? back()->with('status', __($status))
            : back()->withErrors(['email' => __($status)]);
    })->name('password.email');

    Route::get('reset-password/{token}', function (string $token) {
        return response('OK', 200);
    })->name('password.reset');

    Route::post('reset-password', function (Request $request) {
        $request->validate([
            'token' => ['required'],
            'email' => ['required', 'email'],
            'password' => ['required', 'confirmed', Rules\Password::defaults()],
        ]);

        $status = Password::reset(
            $request->only('email', 'password', 'password_confirmation', 'token'),
            function (User $user, string $password) {
                $user->forceFill([
                    'password' => $password,
                ])->setRememberToken(Str::random(60));

                $user->save();

                event(new PasswordReset($user));
            }
        );

        return $status === Password::PASSWORD_RESET
            ? redirect()->route('login')->with('status', __($status))
            : back()->withErrors(['email' => [__($status)]]);
    })->name('password.update');

    Route::get('admin/login', [AuthenticatedSessionController::class, 'createAdmin'])
        ->name('admin.login');

    Route::post('admin/login', [AuthenticatedSessionController::class, 'storeAdmin'])
        ->name('admin.login.store');
});

Route::middleware('auth')->group(function () {
    // Generic "dashboard" address: send each role to its own home.
    // (It used to return plain text "OK", which showed up on top of the login page.)
    Route::get('/dashboard', function (Request $request) {
        return redirect()->route(match ($request->user()->role) {
            'admin' => 'admin.dashboard',
            'staff' => 'staff.tasks',
            default => 'tenant.dashboard',
        });
    })->name('dashboard');

    Route::get('/confirm-password', function () {
        return response('OK', 200);
    })->name('password.confirm');

    Route::post('/confirm-password', function (Request $request) {
        $request->validate([
            'password' => ['required', 'string'],
        ]);

        if (! Hash::check($request->password, $request->user()->getAuthPassword())) {
            return back()->withErrors(['password' => __('auth.password')]);
        }

        $request->session()->put('auth.password_confirmed_at', time());

        return redirect()->intended();
    });

    Route::get('/verify-email', function () {
        return response('OK', 200);
    })->name('verification.notice');

    Route::get('/email/verify/{id}/{hash}', function (Request $request, string $id, string $hash) {
        $user = User::findOrFail($id);

        if (! hash_equals(sha1($user->email), $hash)) {
            abort(403);
        }

        if (! $user->hasVerifiedEmail()) {
            $user->markEmailAsVerified();
            event(new Verified($user));
        }

        return redirect()->route('dashboard', ['verified' => '1']);
    })->middleware('signed')->name('verification.verify');

    Route::post('logout', [AuthenticatedSessionController::class, 'destroy'])
        ->name('logout');
});
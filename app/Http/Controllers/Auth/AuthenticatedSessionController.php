<?php

namespace App\Http\Controllers\Auth;

use App\Http\Controllers\Controller;
use App\Http\Requests\Auth\LoginRequest;
use App\Models\User;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Illuminate\Validation\ValidationException;
use Inertia\Inertia;
use Inertia\Response;

class AuthenticatedSessionController extends Controller
{
    /**
     * Show the tenant login page.
     */
    public function create(Request $request): Response
    {
        return Inertia::render('auth/login', [
            'status' => $request->session()->get('status'),
            'room' => $request->session()->get('portal_room'),
            'redirecting' => $request->session()->has('url.intended'),
        ]);
    }

    /**
     * Handle tenant login.
     */
    public function store(LoginRequest $request): RedirectResponse
    {
        $request->authenticate();

        if (! Auth::user()->isTenant()) {
            Auth::logout();
            $request->session()->invalidate();
            $request->session()->regenerateToken();

            throw ValidationException::withMessages([
                'username' => 'This portal is for residents only. Staff and administrators sign in at /admin/login.',
            ]);
        }

        $request->session()->regenerate();

        return redirect()->intended(route('dashboard', absolute: false));
    }

    /**
     * Show the admin/staff login page.
     */
    public function createAdmin(Request $request): Response
    {
        return Inertia::render('auth/admin-login', [
            'status' => $request->session()->get('status'),
        ]);
    }

    /**
     * Handle admin/staff login.
     * Admins go to the admin dashboard, staff go to their own portal.
     */
    public function storeAdmin(LoginRequest $request): RedirectResponse
    {
        $request->authenticate();

        $user = Auth::user();

        if (! in_array($user->role, ['admin', 'staff'])) {
            Auth::logout();
            $request->session()->invalidate();
            $request->session()->regenerateToken();

            throw ValidationException::withMessages([
                'username' => 'This portal is for staff and administrators only.',
            ]);
        }

        $request->session()->regenerate();

        return $this->redirectToHome($request, $user);
    }

    /**
     * Destroy an authenticated session.
     */
    public function destroy(Request $request): RedirectResponse
    {
        $role = $request->user()?->role;

        Auth::guard('web')->logout();

        $request->session()->invalidate();
        $request->session()->regenerateToken();

        // Admin and staff go back to their own login page; tenants to the tenant login page.
        return redirect(in_array($role, ['admin', 'staff']) ? '/admin/login' : '/login');
    }

    /**
     * Send the user to their own area. A saved "intended" URL is only honoured
     * when it belongs to that area, so a staff member is never sent to an
     * admin page they cannot open.
     */
    private function redirectToHome(Request $request, User $user): RedirectResponse
    {
        $isStaff = $user->role === 'staff';

        $home = $isStaff
            ? route('staff.tasks', absolute: false)
            : route('admin.dashboard', absolute: false);

        $area = $isStaff ? '/staff' : '/admin';

        $intended = $request->session()->pull('url.intended');
        $path = $intended ? (parse_url($intended, PHP_URL_PATH) ?: '') : '';

        if ($path !== '' && str_starts_with($path, $area)) {
            return redirect($intended);
        }

        return redirect($home);
    }
}
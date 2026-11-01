<?php

namespace App\Http\Middleware;

use Closure;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Log;
use Symfony\Component\HttpFoundation\Response;

/**
 * Guards the staff portal. Self-contained, so it does not depend on the
 * generic `role:` middleware.
 */
class StaffOnly
{
    public function handle(Request $request, Closure $next): Response
    {
        $user = $request->user();

        // TEMPORARY: shows in storage/logs/laravel.log so we can see what happens.
        // Delete this Log::info() line once staff login works.
        Log::info('StaffOnly check', [
            'path' => $request->path(),
            'user_id' => $user?->user_id,
            'role' => $user?->role,
        ]);

        if (! $user) {
            return redirect()->route('admin.login');
        }

        abort_unless($user->role === 'staff', 403, 'This area is for staff only.');

        return $next($request);
    }
}
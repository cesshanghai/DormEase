<?php

use App\Http\Controllers\Admin\AnnouncementController;
use App\Http\Controllers\Admin\DashboardController;
use App\Http\Controllers\Admin\MaintenanceController;
use App\Http\Controllers\Admin\PaymentController;
use App\Http\Controllers\Admin\RoomController;
use App\Http\Controllers\Admin\StaffController;
use App\Http\Controllers\Admin\TenantController;
use App\Http\Controllers\Tenant\SetPasswordController;
use App\Http\Middleware\EnsurePasswordIsSet;
use Illuminate\Support\Facades\Route;
use Inertia\Inertia;

Route::get('/', function () {
    return redirect()->route('login');
})->name('home');

// Admin & Staff
Route::middleware(['auth', 'role:admin,staff'])->prefix('admin')->name('admin.')->group(function () {
    Route::get('/dashboard', [DashboardController::class, 'index'])->name('dashboard');

    Route::resource('rooms', RoomController::class)->parameters(['rooms' => 'room']);

    Route::resource('tenants', TenantController::class)
        ->only(['index', 'store', 'update', 'destroy'])
        ->parameters(['tenants' => 'tenant']);
    Route::post('tenants/{tenant}/reset-password', [TenantController::class, 'resetPassword'])
        ->name('tenants.reset-password');

    Route::get('payments', [PaymentController::class, 'index'])->name('payments');
    Route::post('payments', [PaymentController::class, 'store'])->name('payments.store');
    Route::put('payments/{payment}', [PaymentController::class, 'update'])->name('payments.update');
    Route::post('payments/{payment}/verify', [PaymentController::class, 'verify'])->name('payments.verify');
    Route::post('payments/{payment}/reject', [PaymentController::class, 'reject'])->name('payments.reject');
    Route::post('payments/{payment}/remind', [PaymentController::class, 'remind'])->name('payments.remind');
    Route::delete('payments/{payment}', [PaymentController::class, 'destroy'])->name('payments.destroy');

    Route::get('maintenance', [MaintenanceController::class, 'index'])->name('maintenance');
    Route::post('maintenance', [MaintenanceController::class, 'store'])->name('maintenance.store');
    Route::post('maintenance/{maintenance}/assign', [MaintenanceController::class, 'assign'])->name('maintenance.assign');
    Route::post('maintenance/{maintenance}/resolve', [MaintenanceController::class, 'resolve'])->name('maintenance.resolve');
    Route::delete('maintenance/{maintenance}', [MaintenanceController::class, 'destroy'])->name('maintenance.destroy');

    Route::get('announcements', [AnnouncementController::class, 'index'])->name('announcements');
    Route::post('announcements', [AnnouncementController::class, 'store'])->name('announcements.store');
    Route::put('announcements/{announcement}', [AnnouncementController::class, 'update'])->name('announcements.update');
    Route::delete('announcements/{announcement}', [AnnouncementController::class, 'destroy'])->name('announcements.destroy');
});

// Admin only
Route::middleware(['auth', 'role:admin'])->prefix('admin')->name('admin.')->group(function () {
    Route::resource('staff', StaffController::class)
        ->only(['index', 'store', 'update', 'destroy'])
        ->parameters(['staff' => 'staff']);
    Route::post('staff/{staff}/reset-password', [StaffController::class, 'resetPassword'])
        ->name('staff.reset-password');
});

// Tenant
Route::middleware(['auth', 'role:tenant'])->prefix('tenant')->name('tenant.')->group(function () {
    Route::get('/set-password', [SetPasswordController::class, 'show'])->name('set-password');
    Route::post('/set-password', [SetPasswordController::class, 'update'])->name('set-password.update');

    // Tenants who still have a temporary password can't get past this point
    Route::middleware(EnsurePasswordIsSet::class)->group(function () {
        Route::get('/dashboard', function () {
            return Inertia::render('tenant/dashboard');
        })->name('dashboard');
    });
});

require __DIR__.'/settings.php';
require __DIR__.'/auth.php';
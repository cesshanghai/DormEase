<?php

use App\Http\Controllers\Admin\DashboardController;
use App\Http\Controllers\Admin\RoomController;
use App\Http\Controllers\Admin\StaffController;
use App\Http\Controllers\Admin\TenantController;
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

    Route::inertia('/payments', 'admin/payments')->name('payments');
    Route::inertia('/maintenance', 'admin/maintenance')->name('maintenance');
    Route::inertia('/announcements', 'admin/announcements')->name('announcements');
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
    Route::get('/dashboard', function () {
        return Inertia::render('tenant/dashboard');
    })->name('dashboard');
});

require __DIR__.'/settings.php';
require __DIR__.'/auth.php';
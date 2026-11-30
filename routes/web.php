<?php

use App\Http\Controllers\Admin\ActivityController;
use App\Http\Controllers\Admin\ApplicationController as AdminApplicationController;
use App\Http\Controllers\Admin\AnnouncementController;
use App\Http\Controllers\Admin\DashboardController;
use App\Http\Controllers\Admin\InsightsController;
use App\Http\Controllers\Admin\MaintenanceController;
use App\Http\Controllers\Admin\NotificationController;
use App\Http\Controllers\Admin\PaymentController;
use App\Http\Controllers\Admin\PsgcController;
use App\Http\Controllers\Admin\RoomController;
use App\Http\Controllers\Admin\SettingsController;
use App\Http\Controllers\Admin\StaffController;
use App\Http\Controllers\Admin\TenantController;
use App\Http\Controllers\Auth\AdminPasswordResetController;
use App\Http\Controllers\ApplicationController;
use App\Http\Controllers\FrontDeskChatController; // NEW
use App\Http\Controllers\RoomPortalController;
use App\Http\Controllers\Staff\TaskController as StaffTaskController;
use App\Http\Controllers\Tenant\DashboardController as TenantDashboardController;
use App\Http\Controllers\Tenant\PaymentProofController;
use App\Http\Controllers\Tenant\ReportController;
use App\Http\Controllers\Tenant\SetPasswordController;
use App\Http\Controllers\Tenant\PaymentSignatureController;
use App\Http\Middleware\EnsurePasswordIsSet;
use App\Http\Middleware\StaffOnly;
use Illuminate\Support\Facades\Route;

// The site address itself just sends people to the tenant login (it used to show plain text).
Route::get('/', fn () => redirect('/login'))->name('home');

// Public room portal (opened by scanning the room QR code)
Route::prefix('portal/room')->name('portal.room.')->group(function () {
    Route::get('{id}', [RoomPortalController::class, 'show'])
        ->whereNumber('id')
        ->name('show');

    Route::get('{id}/info', [RoomPortalController::class, 'info'])
        ->whereNumber('id')
        ->name('info');
});

// Public announcements page
Route::get('/portal/announcements', [RoomPortalController::class, 'announcements'])
    ->name('portal.announcements');

// Public tenant application (visitors apply online, no account needed)
Route::get('/portal/apply', [ApplicationController::class, 'create'])
    ->name('portal.apply');

Route::post('/portal/apply', [ApplicationController::class, 'store'])
    ->middleware('throttle:5,10')
    ->name('portal.apply.store');

// Address dropdown lists for the public application form
Route::get('/portal/psgc/provinces', [PsgcController::class, 'provinces'])
    ->middleware('throttle:60,1')
    ->name('portal.psgc.provinces');

Route::get('/portal/psgc/cities', [PsgcController::class, 'cities'])
    ->middleware('throttle:60,1')
    ->name('portal.psgc.cities');

Route::get('/portal/psgc/barangays', [PsgcController::class, 'barangays'])
    ->middleware('throttle:60,1')
    ->name('portal.psgc.barangays');

Route::get('/portal/apply/status', [ApplicationController::class, 'status'])
    ->middleware('throttle:20,1')
    ->name('portal.apply.status');

// Public front desk AI chat (used on the login pages) // NEW
Route::post('/front-desk/chat', FrontDeskChatController::class) // NEW
    ->middleware('throttle:10,1') // NEW
    ->name('front-desk.chat'); // NEW

// Admin (staff now have their own portal, see "Staff portal" below)
Route::middleware(['auth', 'role:admin'])
    ->prefix('admin')
    ->name('admin.')
    ->group(function () {
        Route::get('/dashboard', [DashboardController::class, 'index'])
            ->name('dashboard');

        Route::get('notifications', [NotificationController::class, 'index'])
            ->name('notifications');

        Route::get('activity', [ActivityController::class, 'index'])
            ->name('activity');

        Route::get('insights', [InsightsController::class, 'index'])
            ->name('insights');

        Route::resource('rooms', RoomController::class)
            ->parameters(['rooms' => 'room']);

        Route::resource('tenants', TenantController::class)
            ->only(['index', 'store', 'update', 'destroy'])
            ->parameters(['tenants' => 'tenant']);

        Route::post('tenants/{tenant}/reset-password', [TenantController::class, 'resetPassword'])
            ->name('tenants.reset-password');

        // Tenant applications (from visitors)
        Route::get('applications', [AdminApplicationController::class, 'index'])
            ->name('applications');

        Route::post('applications/walk-in', [AdminApplicationController::class, 'storeWalkIn'])
            ->name('applications.walkin');

        Route::post('applications/{application}/approve', [AdminApplicationController::class, 'approve'])
            ->name('applications.approve');

        Route::post('applications/{application}/reject', [AdminApplicationController::class, 'reject'])
            ->name('applications.reject');

        Route::get('applications/{application}/contract', [AdminApplicationController::class, 'contract'])
            ->name('applications.contract');

        // Philippine address lists
        Route::get('psgc/provinces', [PsgcController::class, 'provinces'])
            ->name('psgc.provinces');

        Route::get('psgc/cities', [PsgcController::class, 'cities'])
            ->name('psgc.cities');

        Route::get('psgc/barangays', [PsgcController::class, 'barangays'])
            ->name('psgc.barangays');

        // Payments
        Route::get('payments', [PaymentController::class, 'index'])
            ->name('payments');

        Route::post('payments/generate', [PaymentController::class, 'generateBilling'])
            ->name('payments.generate');

        Route::post('payments/utilities', [PaymentController::class, 'generateUtility'])
            ->name('payments.utilities');

        Route::post('payments', [PaymentController::class, 'store'])
            ->name('payments.store');

        Route::put('payments/{payment}', [PaymentController::class, 'update'])
            ->name('payments.update');

        Route::post('payments/{payment}/verify', [PaymentController::class, 'verify'])
            ->name('payments.verify');

        Route::post('payments/{payment}/reject', [PaymentController::class, 'reject'])
            ->name('payments.reject');

        Route::post('payments/{payment}/remind', [PaymentController::class, 'remind'])
            ->name('payments.remind');

        Route::delete('payments/{payment}', [PaymentController::class, 'destroy'])
            ->name('payments.destroy');

        // Maintenance
        Route::get('maintenance', [MaintenanceController::class, 'index'])
            ->name('maintenance');

        Route::post('maintenance', [MaintenanceController::class, 'store'])
            ->name('maintenance.store');

        Route::post('maintenance/{maintenance}/assign', [MaintenanceController::class, 'assign'])
            ->name('maintenance.assign');

        Route::post('maintenance/{maintenance}/resolve', [MaintenanceController::class, 'resolve'])
            ->name('maintenance.resolve');

        Route::delete('maintenance/{maintenance}', [MaintenanceController::class, 'destroy'])
            ->name('maintenance.destroy');

        // Announcements management
        Route::get('announcements', [AnnouncementController::class, 'index'])
            ->name('announcements');

        Route::post('announcements', [AnnouncementController::class, 'store'])
            ->name('announcements.store');

        Route::put('announcements/{announcement}', [AnnouncementController::class, 'update'])
            ->name('announcements.update');

        Route::delete('announcements/{announcement}', [AnnouncementController::class, 'destroy'])
            ->name('announcements.destroy');
    });

// Admin only (staff management and settings)
Route::middleware(['auth', 'role:admin'])
    ->prefix('admin')
    ->name('admin.')
    ->group(function () {
        Route::resource('staff', StaffController::class)
            ->only(['index', 'store', 'update', 'destroy'])
            ->parameters(['staff' => 'staff']);

        Route::post('staff/{staff}/reset-password', [StaffController::class, 'resetPassword'])
            ->name('staff.reset-password');

        // Settings: account, password and authorized signature for official receipts
        Route::get('settings', [SettingsController::class, 'index'])
            ->name('settings');

        Route::post('settings/signature', [SettingsController::class, 'updateSignature'])
            ->name('settings.signature.update');

        Route::delete('settings/signature', [SettingsController::class, 'removeSignature'])
            ->name('settings.signature.remove');
    });

// Staff portal (caretakers, maintenance, front desk)
Route::middleware([StaffOnly::class])
    ->prefix('staff')
    ->name('staff.')
    ->group(function () {
        Route::get('/', fn () => redirect()->route('staff.tasks'));

        Route::get('tasks', [StaffTaskController::class, 'index'])
            ->name('tasks');

        Route::post('tasks/{id}/start', [StaffTaskController::class, 'start'])
            ->whereNumber('id')
            ->name('tasks.start');

        Route::post('tasks/{id}/resolve', [StaffTaskController::class, 'resolve'])
            ->whereNumber('id')
            ->name('tasks.resolve');
    });

// Tenant
Route::middleware(['auth', 'role:tenant'])
    ->prefix('tenant')
    ->name('tenant.')
    ->group(function () {
        Route::get('/set-password', [SetPasswordController::class, 'show'])
            ->name('set-password');

        Route::post('/set-password', [SetPasswordController::class, 'update'])
            ->name('set-password.update');

        Route::middleware(EnsurePasswordIsSet::class)->group(function () {
            Route::get('/dashboard', [TenantDashboardController::class, 'index'])
                ->name('dashboard');

            Route::get('/rent', fn () => redirect()->route('tenant.dashboard'))
                ->name('rent');

            Route::get('/report', [ReportController::class, 'create'])
                ->name('report');

            // AI-assisted category suggestion (falls back to keyword rules)
            Route::get('/report/suggest', [ReportController::class, 'suggest'])
                ->middleware('throttle:30,1')
                ->name('report.suggest');

            Route::post('/report', [ReportController::class, 'store'])
                ->name('report.store');

            Route::post('/payments/proof', [PaymentProofController::class, 'store'])
                ->name('payments.proof');

            Route::post('payments/{payment}/sign', PaymentSignatureController::class)
                ->whereNumber('payment');
        });
    });

// Admin forgot password (email reset link)
Route::middleware('guest')->group(function () {
    Route::get('/admin/forgot-password', [AdminPasswordResetController::class, 'create'])
        ->name('admin.password.forgot');

    Route::post('/admin/forgot-password', [AdminPasswordResetController::class, 'store'])
        ->middleware('throttle:5,1')
        ->name('admin.password.email');

    Route::get('/admin/reset-password/{token}', [AdminPasswordResetController::class, 'edit'])
        ->name('admin.password.reset');

    Route::post('/admin/reset-password', [AdminPasswordResetController::class, 'update'])
        ->middleware('throttle:5,1')
        ->name('admin.password.update');
});

require __DIR__.'/settings.php';
require __DIR__.'/auth.php';
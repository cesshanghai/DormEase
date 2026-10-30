<?php

namespace App\Http\Controllers\Admin;

use App\Http\Controllers\Controller;
use App\Models\MaintenanceRequest;
use App\Models\Payment;
use App\Models\Room;
use App\Models\TenantProfile;
use Illuminate\Support\Carbon;
use Inertia\Inertia;
use Inertia\Response;

class DashboardController extends Controller
{
    public function index(): Response
    {
        $totalRooms = Room::count();
        $occupiedRooms = Room::where('status', 'occupied')->count();

        $totalBeds = (int) Room::sum('capacity');
        $occupiedBeds = TenantProfile::where('status', 'active')->whereNotNull('room_id')->count();

        $pendingPayments = Payment::where('status', 'pending');
        $pendingCount = (clone $pendingPayments)->count();
        $pendingAmount = (float) (clone $pendingPayments)->sum('amount');

        $openMaintenance = MaintenanceRequest::whereIn('status', ['pending', 'in_progress'])->count();
        $urgentMaintenance = MaintenanceRequest::where('status', 'pending')->count();

        $activeTenants = TenantProfile::where('status', 'active')->count();

        $startOfMonth = Carbon::now()->startOfMonth();
        $endOfMonth = Carbon::now()->endOfMonth();

        $paidStatuses = ['paid', 'verified'];
        $unpaidStatuses = ['pending'];

        $monthlyPayments = Payment::whereBetween('due_date', [$startOfMonth, $endOfMonth]);

        $billableTarget = (float) (clone $monthlyPayments)->sum('amount');
        $paidTotal = (float) (clone $monthlyPayments)->whereIn('status', $paidStatuses)->sum('amount');
        $lateTotal = (float) (clone $monthlyPayments)->whereIn('status', $unpaidStatuses)->where('due_date', '<', now())->sum('amount');
        $pendingTotal = (float) (clone $monthlyPayments)->whereIn('status', $unpaidStatuses)->where('due_date', '>=', now())->sum('amount');

        return Inertia::render('admin/dashboard', [
            'stats' => [
                'rooms_occupied' => $occupiedRooms,
                'rooms_total' => $totalRooms,
                'beds_occupied' => $occupiedBeds,
                'beds_total' => $totalBeds,
                'pending_payments_count' => $pendingCount,
                'pending_payments_amount' => $pendingAmount,
                'open_maintenance' => $openMaintenance,
                'urgent_maintenance' => $urgentMaintenance,
                'active_tenants' => $activeTenants,
            ],
            'billing' => [
                'target' => $billableTarget,
                'paid' => $paidTotal,
                'pending' => $pendingTotal,
                'late' => $lateTotal,
            ],
        ]);
    }
}
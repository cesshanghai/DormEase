<?php

namespace App\Http\Controllers\Admin;

use App\Http\Controllers\Controller;
use App\Models\Payment;
use App\Models\TenantProfile;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\Storage;
use Inertia\Inertia;
use Inertia\Response;

class PaymentController extends Controller
{
    public function index(Request $request): Response
    {
        $month = $request->input('month', now()->format('Y-m'));
        [$year, $mon] = explode('-', $month);

        $payments = Payment::query()
            ->with(['tenant.user:user_id,full_name,contact_number,username', 'tenant.room:room_id,room_number'])
            ->whereYear('due_date', $year)
            ->whereMonth('due_date', $mon)
            ->when($request->search, function ($query, $search) {
                $query->whereHas('tenant.user', fn ($u) => $u->where('full_name', 'like', "%{$search}%"))
                    ->orWhereHas('tenant.room', fn ($r) => $r->where('room_number', 'like', "%{$search}%"));
            })
            ->when($request->status && $request->status !== 'all', fn ($q) => $q->where('status', $request->status))
            ->orderByDesc('due_date')
            ->paginate(5)
            ->withQueryString();

        $baseQuery = fn () => Payment::whereYear('due_date', $year)->whereMonth('due_date', $mon);

        $totalCollected = (clone $baseQuery())->where('status', 'paid')->sum('amount');
        $pendingVerification = (clone $baseQuery())->where('status', 'pending')->sum('amount');
        $pendingCount = (clone $baseQuery())->where('status', 'pending')->count();
        $overdueAmount = (clone $baseQuery())->where('status', 'overdue')->sum('amount');
        $overdueCount = (clone $baseQuery())->where('status', 'overdue')->count();
        $monthlyTarget = TenantProfile::where('status', 'active')->count() * 7500;

        $tenants = TenantProfile::query()
            ->with(['user:user_id,full_name', 'room:room_id,room_number'])
            ->where('status', 'active')
            ->get()
            ->map(fn ($t) => [
                'tenant_id' => $t->tenant_id,
                'name' => $t->user->full_name,
                'room' => $t->room->room_number ?? '—',
            ]);

        return Inertia::render('admin/payments/index', [
            'payments' => $payments,
            'tenants' => $tenants,
            'filters' => $request->only('search', 'status', 'month'),
            'currentMonth' => $month,
            'summary' => [
                'total_collected' => (float) $totalCollected,
                'monthly_target' => $monthlyTarget,
                'target_pct' => $monthlyTarget > 0 ? min(100, round(($totalCollected / $monthlyTarget) * 100)) : 0,
                'pending_verification' => (float) $pendingVerification,
                'pending_count' => $pendingCount,
                'overdue_amount' => (float) $overdueAmount,
                'overdue_count' => $overdueCount,
            ],
            'status' => $request->session()->get('status'),
        ]);
    }

    public function store(Request $request): RedirectResponse
    {
        $data = $request->validate([
            'tenant_id' => 'required|exists:tenant_profiles,tenant_id',
            'amount' => 'required|numeric|min:0',
            'payment_date' => 'required|date',
            'payment_method' => 'required|string|max:50',
            'receipt' => 'nullable|image|max:5120',
            'notes' => 'nullable|string|max:1000',
        ]);

        $proofPath = null;
        if ($request->hasFile('receipt')) {
            $proofPath = Storage::disk('public')->url($request->file('receipt')->store('receipts', 'public'));
        }

        Payment::create([
            'tenant_id' => $data['tenant_id'],
            'amount' => $data['amount'],
            'due_date' => $data['payment_date'],
            'payment_date' => $data['payment_date'],
            'payment_method' => $data['payment_method'],
            'status' => 'paid',
            'proof_image_url' => $proofPath,
            'notes' => $data['notes'] ?? null,
            'recorded_or_verified_by' => Auth::id(),
        ]);

        return back()->with('status', 'Manual payment recorded.');
    }

    public function update(Request $request, Payment $payment): RedirectResponse
    {
        $data = $request->validate([
            'amount' => 'required|numeric|min:0',
            'payment_date' => 'required|date',
            'payment_method' => 'required|string|max:50',
            'status' => 'required|in:pending,paid,overdue,rejected',
            'notes' => 'nullable|string|max:1000',
        ]);

        $payment->update($data);

        return back()->with('status', 'Payment record updated.');
    }

    public function verify(Payment $payment): RedirectResponse
    {
        $payment->update([
            'status' => 'paid',
            'payment_date' => $payment->payment_date ?? now()->toDateString(),
            'rejection_reason' => null,
            'recorded_or_verified_by' => Auth::id(),
        ]);

        return back()->with('status', 'Payment verified and marked as paid.');
    }

    public function reject(Request $request, Payment $payment): RedirectResponse
    {
        $data = $request->validate([
            'rejection_reason' => 'nullable|string|max:500',
        ]);

        $payment->update([
            'status' => 'rejected',
            'rejection_reason' => $data['rejection_reason'] ?? 'No reason provided.',
            'recorded_or_verified_by' => Auth::id(),
        ]);

        return back()->with('status', 'Payment proof rejected. Resident will be asked to resubmit.');
    }

    public function remind(Payment $payment): RedirectResponse
    {
        // No SMS/notification provider is wired up yet — this is a placeholder.
        Log::info("Payment reminder simulated for payment #{$payment->payment_id}");

        return back()->with('status', 'Reminder sent (simulated — no SMS provider connected yet).');
    }

    public function destroy(Request $request, Payment $payment): RedirectResponse
    {
        $reason = $request->input('reason', 'No reason provided.');

        Log::info("Payment #{$payment->payment_id} deleted by user #".Auth::id().". Reason: {$reason}");

        $payment->delete();

        return back()->with('status', 'Payment record deleted.');
    }
}
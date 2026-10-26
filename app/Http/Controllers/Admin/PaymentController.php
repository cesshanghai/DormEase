<?php

namespace App\Http\Controllers\Admin;

use App\Http\Controllers\Controller;
use App\Models\Payment;
use App\Models\TenantProfile;
use Carbon\Carbon;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\Storage;
use Inertia\Inertia;
use Inertia\Response;

class PaymentController extends Controller
{
    public function index(Request $request): Response
    {
        $month = $request->input('month', now()->format('Y-m'));
        $start = Carbon::createFromFormat('Y-m', $month)->startOfMonth();
        $end = $start->copy()->endOfMonth();
        $today = now()->toDateString();

        // Only two statuses are stored/shown: paid and pending (anything not paid).
        // "Late" is NOT a status: it is simply an unpaid bill whose due date has passed.
        $isLate = fn (Builder $q) => $q->where('status', '!=', 'paid')->whereDate('due_date', '<', $today);

        // Show a record in the month it was due OR the month it was actually paid,
        // so late payments appear in both places.
        $base = Payment::query()->where(function ($q) use ($start, $end) {
            $q->whereBetween('due_date', [$start, $end])
                ->orWhereBetween('payment_date', [$start, $end]);
        });

        // NOTE: load 'tenant' without a column list so address reaches the receipt.
        $list = (clone $base)
            ->with([
                'tenant.user:user_id,full_name,username,contact_number',
                'tenant.room:room_id,room_number',
            ])
            ->when($request->filled('status'), function ($q) use ($request, $isLate) {
                return match ($request->status) {
                    'paid' => $q->where('status', 'paid'),
                    'pending' => $q->where('status', '!=', 'paid'),
                    // Late = unpaid and past due, OR paid after the due date.
                    'late' => $q->where(function ($w) use ($isLate) {
                        $w->where(fn ($u) => $isLate($u))
                            ->orWhere(fn ($p) => $p->where('status', 'paid')->whereColumn('payment_date', '>', 'due_date'));
                    }),
                    default => $q,
                };
            })
            ->when($request->filled('search'), function ($q) use ($request) {
                $term = '%' . $request->search . '%';
                $q->whereHas('tenant', function ($t) use ($term) {
                    $t->whereHas('user', fn ($u) => $u->where('full_name', 'like', $term))
                        ->orWhereHas('room', fn ($r) => $r->where('room_number', 'like', $term));
                });
            })
            ->orderByDesc('due_date')
            ->orderByDesc('payment_id')
            ->paginate(10)
            ->withQueryString();

        // Total collected = every PAID record in the list for this period (same records the table shows),
        // so the card always adds up with the rows below it.
        $paidThisPeriod = (clone $base)->where('status', 'paid');
        $collected = (float) (clone $paidThisPeriod)->sum('amount');
        $paidLateQuery = (clone $paidThisPeriod)->whereColumn('payment_date', '>', 'due_date');
        $paidLate = (clone $paidLateQuery)->count();
        $paidLateAmount = (float) (clone $paidLateQuery)->sum('amount');
        $target = (float) (clone $base)->sum('amount');

        // These two are "right now" numbers, so they ignore the month filter:
        //  - Pending verification: a proof was uploaded and the admin has not decided yet.
        //  - Late accounts: unpaid bills whose due date has already passed (any month).
        $pending = Payment::where('status', 'pending')
            ->whereNotNull('proof_image_url')
            ->where('proof_image_url', '!=', '');
        $late = $isLate(Payment::query());

        return Inertia::render('admin/payments/index', [
            'payments' => $list,
            'tenants' => TenantProfile::with(['user:user_id,full_name', 'room:room_id,room_number'])
                ->get()
                ->map(fn ($t) => [
                    'tenant_id' => $t->tenant_id,
                    'name' => $t->user?->full_name,
                    'room' => $t->room?->room_number ?? '—',
                    'address' => $t->address, // auto-fills the Address field in Record Manual Payment
                ])
                ->values(),
            'filters' => $request->only(['search', 'status', 'month']),
            'currentMonth' => $month,
            'summary' => [
                'total_collected' => $collected,
                'monthly_target' => $target,
                'target_pct' => $target > 0 ? (int) round($collected / $target * 100) : 0,
                'pending_verification' => (float) $pending->sum('amount'),
                'pending_count' => $pending->count(),
                'overdue_amount' => (float) $late->sum('amount'),
                'overdue_count' => (clone $late)->distinct()->count('tenant_id'), // residents, not records
                'paid_late_count' => $paidLate,
                'paid_late_amount' => $paidLateAmount,
            ],
            'status' => session('status'),
        ]);
    }

    public function store(Request $request): RedirectResponse
    {
        $data = $request->validate([
            'tenant_id' => ['required', 'exists:tenant_profiles,tenant_id'],
            'amount' => ['required', 'numeric', 'min:0.01'],
            'due_date' => ['required', 'date'],
            'payment_date' => ['required', 'date'],
            'payment_method' => ['required', 'in:Cash,GCash'],
            'late_fee' => ['nullable', 'numeric', 'min:0'],
            'receipt' => ['nullable', 'image', 'max:5120'],
            'notes' => ['nullable', 'string', 'max:500'],
            'address' => ['nullable', 'string', 'max:255'],
        ]);

        $tenant = TenantProfile::findOrFail($data['tenant_id']);

        // Save the typed address on the tenant so it is auto-filled next time.
        if (! empty($data['address'])) {
            $tenant->update(['address' => $data['address']]);
        }

        $paymentDate = Carbon::parse($data['payment_date']);
        $dueDate = Carbon::parse($data['due_date']);

        // The late fee only applies when the payment really is after the due date.
        $lateFee = $paymentDate->gt($dueDate) ? (float) ($data['late_fee'] ?? 0) : 0;

        $values = [
            'amount' => (float) $data['amount'] + $lateFee, // total collected, fee included
            'late_fee' => $lateFee,
            'payment_date' => $paymentDate->toDateString(),
            'payment_method' => $data['payment_method'],
            'status' => 'paid',
            'notes' => $data['notes'] ?? null,
            'rejection_reason' => null,
        ];

        // The tenant's own signature (saved from their dashboard) is never overwritten here.
        if ($request->hasFile('receipt')) {
            $path = $request->file('receipt')->store('payment-proofs', 'public');
            $values['proof_image_url'] = Storage::disk('public')->url($path);
        }

        // Settle the unpaid bill for the DUE month if there is one, otherwise create a new record.
        $existing = Payment::where('tenant_id', $tenant->tenant_id)
            ->whereBetween('due_date', [$dueDate->copy()->startOfMonth(), $dueDate->copy()->endOfMonth()])
            ->where('status', '!=', 'paid')
            ->first();

        if ($existing) {
            // Keep the bill's original due date so it stays under the right month.
            $existing->update($values);
        } else {
            Payment::create($values + [
                'tenant_id' => $tenant->tenant_id,
                'due_date' => $dueDate->toDateString(),
            ]);
        }

        return back()->with('status', 'Payment recorded and marked as Paid.');
    }

    public function update(Request $request, Payment $payment): RedirectResponse
    {
        // Only Pending or Paid can be chosen. "Late" is worked out from the due date.
        $data = $request->validate([
            'amount' => ['required', 'numeric', 'min:0.01'],
            'payment_date' => ['nullable', 'date'],
            'payment_method' => ['required', 'in:Cash,GCash'],
            'status' => ['required', 'in:pending,paid'],
            'notes' => ['nullable', 'string', 'max:500'],
        ]);

        if ($data['status'] === 'paid') {
            $data['rejection_reason'] = null;
        }

        $payment->update($data);

        return back()->with('status', 'Payment updated.');
    }

    public function destroy(Request $request, Payment $payment): RedirectResponse
    {
        Log::info('Payment deleted', [
            'payment_id' => $payment->payment_id,
            'tenant_id' => $payment->tenant_id,
            'amount' => $payment->amount,
            'reason' => $request->input('reason'),
            'by' => $request->user()?->getKey(),
        ]);

        $diskPath = $this->proofDiskPath($payment->getRawOriginal('proof_image_url'));
        if ($diskPath) {
            Storage::disk('public')->delete($diskPath);
        }

        $payment->delete();

        return back()->with('status', 'Payment record deleted.');
    }

    public function verify(Payment $payment): RedirectResponse
    {
        $payment->update([
            'status' => 'paid',
            'payment_date' => $payment->payment_date ?? now()->toDateString(),
            'rejection_reason' => null,
        ]);

        return back()->with('status', 'Payment verified and marked as Paid.');
    }

    public function reject(Request $request, Payment $payment): RedirectResponse
    {
        $data = $request->validate([
            'rejection_reason' => ['nullable', 'string', 'max:255'],
        ]);

        // Kept as "rejected" in the database so the tenant sees why and can re-upload.
        // The admin screens show it as Pending (with a "days late" note if past the due date).
        $payment->update([
            'status' => 'rejected',
            'rejection_reason' => $data['rejection_reason'] ?? null,
        ]);

        return back()->with('status', 'Payment proof rejected.');
    }

    public function remind(Payment $payment): RedirectResponse
    {
        // Hook your SMS / notification here. For now it is logged.
        Log::info('Payment reminder sent', ['payment_id' => $payment->payment_id, 'tenant_id' => $payment->tenant_id]);

        return back()->with('status', 'Reminder sent.');
    }

    /** Turn a stored path or URL into a path on the public disk. */
    private function proofDiskPath(?string $raw): ?string
    {
        if (! $raw) {
            return null;
        }

        $path = preg_match('#^https?://#i', $raw) ? (parse_url($raw, PHP_URL_PATH) ?: '') : $raw;
        $pos = strpos($path, '/storage/');
        $path = $pos !== false ? substr($path, $pos + strlen('/storage/')) : ltrim($path, '/');

        return $path !== '' ? $path : null;
    }
}
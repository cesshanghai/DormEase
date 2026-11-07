<?php

namespace App\Http\Controllers\Admin;

use App\Http\Controllers\Controller;
use App\Models\Payment;
use App\Models\TenantProfile;
use App\Support\Billing;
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

        $isLate = fn (Builder $q) => $q->where('status', '!=', 'paid')->whereDate('due_date', '<', $today);

        $base = Payment::query()->where(function ($q) use ($start, $end) {
            $q->whereBetween('due_date', [$start, $end])
                ->orWhereBetween('payment_date', [$start, $end]);
        });

        $list = (clone $base)
            ->with([
                'tenant.user:user_id,full_name,username,contact_number',
                'tenant.room:room_id,room_number',
            ])
            ->when($request->filled('status'), function ($q) use ($request, $isLate) {
                return match ($request->status) {
                    'paid' => $q->where('status', 'paid'),
                    'pending' => $q->where('status', '!=', 'paid'),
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

        $paidThisPeriod = (clone $base)->where('status', 'paid');
        $collected = (float) (clone $paidThisPeriod)->sum('amount');
        $paidLateQuery = (clone $paidThisPeriod)->whereColumn('payment_date', '>', 'due_date');
        $paidLate = (clone $paidLateQuery)->count();
        $paidLateAmount = (float) (clone $paidLateQuery)->sum('amount');
        $target = (float) (clone $base)->sum('amount');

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
                    'address' => $t->address,
                ])
                ->values(),
            'unpaid' => $this->unpaidTenants($start, $end),
            'filters' => $request->only(['search', 'status', 'month']),
            'currentMonth' => $month,
            'summary' => [
                'total_collected' => $collected,
                'monthly_target' => $target,
                'target_pct' => $target > 0 ? (int) round($collected / $target * 100) : 0,
                'pending_verification' => (float) $pending->sum('amount'),
                'pending_count' => $pending->count(),
                'overdue_amount' => (float) $late->sum('amount'),
                'overdue_count' => (clone $late)->distinct()->count('tenant_id'),
                'paid_late_count' => $paidLate,
                'paid_late_amount' => $paidLateAmount,
            ],
            // Fixed authorized signature (set in Admin > Settings), shown on every receipt.
            'authorizedSignature' => SettingsController::signature(),
            'status' => session('status'),
        ]);
    }

    /**
     * Tenants who have not paid for the selected month: either no bill exists yet,
     * or their bill is still pending / overdue / rejected.
     *
     * For tenants with no bill yet, the move-in date decides:
     *  - moved in after the 1st of the month -> not listed (their first bill is next month)
     *  - moved in earlier                    -> full rent, due on the 1st
     *
     * The list is always returned as a plain array (->values()->all()) so Inertia
     * sends JSON [] and not an object.
     */
    private function unpaidTenants(Carbon $start, Carbon $end): array
    {
        // Every bill due this month, grouped per tenant.
        $billsByTenant = Payment::whereBetween('due_date', [$start, $end])
            ->orderByDesc('payment_id')
            ->get()
            ->groupBy('tenant_id');

        // The most recent amount each tenant was billed (fallback when no monthlyRent() exists).
        $lastAmount = Payment::select('tenant_id', 'amount')
            ->orderByDesc('due_date')
            ->orderByDesc('payment_id')
            ->get()
            ->unique('tenant_id')
            ->pluck('amount', 'tenant_id');

        return TenantProfile::with(['user:user_id,full_name,contact_number', 'room:room_id,room_number'])
            ->whereIn('status', ['active', 'pending'])
            ->get()
            ->map(function ($t) use ($billsByTenant, $lastAmount, $start, $end) {
                $bills = $billsByTenant->get($t->tenant_id, collect());

                // Already paid for this month, so not on the unpaid list.
                if ($bills->contains('status', 'paid')) {
                    return null;
                }

                $bill = $bills->first(); // newest unpaid bill, or null when no bill exists

                // Move-in date; if it was left blank, use the day the account was created.
                $moveIn = $t->move_in_date ?? $t->created_at;

                // No bill yet and the tenant moved in after the 1st of this month:
                // they pay starting next month, so nothing is due yet.
                if (! $bill && ! Billing::isBillable($moveIn, $start)) {
                    return null;
                }

                if ($bill) {
                    $amount = (string) $bill->amount;
                    $dueDate = Carbon::parse($bill->due_date)->toDateString();
                } else {
                    $rent = (method_exists($t, 'monthlyRent') && $t->monthlyRent() > 0)
                        ? (float) $t->monthlyRent()
                        : (float) $lastAmount->get($t->tenant_id, 0);

                    $amount = (string) round($rent, 2);
                    $dueDate = $start->toDateString();
                }

                return [
                    'tenant_id' => $t->tenant_id,
                    'name' => $t->user?->full_name ?? 'Unknown',
                    'contact_number' => $t->user?->contact_number,
                    'room' => $t->room?->room_number,
                    'amount' => $amount,
                    'due_date' => $dueDate,
                    'payment_id' => $bill?->payment_id,
                    'has_proof' => (bool) ($bill?->proof_image_url),
                ];
            })
            ->filter()
            ->values()
            ->all();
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

        if (! empty($data['address'])) {
            $tenant->update(['address' => $data['address']]);
        }

        $paymentDate = Carbon::parse($data['payment_date']);
        $dueDate = Carbon::parse($data['due_date']);

        $lateFee = $paymentDate->gt($dueDate) ? (float) ($data['late_fee'] ?? 0) : 0;

        $values = [
            'amount' => (float) $data['amount'] + $lateFee,
            'late_fee' => $lateFee,
            'payment_date' => $paymentDate->toDateString(),
            'payment_method' => $data['payment_method'],
            'status' => 'paid',
            'notes' => $data['notes'] ?? null,
            'rejection_reason' => null,
        ];

        if ($request->hasFile('receipt')) {
            $path = $request->file('receipt')->store('payment-proofs', 'public');
            $values['proof_image_url'] = asset('storage/' . $path);
        }

        $existing = Payment::where('tenant_id', $tenant->tenant_id)
            ->whereBetween('due_date', [$dueDate->copy()->startOfMonth(), $dueDate->copy()->endOfMonth()])
            ->where('status', '!=', 'paid')
            ->first();

        if ($existing) {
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

    public function verify(Request $request, Payment $payment): RedirectResponse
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

        $payment->update([
            'status' => 'rejected',
            'rejection_reason' => $data['rejection_reason'] ?? null,
        ]);

        return back()->with('status', 'Payment proof rejected.');
    }

    public function remind(Payment $payment): RedirectResponse
    {
        Log::info('Payment reminder sent', ['payment_id' => $payment->payment_id, 'tenant_id' => $payment->tenant_id]);

        return back()->with('status', 'Reminder sent.');
    }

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
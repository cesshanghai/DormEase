<?php

namespace App\Http\Controllers\Admin;

use App\Http\Controllers\Controller;
use App\Models\Payment;
use App\Models\Room;
use App\Models\TenantProfile;
use App\Support\Billing;
use Carbon\Carbon;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\Storage;
use Inertia\Inertia;
use Illuminate\Validation\ValidationException;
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
            ->when($request->filled('status'), function ($q) use ($request, $isLate, $today) {
                // Same labels as the table rows: Due / Overdue / Awaiting verification / Paid / Paid late.
                $hasProof = fn (Builder $w) => $w->whereNotNull('proof_image_url')->where('proof_image_url', '!=', '');
                $noProof = fn (Builder $w) => $w->where(fn ($n) => $n->whereNull('proof_image_url')->orWhere('proof_image_url', ''));

                return match ($request->status) {
                    'paid' => $q->where('status', 'paid'),
                    'paid_late' => $q->where('status', 'paid')->whereColumn('payment_date', '>', 'due_date'),
                    'awaiting' => $q->where('status', '!=', 'paid')->where($hasProof),
                    'overdue' => $q->where($noProof)->where(fn ($u) => $isLate($u)),
                    'due' => $q->where($noProof)->where('status', '!=', 'paid')->whereDate('due_date', '>=', $today),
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

        // Unpaid bills past their due date grow on their own: send the late fee that applies today.
        // (Nothing is saved; it is worked out from the house rules every time the page loads.)
        $list->getCollection()->transform(function (Payment $p) {
            $p->setAttribute('late_fee_due', $this->accruedLateFee($p));

            return $p;
        });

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

        // Everything unpaid and past due, plus the late fees that have built up on it.
        $overdueBills = (clone $late)->get();
        $overdueFees = (float) $overdueBills->sum(fn (Payment $p) => $this->accruedLateFee($p));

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
            // Unpaid electricity / water bills, used to pre-fill "Record Manual Payment".
            'utilityBills' => Payment::where('type', '!=', 'rent')
                ->where('status', '!=', 'paid')
                ->orderBy('due_date')
                ->orderBy('payment_id')
                ->get()
                ->map(fn ($p) => [
                    'payment_id' => $p->payment_id,
                    'tenant_id' => $p->tenant_id,
                    'type' => $p->type,
                    'description' => $p->description,
                    'amount' => (string) $p->amount,
                    'due_date' => $p->due_date->toDateString(),
                ])
                ->values()
                ->all(),
            // For "Generate Utility Bill": who the bill will be split between.
            'utilityRooms' => Room::withCount(['tenants as residents' => fn ($q) => $q->where('status', 'active')])
                ->orderBy('room_number')
                ->get()
                ->map(fn ($r) => [
                    'room_id' => $r->room_id,
                    'room_number' => $r->room_number,
                    'residents' => (int) $r->residents,
                ])
                ->values()
                ->all(),
            'activeResidents' => TenantProfile::where('status', 'active')->count(),
            'filters' => $request->only(['search', 'status', 'month']),
            'currentMonth' => $month,
            'summary' => [
                'total_collected' => $collected,
                'monthly_target' => $target,
                'target_pct' => $target > 0 ? (int) round($collected / $target * 100) : 0,
                'pending_verification' => (float) $pending->sum('amount'),
                'pending_count' => $pending->count(),
                'overdue_amount' => (float) $overdueBills->sum('amount') + $overdueFees,
                'overdue_fees' => $overdueFees,
                'overdue_count' => $overdueBills->pluck('tenant_id')->unique()->count(),
                'paid_late_count' => $paidLate,
                'paid_late_amount' => $paidLateAmount,
            ],
            // Fixed authorized signature (set in Admin > Settings), shown on every receipt.
            'authorizedSignature' => SettingsController::signature(),
            'status' => session('status'),
        ]);
    }

    /**
     * The late fee that applies to a bill if it were paid today.
     * Paid bills already have their fee saved, and a bill with a proof waiting for verification
     * had its fee saved on the day the proof was uploaded, so neither grows any more.
     */
    private function accruedLateFee(Payment $p): float
    {
        if ($p->status === 'paid' || ! empty($p->proof_image_url)) {
            return 0.0;
        }

        return Billing::lateFee($p->due_date, now()->toDateString(), $p->type ?? 'rent');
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
        $billsByTenant = Payment::where('type', 'rent')
            ->whereBetween('due_date', [$start, $end])
            ->orderByDesc('payment_id')
            ->get()
            ->groupBy('tenant_id');

        // The most recent amount each tenant was billed (fallback when no monthlyRent() exists).
        $lastAmount = Payment::select('tenant_id', 'amount')
            ->where('type', 'rent')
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
                    // Late fee that applies today (grows once the due date and grace period have passed).
                    'late_fee_due' => $bill
                        ? $this->accruedLateFee($bill)
                        : Billing::lateFee($dueDate, now()->toDateString(), 'rent'),
                    'payment_id' => $bill?->payment_id,
                    'has_proof' => (bool) ($bill?->proof_image_url),
                ];
            })
            ->filter()
            ->values()
            ->all();
    }

    /** Create one bill per Active resident for the chosen month. */
    public function generateBilling(Request $request): RedirectResponse
    {
        $data = $request->validate([
            'month' => ['required', 'date_format:Y-m'],
            'due_date' => ['nullable', 'date'],
        ]);

        $start = Carbon::createFromFormat('Y-m-d', $data['month'].'-01')->startOfMonth();
        $end = $start->copy()->endOfMonth();
        $dueDate = Carbon::parse($data['due_date'] ?? $start)->toDateString();

        $created = 0;
        $skipped = 0;

        DB::transaction(function () use ($start, $end, $dueDate, &$created, &$skipped) {
            $residents = TenantProfile::with('room')->where('status', 'active')->get();

            foreach ($residents as $t) {
                // A new tenant is not billed for the month they move in (unless they move in on the 1st).
                // Their first bill is next month's. Same rule the unpaid list uses.
                $movedInLater = ! Billing::isBillable($t->move_in_date ?? $t->created_at, $start);
                $hasBill = Payment::where('tenant_id', $t->tenant_id)
                    ->where('type', 'rent')
                    ->whereBetween('due_date', [$start->toDateString(), $end->toDateString()])
                    ->exists();

                if ($movedInLater || $hasBill || ! $t->room) {
                    $skipped++;
                    continue;
                }

                Payment::create([
                    'tenant_id' => $t->tenant_id,
                    'type' => 'rent',
                    'amount' => $t->room->monthly_rate,
                    'due_date' => $dueDate,
                    'status' => 'pending',
                    'payment_method' => null,
                ]);
                $created++;
            }
        });

        return back()->with('status', "{$created} bills created, {$skipped} skipped.");
    }

    /**
     * Electricity (one submeter per room) is split equally between the Active residents of that room.
     * Water (one bill for the whole building) is split equally between every Active resident.
     * Each resident gets their own bill, due 7 days after the billing date.
     */
    public function generateUtility(Request $request): RedirectResponse
    {
        $data = $request->validate([
            'type' => ['required', 'in:electricity,water'],
            'billing_date' => ['required', 'date'],
            'total_amount' => ['required', 'numeric', 'min:0.01', 'max:9999999'],
            'room_id' => ['required_if:type,electricity', 'nullable', 'exists:rooms,room_id'],
        ]);

        $billing = Carbon::parse($data['billing_date'])->startOfDay();
        $period = $billing->format('F Y');

        if ($data['type'] === 'electricity') {
            $room = Room::findOrFail($data['room_id']);
            $residents = TenantProfile::where('status', 'active')
                ->where('room_id', $room->room_id)
                ->orderBy('tenant_id')
                ->get();
            $description = "Electricity - {$room->room_number} - {$period}";
        } else {
            $residents = TenantProfile::where('status', 'active')->orderBy('tenant_id')->get();
            $description = "Water - {$period}";
        }

        if ($residents->isEmpty()) {
            throw ValidationException::withMessages([
                'total_amount' => 'There are no Active residents to split this bill with.',
            ]);
        }

        $alreadyBilled = Payment::where('type', $data['type'])
            ->where('description', $description)
            ->whereIn('tenant_id', $residents->pluck('tenant_id'))
            ->exists();

        if ($alreadyBilled) {
            throw ValidationException::withMessages([
                'billing_date' => "{$description} was already generated.",
            ]);
        }

        $count = $residents->count();
        $total = round((float) $data['total_amount'], 2);
        $share = floor($total / $count * 100) / 100;
        $remainder = round($total - $share * $count, 2); // leftover centavos go to the first resident
        $dueDate = $billing->copy()->addDays(7)->toDateString();

        DB::transaction(function () use ($residents, $data, $description, $share, $remainder, $dueDate) {
            foreach ($residents as $i => $t) {
                Payment::create([
                    'tenant_id' => $t->tenant_id,
                    'type' => $data['type'],
                    'description' => $description,
                    'amount' => round($share + ($i === 0 ? $remainder : 0), 2),
                    'due_date' => $dueDate,
                    'status' => 'pending',
                    'payment_method' => null,
                ]);
            }
        });

        return back()->with(
            'status',
            "{$description}: ₱" . number_format($total, 2) . " split between {$count} resident" . ($count > 1 ? 's' : '')
                . " (₱" . number_format($share, 2) . " each). Due " . Carbon::parse($dueDate)->format('M d, Y') . '.'
        );
    }

    public function store(Request $request): RedirectResponse
    {
        $data = $request->validate([
            'tenant_id' => ['required', 'exists:tenant_profiles,tenant_id'],
            'amount' => ['required', 'numeric', 'min:0.01'],
            'due_date' => ['required', 'date'],
            'payment_date' => ['required', 'date'],
            'payment_method' => ['required', 'in:Cash,GCash'],
            'type' => ['nullable', 'in:rent,electricity,water'],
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

        // Penalty comes from the house rules automatically: the admin no longer types it.
        // "amount" is the bill amount only; the late fee is added here.
        $type = $data['type'] ?? 'rent';
        $lateFee = Billing::lateFee($dueDate, $paymentDate, $type);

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

        // Never creates a new row: the payment is applied to the resident's oldest unpaid bill.
        $bill = Payment::where('tenant_id', $tenant->tenant_id)
            ->where('type', $type)
            ->where('status', '!=', 'paid')
            ->orderBy('due_date')
            ->orderBy('payment_id')
            ->first();

        if (! $bill) {
            throw ValidationException::withMessages([
                'tenant_id' => $type === 'rent'
                    ? 'This resident has no unpaid bill. Generate the billing first.'
                    : 'This resident has no unpaid ' . $type . ' bill. Use "Generate Utility Bill" first.',
            ]);
        }

        $bill->update($values + ['recorded_or_verified_by' => $request->user()->getKey()]);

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

    /**
     * Approve a tenant's proof. The late fee saved at upload time is added to the amount here,
     * so the receipt and the collected total match what the tenant actually paid.
     */
    public function verify(Request $request, Payment $payment): RedirectResponse
    {
        if ($payment->status === 'paid') {
            return back()->with('status', 'This bill is already paid.');
        }

        $payment->update([
            'status' => 'paid',
            'amount' => (float) $payment->amount + (float) $payment->late_fee,
            'payment_date' => $payment->payment_date ?? now()->toDateString(),
            'rejection_reason' => null,
            'recorded_or_verified_by' => $request->user()->getKey(),
        ]);

        return back()->with('status', 'Payment verified and marked as Paid.');
    }

    public function reject(Request $request, Payment $payment): RedirectResponse
    {
        $data = $request->validate([
            'rejection_reason' => ['required', 'string', 'max:255'],
        ]);

        // Back to "Due": proof removed, status stays pending, so the resident can upload again.
        $diskPath = $this->proofDiskPath($payment->getRawOriginal('proof_image_url'));
        if ($diskPath) {
            Storage::disk('public')->delete($diskPath);
        }

        $payment->update([
            'status' => 'pending',
            'proof_image_url' => null,
            'payment_method' => null,
            'rejection_reason' => $data['rejection_reason'],
            // Reset so the fee is worked out again from the next upload date.
            'late_fee' => 0,
        ]);

        return back()->with('status', 'Payment proof rejected. The bill is back to Due.');
    }

    public function remind(Request $request, Payment $payment): RedirectResponse
    {
        if ($payment->status === 'paid') {
            return back()->with('status', 'This bill is already paid.');
        }

        $data = $request->validate([
            'message' => ['nullable', 'string', 'max:500'],
        ]);

        // The reminder says what is owed today, including any late fee that has built up.
        $fee = $this->accruedLateFee($payment);
        $total = (float) $payment->amount + $fee;

        // Saved on the bill so it shows up in the tenant's notification bell.
        $payment->update([
            'reminder_message' => $data['message'] ?? 'Reminder: your '.match ($payment->type) {
                'electricity' => 'electricity bill',
                'water' => 'water bill',
                default => 'rent',
            }.' of ₱'.number_format($total, 2)
                .($fee > 0 ? ' (including a ₱'.number_format($fee, 2).' late fee)' : '')
                .' is due '.Carbon::parse($payment->due_date)->format('M d, Y').'.',
            'reminder_sent_at' => now(),
        ]);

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
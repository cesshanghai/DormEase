<?php

namespace App\Http\Controllers\Tenant;

use App\Http\Controllers\Controller;
use App\Models\Payment;
use App\Support\Billing;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;
use Illuminate\Validation\Rule;
use Illuminate\Validation\ValidationException;

class PaymentProofController extends Controller
{
    public function store(Request $request): RedirectResponse
    {
        // "additional" = the tenant already has a paid bill and is paying a balance / extra amount.
        $additional = $request->boolean('additional');

        $data = $request->validate([
            'proof'      => 'required|image|max:10240',
            'signature'  => 'required|string|starts_with:data:image/png;base64,',
            'address'    => 'nullable|string|max:255',
            'additional' => 'nullable',
            'amount'     => [Rule::requiredIf($additional), 'nullable', 'numeric', 'min:1', 'max:1000000'],
        ]);

        $profile = Auth::user()->tenantProfile;

        if (! $profile) {
            throw ValidationException::withMessages([
                'proof' => 'No tenant profile found. Please contact the front desk.',
            ]);
        }

        $monthStart = now()->startOfMonth();

        $payment = DB::transaction(function () use ($profile, $additional, $data, $monthStart) {
            // Balance / additional payment: always a NEW pending payment for the amount the tenant enters.
            // Due today (not the 1st), so it is not flagged late the moment it is created.
            if ($additional) {
                return Payment::create([
                    'tenant_id'      => $profile->tenant_id,
                    'amount'         => $data['amount'],
                    'due_date'       => now()->toDateString(),
                    'payment_method' => 'GCash',
                    'status'         => 'pending',
                    'notes'          => 'Balance / additional payment from tenant',
                ]);
            }

            // 1. Latest unpaid bill, if the tenant has one.
            $payment = Payment::where('tenant_id', $profile->tenant_id)
                ->whereIn('status', ['pending', 'overdue', 'rejected'])
                ->orderByDesc('due_date')
                ->lockForUpdate()
                ->first();

            if ($payment) {
                return $payment;
            }

            // The tenant's current billing period: this month, or next month for a new tenant.
            $dueDate     = Billing::dueDate($profile->move_in_date);
            $periodStart = $dueDate->copy()->startOfMonth();

            // 2. Already paid for this period: nothing left to pay (use "Pay Balance" for extra payments).
            $paidThisMonth = Payment::where('tenant_id', $profile->tenant_id)
                ->where('status', 'paid')
                ->whereBetween('due_date', [$periodStart->toDateString(), $periodStart->copy()->endOfMonth()->toDateString()])
                ->exists();

            if ($paidThisMonth) {
                return null;
            }

            // 3. Never billed for this period: create the bill now so proof can be attached.
            //    A new tenant's first bill is the full rent, due on the 1st of next month.
            return Payment::create([
                'tenant_id'      => $profile->tenant_id,
                'amount'         => $this->rentFor($profile),
                'due_date'       => $dueDate->toDateString(),
                'payment_method' => 'GCash',
                'status'         => 'pending',
            ]);
        });

        if (! $payment) {
            throw ValidationException::withMessages([
                'proof' => 'Your rent for this month is already paid. Use "Pay Balance" if you still owe an amount.',
            ]);
        }

        $url = Storage::disk('public')->url($request->file('proof')->store('receipts', 'public'));

        $payment->update([
            'amount'           => $data['amount'] ?? $payment->amount,
            'proof_image_url'  => $url,
            'tenant_signature' => $data['signature'],
            'status'           => 'pending',
            'rejection_reason' => null,
        ]);

        // The official receipt reads the address from the tenant profile.
        if (! empty($data['address'])) {
            $profile->update(['address' => $data['address']]);
        }

        return back()->with('status', 'Proof submitted. The front desk will verify your payment.');
    }

    /**
     * Full monthly rent for a tenant. Uses the model's monthlyRent() if you add it
     * (room price, bed price, etc.), otherwise falls back to their last bill.
     *
     * NOTE: a brand-new tenant has no last bill, so the fallback gives 0.
     * Add monthlyRent() to the TenantProfile model (see below).
     */
    private function rentFor($profile): float
    {
        if (method_exists($profile, 'monthlyRent') && $profile->monthlyRent() > 0) {
            return (float) $profile->monthlyRent();
        }

        return (float) (Payment::where('tenant_id', $profile->tenant_id)->latest('due_date')->value('amount') ?? 0);
    }
}

/*
 * ---------------------------------------------------------------------
 * Add this to app/Models/Tenant.php (adjust "price" to your column name):
 *
 *     public function monthlyRent(): float
 *     {
 *         return (float) ($this->room->price ?? 0);
 *     }
 * ---------------------------------------------------------------------
 */
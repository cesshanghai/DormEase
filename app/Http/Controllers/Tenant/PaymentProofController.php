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
use Illuminate\Validation\ValidationException;

class PaymentProofController extends Controller
{
    /**
     * Attach a proof of payment to one of the resident's existing bills (rent, electricity or water).
     * Never creates a payment row: a bill must already exist (see Admin\PaymentController@generateBilling
     * and @generateUtility).
     *
     * - With payment_id: that exact bill (must belong to the resident, be unpaid and have no proof yet).
     * - Without payment_id: the oldest open RENT bill.
     *
     * The late fee is worked out on the day the proof is uploaded (not the day the admin verifies it),
     * so the tenant is not penalized for the admin's delay.
     */
    public function store(Request $request): RedirectResponse
    {
        $data = $request->validate([
            'proof'      => 'required|image|max:10240',
            'signature'  => 'required|string|starts_with:data:image/png;base64,',
            'address'    => 'nullable|string|max:255',
            'payment_id' => 'nullable|integer',
        ]);

        $profile = Auth::user()->tenantProfile;

        if (! $profile) {
            throw ValidationException::withMessages([
                'proof' => 'No tenant profile found. Please contact the front desk.',
            ]);
        }

        DB::transaction(function () use ($profile, $request, $data) {
            // Every unpaid bill of this resident, oldest first (Due, Overdue or Awaiting verification).
            $unpaid = Payment::where('tenant_id', $profile->tenant_id)
                ->where('status', '!=', 'paid')
                ->orderBy('due_date')
                ->orderBy('payment_id')
                ->lockForUpdate()
                ->get();

            if (! empty($data['payment_id'])) {
                // A specific bill (rent, electricity or water) picked by the resident.
                $bill = $unpaid->firstWhere('payment_id', (int) $data['payment_id']);

                if (! $bill) {
                    throw ValidationException::withMessages([
                        'proof' => 'Hindi na available ang bill na ito (bayad na o hindi sa iyo). I-refresh ang page.',
                    ]);
                }

                if ($bill->proof_image_url) {
                    throw ValidationException::withMessages([
                        'proof' => 'May naipadala ka nang proof para sa bill na ito. Hintayin ang verification ng admin.',
                    ]);
                }
            } else {
                // Default: the oldest open rent bill.
                $rent = $unpaid->filter(fn (Payment $p) => ($p->type ?? 'rent') === 'rent');

                if ($rent->isEmpty()) {
                    throw ValidationException::withMessages(['proof' => 'Walang kailangang bayaran ngayon.']);
                }

                // Open bill = unpaid and no proof yet. A rejected proof was cleared, so it is open again.
                $bill = $rent->first(fn (Payment $p) => ! $p->proof_image_url);

                if (! $bill) {
                    throw ValidationException::withMessages([
                        'proof' => 'May naipadala ka nang proof. Hintayin ang verification ng admin.',
                    ]);
                }
            }

           $path = $request->file('proof')->store('receipts', 'public');
           $url = asset('storage/'.$path);

            $bill->update([
                'proof_image_url'  => $url,
                'payment_method'   => 'GCash',
                'tenant_signature' => $data['signature'],
                'status'           => 'pending',
                'rejection_reason' => null,
                // Saved now; added to "amount" when the admin verifies the proof.
                'late_fee'         => Billing::lateFee($bill->due_date, now()->toDateString(), $bill->type ?? 'rent'),
            ]);
        });

        // The official receipt reads the address from the tenant profile.
        if (! empty($data['address'])) {
            $profile->update(['address' => $data['address']]);
        }

        return back()->with('status', 'Proof submitted. The front desk will verify your payment.');
    }
}
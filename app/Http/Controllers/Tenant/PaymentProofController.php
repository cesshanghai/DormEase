<?php

namespace App\Http\Controllers\Tenant;

use App\Http\Controllers\Controller;
use App\Models\Payment;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;
use Illuminate\Validation\ValidationException;

class PaymentProofController extends Controller
{
    /**
     * Attach a proof of payment to the resident's existing bill.
     * Never creates a payment row: a bill must already exist (see Admin\PaymentController@generateBilling).
     */
    public function store(Request $request): RedirectResponse
    {
        $data = $request->validate([
            'proof'     => 'required|image|max:10240',
            'signature' => 'required|string|starts_with:data:image/png;base64,',
            'address'   => 'nullable|string|max:255',
        ]);

        $profile = Auth::user()->tenantProfile;

        if (! $profile) {
            throw ValidationException::withMessages([
                'proof' => 'No tenant profile found. Please contact the front desk.',
            ]);
        }

        DB::transaction(function () use ($profile, $request, $data) {
            // Every unpaid bill, oldest first (Due, Overdue or Awaiting verification).
            $unpaid = Payment::where('tenant_id', $profile->tenant_id)
                ->where('type', 'rent')
                ->where('status', '!=', 'paid')
                ->orderBy('due_date')
                ->orderBy('payment_id')
                ->lockForUpdate()
                ->get();

            if ($unpaid->isEmpty()) {
                throw ValidationException::withMessages(['proof' => 'Walang kailangang bayaran ngayon.']);
            }

            // Open bill = unpaid and no proof yet. A rejected proof was cleared, so it is open again.
            $bill = $unpaid->first(fn (Payment $p) => ! $p->proof_image_url);

            if (! $bill) {
                throw ValidationException::withMessages([
                    'proof' => 'May naipadala ka nang proof. Hintayin ang verification ng admin.',
                ]);
            }

            $url = Storage::disk('public')->url($request->file('proof')->store('receipts', 'public'));

            $bill->update([
                'proof_image_url'  => $url,
                'payment_method'   => 'GCash',
                'tenant_signature' => $data['signature'],
                'status'           => 'pending',
                'rejection_reason' => null,
            ]);
        });

        // The official receipt reads the address from the tenant profile.
        if (! empty($data['address'])) {
            $profile->update(['address' => $data['address']]);
        }

        return back()->with('status', 'Proof submitted. The front desk will verify your payment.');
    }
}
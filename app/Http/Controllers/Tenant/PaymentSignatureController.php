<?php

namespace App\Http\Controllers\Tenant;

use App\Http\Controllers\Controller;
use App\Models\Payment;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;

class PaymentSignatureController extends Controller
{
    public function __invoke(Request $request, int $payment): RedirectResponse
    {
        $profile = Auth::user()->tenantProfile;

        abort_unless($profile, 403);

        $data = $request->validate([
            'signature' => ['required', 'string', 'max:700000', 'regex:/^data:image\/png;base64,/'],
            'address' => ['nullable', 'string', 'max:255'],
        ]);

        // Only the tenant's own payment can be signed.
        $record = Payment::where('payment_id', $payment)
            ->where('tenant_id', $profile->tenant_id)
            ->firstOrFail();

        $record->update(['tenant_signature' => $data['signature']]);

        // Saved on the tenant profile so the admin receipt shows it too.
        if (! empty($data['address'])) {
            $profile->update(['address' => $data['address']]);
        }

        return back()->with('status', 'Signature saved.');
    }
}
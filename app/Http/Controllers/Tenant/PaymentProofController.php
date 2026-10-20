<?php

namespace App\Http\Controllers\Tenant;

use App\Http\Controllers\Controller;
use App\Models\Payment;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\Storage;
use Illuminate\Validation\ValidationException;

class PaymentProofController extends Controller
{
    public function store(Request $request): RedirectResponse
    {
        $request->validate([
            'proof' => 'required|image|max:10240',
        ]);

        $profile = Auth::user()->tenantProfile;

        $payment = $profile
            ? Payment::where('tenant_id', $profile->tenant_id)
                ->whereIn('status', ['pending', 'overdue', 'rejected'])
                ->orderByDesc('due_date')
                ->first()
            : null;

        if (! $payment) {
            throw ValidationException::withMessages([
                'proof' => 'No unpaid bill found. Please contact the front desk.',
            ]);
        }

        $url = Storage::disk('public')->url($request->file('proof')->store('receipts', 'public'));

        $payment->update([
            'proof_image_url' => $url,
            'status' => 'pending',
            'rejection_reason' => null,
        ]);

        return back()->with('status', 'Proof submitted. The front desk will verify your payment.');
    }
}
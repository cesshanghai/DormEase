<?php

namespace App\Http\Controllers\Tenant;

use App\Http\Controllers\Admin\SettingsController;
use App\Http\Controllers\Controller;
use App\Models\Announcement;
use App\Models\Payment;
use App\Models\TenantProfile;
use Illuminate\Http\Request;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\Auth;
use Inertia\Inertia;
use Inertia\Response;

class DashboardController extends Controller
{
    public function index(Request $request): Response
    {
        $profile = Auth::user()->tenantProfile?->load('room');

        $room = null;
        $rent = null;
        $payment = null;
        $paymentData = null;
        $payments = [];
        $utilities = [];
        $canUpload = false;

        if ($profile && $profile->room) {
            $room = [
                'number' => $profile->room->room_number,
                'bed' => $profile->bed_number ? 'Bed '.$profile->bed_number : 'Bed',
                'occupied' => TenantProfile::where('room_id', $profile->room_id)
                    ->whereIn('status', ['active', 'pending'])->count(),
                'capacity' => $profile->room->capacity,
            ];
        }

        if ($profile) {
            /** @var \Illuminate\Database\Eloquent\Collection<int, Payment> $history */
            $history = Payment::where('tenant_id', $profile->tenant_id)
                ->where('type', 'rent')
                ->orderByDesc('due_date')
                ->orderByDesc('payment_id')
                ->limit(24)
                ->get();

            // The bill the resident must act on: oldest unpaid one. Falls back to the latest row (e.g. Paid).
            $openBill = Payment::where('tenant_id', $profile->tenant_id)
                ->where('type', 'rent')
                ->where('status', '!=', 'paid')
                ->orderBy('due_date')
                ->orderBy('payment_id')
                ->first();

            // Electricity and water bills (shown in their own card; paid at the front desk).
            $utilities = Payment::where('tenant_id', $profile->tenant_id)
                ->where('type', '!=', 'rent')
                ->orderByDesc('due_date')
                ->orderByDesc('payment_id')
                ->limit(12)
                ->get()
                ->map(fn (Payment $p) => [
                    'payment_id' => $p->payment_id,
                    'type' => $p->type,
                    'description' => $p->description,
                    'amount' => (float) $p->amount,
                    'late_fee' => (float) ($p->late_fee ?? 0),
                    'status' => $p->status,
                    'due_date' => $p->due_date->toDateString(),
                    'payment_date' => $p->payment_date?->toDateString(),
                ])
                ->all();

            $payment = $openBill ?? $history->first();
            $canUpload = $openBill && ! $openBill->proof_image_url;

            if ($payment) {
                $rent = [
                    'amount' => (float) $payment->amount,
                    'status' => match ($payment->status) {
                        'paid' => 'paid',
                        'pending' => $payment->proof_image_url ? 'review' : 'pending',
                        default => 'pending',
                    },
                ];

                $paymentData = $this->mapPayment($payment);
            }

            $payments = $history->map(fn (Payment $p) => $this->mapPayment($p))->all(); // FIXED
        }

        return Inertia::render('tenant/dashboard', [
            'room' => $room,
            'rent' => $rent,
            'payment' => $paymentData,
            'payments' => $payments,
            'utilities' => $utilities,
            'canUpload' => (bool) $canUpload,
            'address' => $profile?->address,
            'announcements' => $this->announcements(),
            // Fixed authorized signature (set by the admin in Settings), shown on the receipt.
            'authorizedSignature' => SettingsController::signature(),
            'status' => $request->session()->get('status'),
        ]);
    }

    /**
     * Shape a Payment row for the tenant dashboard.
     */
    private function mapPayment(Payment $payment): array
    {
        return [
            'payment_id' => $payment->payment_id,
            'amount' => $payment->amount,
            'status' => $payment->status,
            'payment_method' => $payment->payment_method,
            'due_date' => $payment->due_date,
            'payment_date' => $payment->payment_date,
            'proof_image_url' => $this->publicPath($payment->proof_image_url),
            'tenant_signature' => $payment->tenant_signature,
            'rejection_reason' => $payment->rejection_reason,
            'reminder_message' => $payment->reminder_message,
            'reminder_sent_at' => $payment->reminder_sent_at,
        ];
    }

    /**
     * Latest announcements, newest first.
     * Table columns: announcement_id, title, message, posted_by, posted_at.
     */
    private function announcements(): array
    {
        return Announcement::query()
            ->forTenants()
            ->orderByDesc('posted_at')
            ->take(5)
            ->get()
            ->map(fn ($a) => [
                'id' => $a->announcement_id,
                'title' => $a->title,
                'body' => $a->message,
                'date' => $a->posted_at
                    ? Carbon::parse($a->posted_at)->format('M d, Y')
                    : '',
            ])
            ->all();
    }

    /**
     * Turn whatever is stored (a path, or a full URL with the wrong host)
     * into a host-independent path like /storage/payment-proofs/x.jpg
     */
    private function publicPath(?string $value): ?string
    {
        if (! $value) {
            return null;
        }

        if (preg_match('#^https?://#i', $value)) {
            $value = parse_url($value, PHP_URL_PATH) ?: '';
        }

        $value = '/'.ltrim($value, '/');

        return str_starts_with($value, '/storage/') ? $value : '/storage'.$value;
    }
}
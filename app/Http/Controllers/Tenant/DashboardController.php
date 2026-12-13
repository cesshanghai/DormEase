<?php

namespace App\Http\Controllers\Tenant;

use App\Http\Controllers\Admin\SettingsController;
use App\Http\Controllers\Controller;
use App\Models\Announcement;
use App\Models\MaintenanceRequest;
use App\Models\Payment;
use App\Models\TenantProfile;
use App\Support\Billing;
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
                ->orderByDesc('due_date')
                ->orderByDesc('payment_id')
                ->limit(24)
                ->get();

            // The RENT bill the resident must act on: oldest unpaid one. Falls back to the latest rent row (e.g. Paid).
            // Electricity / water bills are not rent: they are shown in the history and paid at the front desk,
            // so they must never become the "Rent Status" card or the Upload Proof target
            // (Tenant\PaymentProofController only accepts rent).
            $openBill = Payment::where('tenant_id', $profile->tenant_id)
                ->where('type', 'rent')
                ->where('status', '!=', 'paid')
                ->orderBy('due_date')
                ->orderBy('payment_id')
                ->first();

            $payment = $openBill ?? $history->first(fn (Payment $p) => ($p->type ?? 'rent') === 'rent');
            $canUpload = $openBill && ! $openBill->proof_image_url;

            if ($payment) {
                $paymentData = $this->mapPayment($payment);

                $rent = [
                    'amount' => (float) $paymentData['total_due'],
                    'status' => match ($payment->status) {
                        'paid' => 'paid',
                        'pending' => $payment->proof_image_url ? 'review' : 'pending',
                        default => 'pending',
                    },
                ];
            }

            $payments = $history->map(fn (Payment $p) => $this->mapPayment($p))->all();
        }

        return Inertia::render('tenant/dashboard', [
            'room' => $room,
            'rent' => $rent,
            'payment' => $paymentData,
            'payments' => $payments,
            'canUpload' => (bool) $canUpload,
            'address' => $profile?->address,
            'announcements' => $this->announcements(),
            'maintenanceUpdates' => $this->maintenanceUpdates($profile?->tenant_id),
            // Fixed authorized signature (set by the admin in Settings), shown on the receipt.
            'authorizedSignature' => SettingsController::signature(),
            'status' => $request->session()->get('status'),
        ]);
    }

    /**
     * Tenant's own repair reports that staff already picked up or finished.
     * Used for the notification bell: open "in_progress" tickets, plus anything
     * resolved in the last 14 days.
     */
    private function maintenanceUpdates(?int $tenantId): array
    {
        if (! $tenantId) {
            return [];
        }

        return MaintenanceRequest::with('assignee:user_id,full_name')
            ->where('tenant_id', $tenantId)
            ->where(function ($q) {
                $q->where('status', 'in_progress')
                    ->orWhere(fn ($r) => $r->where('status', 'resolved')->where('resolved_at', '>=', now()->subDays(14)));
            })
            ->orderByDesc('request_id')
            ->limit(10)
            ->get()
            ->map(fn (MaintenanceRequest $r) => [
                'request_id' => $r->request_id,
                'ticket' => '#'.str_pad((string) $r->request_id, 4, '0', STR_PAD_LEFT),
                'category' => $r->category,
                'status' => $r->status,
                'assigned_to' => $r->assignee?->full_name,
                'created_at' => $r->created_at?->toIso8601String(),
                'resolved_at' => $r->resolved_at?->toIso8601String(),
            ])
            ->all();
    }

    /**
     * Shape a Payment row for the tenant dashboard.
     *
     * Late fee shown to the tenant (same rule as the admin page, via App\Support\Billing):
     *  - paid bill ........ 0 (the fee is already inside "amount")
     *  - proof submitted .. the fee saved when the proof was uploaded
     *  - otherwise ........ the fee that applies if the bill were paid today
     */
    private function mapPayment(Payment $payment): array
    {
        $type = $payment->type ?? 'rent';
        $today = now()->toDateString();
        $unpaid = $payment->status !== 'paid';
        $hasProof = ! empty($payment->proof_image_url);

        $fee = ! $unpaid
            ? 0.0
            : ($hasProof ? (float) $payment->late_fee : Billing::lateFee($payment->due_date, $today, $type));

        $next = ($unpaid && ! $hasProof)
            ? Billing::nextLateFeeStep($payment->due_date, $today, $type)
            : null;

        return [
            'payment_id' => $payment->payment_id,
            'type' => $type,
            'description' => $payment->description,
            'amount' => $payment->amount,
            'late_fee_due' => $fee,
            'total_due' => (float) $payment->amount + $fee,
            'next_fee' => $next,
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
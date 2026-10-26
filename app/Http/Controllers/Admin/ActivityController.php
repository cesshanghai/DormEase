<?php

namespace App\Http\Controllers\Admin;

use App\Http\Controllers\Controller;
use App\Models\Payment;
use App\Models\TenantProfile;
use Carbon\Carbon;
use Illuminate\Http\JsonResponse;
use Illuminate\Support\Facades\Schema;
use Illuminate\Support\Str;

/**
 * Feed for "Recent Operational Activity" on the admin dashboard.
 * Built from live payments, maintenance requests and room assignments (nothing is stored).
 */
class ActivityController extends Controller
{
    public function index(): JsonResponse
    {
        $items = collect();
        $with = ['tenant.user:user_id,full_name', 'tenant.room:room_id,room_number'];

        // Verified / recorded payments
        Payment::with($with)->where('status', 'paid')->latest('payment_id')->limit(6)->get()
            ->each(function ($p) use ($items) {
                $name = $p->tenant?->user?->full_name ?? 'a resident';
                $room = $p->tenant?->room?->room_number ?? '—';
                $lateFee = (float) ($p->late_fee ?? 0);

                $items->push([
                    'id' => "paid-{$p->payment_id}",
                    'type' => 'payment',
                    'title' => "Payment Verified: Room {$room} ({$name})",
                    'body' => "{$p->payment_method} payment of ₱" . number_format((float) $p->amount, 2) . ' recorded'
                        . ($lateFee > 0 ? ' (incl. ₱' . number_format($lateFee, 2) . ' late fee)' : '') . '.',
                    'badge' => "{$p->payment_method} Settled",
                    'time' => $this->time($p->updated_at ?? $p->created_at ?? $p->payment_date),
                ]);
            });

        // Proofs waiting for review
        Payment::with($with)->where('status', 'pending')->whereNotNull('proof_image_url')
            ->latest('payment_id')->limit(4)->get()
            ->each(function ($p) use ($items) {
                $name = $p->tenant?->user?->full_name ?? 'a resident';
                $room = $p->tenant?->room?->room_number ?? '—';

                $items->push([
                    'id' => "proof-{$p->payment_id}",
                    'type' => 'proof',
                    'title' => "Payment Proof Submitted: Room {$room} ({$name})",
                    'body' => '₱' . number_format((float) $p->amount, 2) . ' is waiting for verification.',
                    'badge' => 'Needs Review',
                    'time' => $this->time($p->updated_at ?? $p->created_at ?? $p->due_date),
                ]);
            });

        // Maintenance requests. The model name is not known here, so the usual names are
        // tried and this block is skipped safely if none exists.
        $model = collect(['App\\Models\\MaintenanceRequest', 'App\\Models\\Maintenance'])
            ->first(fn ($class) => class_exists($class));

        if ($model) {
            $instance = new $model;
            $table = $instance->getTable();
            $titleColumn = collect(['title', 'subject', 'issue', 'category', 'description'])
                ->first(fn ($col) => Schema::hasColumn($table, $col));
            $hasPriority = Schema::hasColumn($table, 'priority');

            $model::orderByDesc($instance->getKeyName())->limit(6)->get()
                ->each(function ($m) use ($items, $titleColumn, $hasPriority) {
                    $status = Str::lower((string) ($m->status ?? ''));
                    $urgent = $hasPriority && in_array(Str::lower((string) $m->priority), ['urgent', 'high'], true);

                    $title = match (true) {
                        Str::contains($status, ['resolved', 'complete', 'closed', 'done']) => 'Maintenance Resolved',
                        Str::contains($status, ['progress', 'assigned']) => 'Maintenance In Progress',
                        default => 'New Maintenance Request',
                    };

                    $items->push([
                        'id' => 'maintenance-' . $m->getKey() . '-' . Str::slug($status),
                        'type' => 'maintenance',
                        'title' => $title,
                        'body' => $titleColumn ? Str::limit((string) $m->{$titleColumn}, 90) : 'Open Maintenance for details.',
                        'badge' => $urgent ? 'Urgent Repair' : Str::headline($status ?: 'pending'),
                        'time' => $this->time($m->updated_at ?? $m->created_at),
                    ]);
                });
        }

        // Room assignments
        TenantProfile::with(['user:user_id,full_name', 'room:room_id,room_number'])
            ->whereNotNull('room_id')->latest('tenant_id')->limit(5)->get()
            ->each(function ($t) use ($items) {
                $name = $t->user?->full_name ?? 'A resident';
                $room = $t->room?->room_number ?? '—';
                $bed = $t->bed_number ? " (Bed {$t->bed_number})" : '';

                $items->push([
                    'id' => "checkin-{$t->tenant_id}",
                    'type' => 'checkin',
                    'title' => 'Room Assignment Completed',
                    'body' => "{$name} assigned to Room {$room}{$bed}.",
                    'badge' => 'Check-in',
                    'time' => $this->time($t->created_at ?? $t->move_in_date),
                ]);
            });

        return response()->json(
            $items->sortByDesc(fn ($i) => $i['time'] ?? '')->values()->take(10)->all()
        );
    }

    private function time($value): ?string
    {
        return $value ? Carbon::parse($value)->toIso8601String() : null;
    }
}
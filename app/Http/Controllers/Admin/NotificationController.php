<?php

namespace App\Http\Controllers\Admin;

use App\Http\Controllers\Controller;
use App\Models\Payment;
use App\Models\TenantApplication;
use Carbon\Carbon;
use Illuminate\Http\JsonResponse;
use Illuminate\Support\Facades\Schema;
use Illuminate\Support\Str;

/**
 * Builds the admin notification list from live data (nothing is stored).
 * The browser remembers which items were read.
 */
class NotificationController extends Controller
{
    public function index(): JsonResponse
    {
        $items = collect();
        $with = ['tenant.user:user_id,full_name', 'tenant.room:room_id,room_number'];

        // Payments waiting for verification
        Payment::with($with)->where('status', 'pending')->latest('payment_id')->limit(10)->get()
            ->each(function ($p) use ($items) {
                $name = $p->tenant?->user?->full_name ?? 'a tenant';
                $room = $p->tenant?->room?->room_number ?? '—';

                $items->push([
                    'id' => "payment-pending-{$p->payment_id}",
                    'type' => 'payment',
                    'title' => ($p->proof_image_url ? 'Payment proof from ' : 'Pending payment from ') . $name,
                    'body' => '₱' . number_format((float) $p->amount, 2) . " · Room {$room} · awaiting verification",
                    'href' => '/admin/payments?status=pending&month=' . Carbon::parse($p->due_date)->format('Y-m'),
                    'time' => optional($p->created_at)->toIso8601String() ?? Carbon::parse($p->due_date)->toIso8601String(),
                ]);
            });

        // New tenant applications waiting for a decision
        TenantApplication::with('room:room_id,room_number')->where('status', 'pending')
            ->latest('application_id')->limit(10)->get()
            ->each(function ($a) use ($items) {
                $room = $a->room?->room_number;

                $items->push([
                    'id' => "application-{$a->application_id}",
                    'type' => 'application',
                    'title' => 'New tenant application: ' . $a->full_name,
                    'body' => ($room ? "Wants {$room} · " : '') . "Ref {$a->reference} · awaiting approval",
                    'href' => '/admin/applications?status=pending',
                    'time' => optional($a->created_at)->toIso8601String(),
                ]);
            });

        // Overdue rent
        Payment::with($with)->where('status', 'overdue')->latest('payment_id')->limit(10)->get()
            ->each(function ($p) use ($items) {
                $name = $p->tenant?->user?->full_name ?? 'a tenant';
                $room = $p->tenant?->room?->room_number ?? '—';
                $due = Carbon::parse($p->due_date);

                $items->push([
                    'id' => "payment-overdue-{$p->payment_id}",
                    'type' => 'overdue',
                    'title' => "Overdue rent: {$name}",
                    'body' => '₱' . number_format((float) $p->amount, 2) . " · Room {$room} · due " . $due->format('M d, Y'),
                    'href' => '/admin/payments?status=overdue&month=' . $due->format('Y-m'),
                    'time' => optional($p->created_at)->toIso8601String() ?? $due->toIso8601String(),
                ]);
            });

        // New maintenance requests. The model name is not known here, so this block
        // tries the usual names and is skipped safely if none exists.
        $model = collect(['App\\Models\\MaintenanceRequest', 'App\\Models\\Maintenance'])
            ->first(fn ($class) => class_exists($class));

        if ($model) {
            $instance = new $model;
            $table = $instance->getTable();
            $titleColumn = collect(['title', 'subject', 'issue', 'category', 'description'])
                ->first(fn ($col) => Schema::hasColumn($table, $col));

            $model::where('status', 'pending')
                ->orderByDesc($instance->getKeyName())
                ->limit(10)
                ->get()
                ->each(function ($m) use ($items, $titleColumn) {
                    $items->push([
                        'id' => 'maintenance-' . $m->getKey(),
                        'type' => 'maintenance',
                        'title' => 'New maintenance request',
                        'body' => $titleColumn ? Str::limit((string) $m->{$titleColumn}, 70) : 'Open Maintenance for details',
                        'href' => '/admin/maintenance',
                        'time' => optional($m->created_at)->toIso8601String(),
                    ]);
                });
        }

        return response()->json(
            $items->sortByDesc('time')->values()->take(20)->all()
        );
    }
}
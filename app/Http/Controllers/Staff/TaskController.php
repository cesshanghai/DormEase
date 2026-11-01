<?php

namespace App\Http\Controllers\Staff;

use App\Http\Controllers\Controller;
use App\Models\MaintenanceRequest; // <- change if your model has a different name
use Illuminate\Http\Request;
use Inertia\Inertia;

class TaskController extends Controller
{
    /** My Tasks: only tickets assigned to the logged-in staff member. */
    public function index(Request $request)
    {
        $user = $request->user();

        $tickets = MaintenanceRequest::with(['room', 'tenant.user'])
            ->where('assigned_to', $user->user_id)
            ->where(function ($q) {
                // open tickets, plus anything finished in the last 7 days
                $q->whereIn('status', ['pending', 'in_progress'])
                    ->orWhere(fn ($r) => $r->where('status', 'resolved')->where('resolved_at', '>=', now()->subDays(7)));
            })
            ->orderByRaw("CASE WHEN priority = 'urgent' THEN 0 ELSE 1 END")
            ->orderByDesc('created_at')
            ->get()
            ->map(fn ($t) => [
                'request_id' => $t->request_id,
                'category' => $t->category,
                'priority' => $t->priority,
                'description' => $t->description,
                'photo_url' => $t->photo_url,
                'status' => $t->status,
                'created_at' => $t->created_at,
                'resolved_at' => $t->resolved_at,
                'room_number' => $t->room?->room_number,
                'reporter' => $t->tenant?->user?->full_name ?? $t->reported_by ?? 'Staff observation',
            ]);

        return Inertia::render('staff/tasks', [
            'staff' => [
                'name' => $user->full_name,
                'position' => $user->position,
            ],
            'tickets' => $tickets,
            'status' => session('status'),
        ]);
    }

    /** Pending -> In progress. */
    public function start(Request $request, int $id)
    {
        $ticket = $this->mine($request, $id);

        if ($ticket->status === 'pending') {
            $ticket->update(['status' => 'in_progress']);
        }

        return back()->with('status', 'Work started.');
    }

    /** Any open ticket -> Resolved. */
    public function resolve(Request $request, int $id)
    {
        $ticket = $this->mine($request, $id);

        if ($ticket->status !== 'resolved') {
            $ticket->update(['status' => 'resolved', 'resolved_at' => now()]);
        }

        return back()->with('status', 'Ticket marked as resolved.');
    }

    /** A staff member can only touch tickets assigned to them. */
    private function mine(Request $request, int $id): MaintenanceRequest
    {
        $ticket = MaintenanceRequest::where('request_id', $id)->firstOrFail();

        abort_unless($ticket->assigned_to === $request->user()->user_id, 403, 'This ticket is not assigned to you.');

        return $ticket;
    }
}

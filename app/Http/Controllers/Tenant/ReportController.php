<?php

namespace App\Http\Controllers\Tenant;

use App\Http\Controllers\Controller;
use App\Models\MaintenanceRequest;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\Storage;
use Inertia\Inertia;
use Inertia\Response;

class ReportController extends Controller
{
    private const CATEGORIES = ['Plumbing', 'Electrical', 'Furniture', 'Cleaning'];

    public function create(Request $request): Response
    {
        $profile = Auth::user()->tenantProfile?->load('room:room_id,room_number');

        return Inertia::render('tenant/report', [
            'room' => $profile?->room?->room_number,
            'categories' => self::CATEGORIES,
            'submitted' => $request->session()->get('submitted'),
        ]);
    }

    public function store(Request $request): RedirectResponse
    {
        $profile = Auth::user()->tenantProfile?->load('room:room_id,room_number');

        abort_if(! $profile || ! $profile->room_id, 422, 'You are not assigned to a room yet.');

        $data = $request->validate([
            'photo' => 'required|image|max:10240',
            'category' => 'required|in:'.implode(',', self::CATEGORIES),
            'description' => 'nullable|string|max:300',
        ]);

        $url = Storage::disk('public')->url($request->file('photo')->store('maintenance', 'public'));

        $ticket = MaintenanceRequest::create([
            'tenant_id' => $profile->tenant_id,
            'room_id' => $profile->room_id,
            'category' => $data['category'],
            'priority' => 'routine',
            'description' => filled($data['description'] ?? null) ? $data['description'] : 'No description provided.',
            'photo_url' => $url,
            'status' => 'pending',
        ]);

        return redirect()->route('tenant.report')->with('submitted', [
            'room' => $profile->room->room_number,
            'category' => $data['category'],
            'ticket' => '#'.str_pad((string) $ticket->request_id, 4, '0', STR_PAD_LEFT),
            'status' => 'New',
        ]);
    }
}
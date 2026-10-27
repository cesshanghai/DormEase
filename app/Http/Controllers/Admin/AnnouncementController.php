<?php

namespace App\Http\Controllers\Admin;

use App\Http\Controllers\Controller;
use App\Models\Announcement;
use App\Models\TenantProfile;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Inertia\Inertia;
use Inertia\Response;

class AnnouncementController extends Controller
{
    public function index(Request $request): Response
    {
        $announcements = Announcement::with('poster:user_id,full_name')
            ->orderByDesc('posted_at')
            ->get();

        return Inertia::render('admin/announcements/index', [
            'announcements' => $announcements,
            'tenantCount' => TenantProfile::where('status', 'active')->count(),
            'postedToday' => $announcements->filter(fn ($a) => $a->posted_at->isToday())->count(),
            'status' => $request->session()->get('status'),
        ]);
    }

    public function store(Request $request): RedirectResponse
    {
        Announcement::create([
            ...$this->validated($request),
            'posted_by' => $request->user()->getKey(),
            'posted_at' => now(),
        ]);

        return back()->with('status', 'Announcement posted.');
    }

    public function update(Request $request, Announcement $announcement): RedirectResponse
    {
        $announcement->update($this->validated($request));

        return back()->with('status', 'Announcement updated.');
    }

    public function destroy(Announcement $announcement): RedirectResponse
    {
        $announcement->delete();

        return back()->with('status', 'Announcement deleted.');
    }

    private function validated(Request $request): array
    {
        return $request->validate([
            'title' => 'required|string|max:255',
            'message' => 'required|string|max:5000',
            'audience' => 'required|in:public,tenants,guests',
        ]);
    }
}
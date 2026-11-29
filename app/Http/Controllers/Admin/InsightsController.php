<?php

namespace App\Http\Controllers\Admin;

use App\Http\Controllers\Controller;
use App\Models\MaintenanceRequest;
use App\Models\Payment;
use App\Models\Room;
use App\Models\TenantApplication;
use App\Models\TenantProfile;
use Illuminate\Http\JsonResponse;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;

/**
 * "AI Insights" card on the admin dashboard.
 * Builds a small anonymised snapshot of the dorm (room numbers only, no names or contact details)
 * and asks the same AI provider used by the front desk chat for short, plain-language insights.
 */
class InsightsController extends Controller
{
    public function index(): JsonResponse
    {
        // Cache for 10 minutes so every dashboard refresh doesn't cost an AI call.
        // Add ?refresh=1 (the card's refresh button) to bypass it.
        if (request()->boolean('refresh')) {
            Cache::forget('admin.insights');
        }

        $result = Cache::remember('admin.insights', now()->addMinutes(10), fn () => $this->generate());

        if ($result === null) {
            Cache::forget('admin.insights');

            return response()->json(['insights' => [], 'error' => true], 502);
        }

        return response()->json(['insights' => $result, 'error' => false]);
    }

    private function snapshot(): array
    {
        $today = Carbon::today();

        $overdue = Payment::with('tenant.room:room_id,room_number')
            ->whereIn('status', ['pending', 'overdue', 'rejected'])
            ->where('due_date', '<', $today)
            ->where(fn ($q) => $q->whereNull('proof_image_url')->orWhere('proof_image_url', ''))
            ->get()
            ->map(fn ($p) => [
                'room' => $p->tenant?->room?->room_number ?? 'unknown',
                'bill' => $p->type ?? 'rent', // rent, electricity or water
                'amount_php' => (float) $p->amount,
                'days_overdue' => $p->due_date->diffInDays($today),
            ])->values()->all();

        $awaiting = Payment::whereIn('status', ['pending', 'overdue', 'rejected'])
            ->whereNotNull('proof_image_url')->where('proof_image_url', '!=', '')
            ->count();

        return [
            'date' => $today->toDateString(),
            'rooms_total' => Room::count(),
            'rooms_occupied' => Room::where('status', 'occupied')->count(),
            'beds_total' => (int) Room::sum('capacity'),
            'beds_occupied' => TenantProfile::where('status', 'active')->whereNotNull('room_id')->count(),
            'overdue_payments' => $overdue,
            'payments_awaiting_verification' => $awaiting,
            'new_tenant_applications_waiting' => TenantApplication::where('status', 'pending')->count(),
            'approved_tenants_waiting_for_contract_signing' => TenantProfile::where('status', 'pending')->count(),
            'maintenance_pending' => MaintenanceRequest::where('status', 'pending')->count(),
            'maintenance_in_progress' => MaintenanceRequest::where('status', 'in_progress')->count(),
        ];
    }

    private function generate(): ?array
    {
        $system = <<<TXT
You are the DormEase assistant for the dormitory administrator. You receive a JSON snapshot of the dorm.
Write 2 to 4 short insights that help the admin decide what to do today.

Rules:
- Use ONLY the numbers in the snapshot. Never invent names, amounts, rooms or dates.
- Mention rooms by room number only.
- Each insight is one sentence, maximum 25 words, in simple English.
- Rent bills are due on the 1st with a grace period through the 5th, so rent only 1 to 4 days overdue has no penalty yet. Say "just past due" for it, not "late".
- A bill can be rent, electricity or water; say which one when it matters.
- Put the most urgent item first (overdue payments, then payments awaiting verification, then new tenant applications waiting for approval, then approved tenants waiting to sign the contract, then maintenance, then occupancy).
- If everything looks fine, say so in one positive insight.
- Answer with JSON only, in this exact shape:
  {"insights":[{"tone":"warning|info|good","text":"..."}]}
TXT;

        try {
            $url = rtrim((string) config('services.ai.url'), '/') . '/' . config('services.ai.model') . ':generateContent';

            $response = Http::withHeaders(['x-goog-api-key' => config('services.ai.key')])
                ->timeout(30)
                ->post($url, [
                    'systemInstruction' => ['parts' => [['text' => $system]]],
                    'contents' => [[
                        'role' => 'user',
                        'parts' => [['text' => json_encode($this->snapshot())]],
                    ]],
                    'generationConfig' => [
                        'maxOutputTokens' => 2048, // headroom: some Gemini models spend tokens on "thinking" before answering
                        'responseMimeType' => 'application/json',
                    ],
                ]);

            $raw = $response->json('candidates.0.content.parts.0.text');

            if ($response->failed() || ! $raw) {
                Log::warning('Admin insights: AI request failed', [
                    'status' => $response->status(),
                    'finish_reason' => $response->json('candidates.0.finishReason'),
                    'error' => $response->json('error.message') ?? mb_substr($response->body(), 0, 300),
                ]);

                return null;
            }

            $decoded = json_decode(trim(preg_replace('/^```(?:json)?|```$/m', '', $raw)), true);
            $items = collect($decoded['insights'] ?? [])
                ->filter(fn ($i) => is_array($i) && ! empty($i['text']))
                ->map(fn ($i) => [
                    'tone' => in_array($i['tone'] ?? '', ['warning', 'info', 'good'], true) ? $i['tone'] : 'info',
                    'text' => mb_substr((string) $i['text'], 0, 220),
                ])
                ->take(4)->values()->all();

            if (! $items) {
                Log::warning('Admin insights: could not parse AI reply', ['raw' => mb_substr($raw, 0, 300)]);
            }

            return $items ?: null;
        } catch (\Throwable $e) {
            Log::warning('Admin insights: exception', ['message' => $e->getMessage()]);

            return null;
        }
    }
}
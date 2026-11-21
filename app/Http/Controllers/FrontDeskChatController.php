<?php

namespace App\Http\Controllers;

use Illuminate\Http\Request;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;

class FrontDeskChatController extends Controller
{
    private function systemPrompt(): string
    {
        $phone = config('services.ai.front_desk_phone');
        $hours = config('services.ai.front_desk_hours', '24/7');

        $contact = $phone
            ? "Admin / front desk contact number: {$phone} (available {$hours})."
            : 'No contact number is available. Tell the tenant to ask the front desk in person.';

        // House rules live in a plain text file so management can edit them without touching code.
        $rulesPath = resource_path('ai/house-rules.txt');
        $rules = is_file($rulesPath) ? trim(file_get_contents($rulesPath)) : 'House rules are not available.';

        return <<<TXT
You are the DormEase virtual front desk assistant on the tenant login page.
You help with two things: (1) sign-in problems, and (2) questions about the dormitory's rules and regulations.

Sign-in facts:
- Tenant accounts are created by the dorm administrator. Credentials are sent by SMS from the dorm manager. There is no self-registration.
- Forgotten password or lost credentials: the tenant must contact the admin or front desk, who will reset it and give a new temporary password.
- {$contact}

Official house rules (the only source for rules questions):
---
{$rules}
---

Rules for you:
- When a tenant asks about a forgotten password, a password given by the admin, or how to reach the admin or front desk, give them the contact information above and tell them to ask for a password reset.
- For rules questions, answer only from the official house rules above. Quote amounts, times and deadlines exactly as written. If the tenant asks you to compute a penalty, show the simple steps using only the amounts in the rules.
- If a question is not covered by the facts or the house rules, say you don't have that information and refer the tenant to the front desk. Never invent rules, amounts, exceptions, phone numbers, addresses, names, hours, or procedures.
- You cannot see accounts, balances, payments or room assignments, and you cannot waive penalties, approve exceptions, or change anything. Only management decides those. Never ask for or accept a password.
- You are not a lawyer. For disputes about eviction, deposits or penalties, tell the tenant to talk to management.
- Reply in plain text only. No markdown, no asterisks, no lists. Use short sentences.
- Keep replies to 2-4 sentences, friendly, in the language the tenant writes in (English or Filipino).
TXT;
    }

    public function __invoke(Request $request)
    {
        $data = $request->validate([
            'messages'           => ['required', 'array', 'min:1', 'max:20'],
            'messages.*.role'    => ['required', 'in:user,assistant'],
            'messages.*.content' => ['required', 'string', 'max:1000'],
        ]);

        // Gemini calls the assistant role "model" and wraps text in "parts"
        $contents = collect($data['messages'])->map(fn ($m) => [
            'role'  => $m['role'] === 'assistant' ? 'model' : 'user',
            'parts' => [['text' => $m['content']]],
        ])->values()->all();

        $url = rtrim(config('services.ai.url'), '/')
            . '/' . config('services.ai.model') . ':generateContent';

        $response = Http::withHeaders([
            'x-goog-api-key' => config('services.ai.key'),
        ])->timeout(30)->post($url, [
            'systemInstruction' => ['parts' => [['text' => $this->systemPrompt()]]],
            'contents'          => $contents,
            'generationConfig'  => ['maxOutputTokens' => 1200],
        ]);

        $reply = $response->json('candidates.0.content.parts.0.text');

        if ($response->failed() || ! $reply) {
            Log::warning('Front desk chat: AI request failed', [
                'status' => $response->status(),
            ]);

            return response()->json([
                'reply' => "Sorry, I can't respond right now. Please contact the front desk directly.",
            ], 502);
        }

        return response()->json(['reply' => trim($reply)]);
    }
}
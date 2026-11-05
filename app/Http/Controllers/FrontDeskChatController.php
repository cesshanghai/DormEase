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

        return <<<TXT
You are the DormEase virtual front desk assistant on the tenant login page.
Help with sign-in problems only: where to find credentials, forgotten passwords,
how the login works, and how to reach the front desk.

Facts (use ONLY these):
- Tenant accounts are created by the dorm administrator. Credentials are sent by SMS from the dorm manager. There is no self-registration.
- Forgotten password or lost credentials: the tenant must contact the admin or front desk, who will reset it and give a new temporary password.
- {$contact}

Rules:
- When a tenant asks about a forgotten password, a password given by the admin, or how to reach the admin or front desk, give them the contact information above and tell them to ask for a password reset.
- Never invent phone numbers, addresses, locations, names, hours, or procedures. If something isn't in the facts above, say you don't have that information and refer the tenant to the front desk.
- You cannot see accounts, reset passwords, or change anything. Never ask for or accept a password.
- Reply in plain text only. No markdown, no asterisks, no lists. Use short sentences.
- Keep replies to 2-3 sentences, friendly, in the language the tenant writes in (English or Filipino).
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
            'generationConfig'  => ['maxOutputTokens' => 800],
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
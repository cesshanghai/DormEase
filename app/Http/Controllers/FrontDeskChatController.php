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
- Tenant accounts are only created after the dorm administrator approves an application. There is no instant self-registration, and login details are never sent by SMS.
- New tenants can also apply in person (walk-in): the front desk fills in the same form for them and they sign the contract the same day.
- Walk-in applicants get their username and temporary password from the front desk right after they are approved. It is also emailed only if they gave an email address, so they should not wait for an email. If they lost the details, they should ask the front desk, who can reset the password.
- New tenants apply online: scan the QR code in the room (or open the room page) and tap "Apply as Tenant", fill in the Tenant Information Sheet and submit. They get a reference number.
- Applicants can check their result on the "Check application status" page with their reference number and the mobile number they applied with.
- When the application is approved, the username and a temporary password are emailed to the email address given in the application. The status page then says they can proceed to the dormitory to sign the contract (bring a valid ID). They must set their own password the first time they log in.
- If an online applicant's email did not arrive, they should check the spam folder, then contact the front desk. Always make clear which case applies: online applicants get an email, walk-in applicants get their details from the front desk.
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
            // Headroom: some Gemini models spend tokens on "thinking" before they answer.
            'generationConfig'  => ['maxOutputTokens' => 2048],
        ]);

        // Join every text part (the answer can be split into more than one part).
        $reply = collect($response->json('candidates.0.content.parts', []))
            ->pluck('text')
            ->filter()
            ->implode('');

        if ($response->failed() || trim($reply) === '') {
            // The real reason goes to storage/logs/laravel.log (search for "Front desk chat").
            Log::warning('Front desk chat: AI request failed', [
                'status' => $response->status(),
                'error' => $response->json('error.message') ?? mb_substr($response->body(), 0, 300),
                'finish_reason' => $response->json('candidates.0.finishReason'),
                'block_reason' => $response->json('promptFeedback.blockReason'),
                'model' => config('services.ai.model'),
            ]);

            $phone = config('services.ai.front_desk_phone');

            return response()->json([
                'reply' => "Sorry, I can't respond right now."
                    . ($phone ? " Please call or text the front desk at {$phone}." : ' Please contact the front desk directly.'),
            ], 502);
        }

        return response()->json(['reply' => trim($reply)]);
    }
}
import { Bot, LoaderCircle, Send, X } from 'lucide-react';
import { FormEvent, useEffect, useRef, useState } from 'react';

interface Message {
    role: 'user' | 'assistant';
    content: string;
}

const GREETING =
    "Hi! I'm the DormEase front desk assistant. Having trouble signing in? Tell me what's happening.";

// Tap-to-send starters, shown until the first message.
const SUGGESTIONS = ["I forgot my password", "I can't log in", "I'm a new tenant, how do I get an account?"];

function csrfToken(): string {
    const match = document.cookie.match(/XSRF-TOKEN=([^;]+)/);
    return match ? decodeURIComponent(match[1]) : '';
}

export default function FrontDeskChat({
    open,
    onClose,
}: {
    open: boolean;
    onClose: () => void;
}) {
    const [messages, setMessages] = useState<Message[]>([]);
    const [input, setInput] = useState('');
    const [loading, setLoading] = useState(false);
    const bottomRef = useRef<HTMLDivElement>(null);

    useEffect(() => {
        bottomRef.current?.scrollIntoView({ behavior: 'smooth' });
    }, [messages, loading]);

    if (!open) return null;

    const sendText = async (raw: string) => {
        const text = raw.trim();
        if (!text || loading) return;

        const next: Message[] = [...messages, { role: 'user', content: text }];
        setMessages(next);
        setInput('');
        setLoading(true);

        try {
            const res = await fetch(route('front-desk.chat'), {
                method: 'POST',
                headers: {
                    'Content-Type': 'application/json',
                    Accept: 'application/json',
                    'X-XSRF-TOKEN': csrfToken(),
                },
                body: JSON.stringify({ messages: next }),
            });
            const json = await res.json().catch(() => ({}));

            // No "reply" means the server itself failed before reaching the AI; say why.
            let reply: string = json.reply;
            if (!reply) {
                if (res.status === 429) reply = 'You are sending messages too quickly. Please wait a minute and try again.';
                else if (res.status === 419) reply = 'This page expired. Please refresh the page and try again.';
                else reply = `Something went wrong (error ${res.status}). Please contact the front desk.`;
            }

            setMessages([...next, { role: 'assistant', content: reply }]);
        } catch {
            setMessages([
                ...next,
                {
                    role: 'assistant',
                    content: "I couldn't connect. Please contact the front desk directly.",
                },
            ]);
        } finally {
            setLoading(false);
        }
    };

    const send = (e: FormEvent) => {
        e.preventDefault();
        sendText(input);
    };

    const bubbleAssistant =
        'max-w-[85%] rounded-2xl rounded-bl-sm border border-neutral-200 bg-white px-3.5 py-2.5 text-[15px] leading-relaxed text-neutral-800 shadow-sm';

    return (
        <>
            {/* Dim the page behind the chat on desktop */}
            <div className="fixed inset-0 z-40 hidden bg-black/30 md:block" onClick={onClose} />

            {/* Full screen on phones, floating card on desktop */}
            <div className="fixed inset-0 z-50 flex flex-col bg-white text-neutral-900 md:inset-auto md:bottom-6 md:right-6 md:h-[34rem] md:w-96 md:overflow-hidden md:rounded-2xl md:border md:border-neutral-200 md:shadow-2xl">
                {/* Header */}
                <div
                    className="flex items-center justify-between px-4 pb-3 text-white"
                    style={{
                        paddingTop: 'max(0.75rem, env(safe-area-inset-top))',
                        background: 'linear-gradient(90deg, #b3395a 0%, #862846 100%)',
                    }}
                >
                    <div className="flex items-center gap-3">
                        <div className="flex h-9 w-9 items-center justify-center rounded-full bg-white/20">
                            <Bot className="h-5 w-5" />
                        </div>
                        <div>
                            <p className="text-sm font-semibold">Front Desk Assistant</p>
                            <p className="text-[11px] text-white/75">Replies are AI-generated</p>
                        </div>
                    </div>
                    <button onClick={onClose} aria-label="Close chat" className="rounded-full p-2 hover:bg-white/15">
                        <X className="h-5 w-5" />
                    </button>
                </div>

                {/* Messages */}
                <div className="flex-1 space-y-3 overflow-y-auto bg-neutral-100 p-4">
                    <div className={bubbleAssistant}>{GREETING}</div>

                    {messages.length === 0 && (
                        <div className="flex flex-wrap gap-2 pt-1">
                            {SUGGESTIONS.map((s) => (
                                <button
                                    key={s}
                                    type="button"
                                    onClick={() => sendText(s)}
                                    className="rounded-full border border-[#9d234d]/40 bg-white px-3.5 py-2 text-left text-sm text-[#862846] active:bg-rose-50"
                                >
                                    {s}
                                </button>
                            ))}
                        </div>
                    )}

                    {messages.map((m, i) => (
                        <div
                            key={i}
                            className={
                                m.role === 'user'
                                    ? 'ml-auto max-w-[85%] rounded-2xl rounded-br-sm bg-[#9d234d] px-3.5 py-2.5 text-[15px] leading-relaxed text-white'
                                    : bubbleAssistant
                            }
                        >
                            {m.content}
                        </div>
                    ))}

                    {loading && (
                        <div className={`${bubbleAssistant} flex items-center gap-2 text-neutral-500`}>
                            <LoaderCircle className="h-4 w-4 animate-spin" />
                            Typing...
                        </div>
                    )}
                    <div ref={bottomRef} />
                </div>

                {/* Input */}
                <form
                    onSubmit={send}
                    className="flex items-center gap-2 border-t border-neutral-200 bg-white p-3"
                    style={{ paddingBottom: 'max(0.75rem, env(safe-area-inset-bottom))' }}
                >
                    <input
                        value={input}
                        onChange={(e) => setInput(e.target.value)}
                        maxLength={1000}
                        placeholder="Type your question..."
                        className="h-11 flex-1 rounded-full border border-neutral-300 bg-white px-4 text-base text-neutral-900 placeholder:text-neutral-400 focus:border-[#9d234d] focus:outline-none"
                    />
                    <button
                        type="submit"
                        disabled={loading || !input.trim()}
                        aria-label="Send"
                        className="flex h-11 w-11 shrink-0 items-center justify-center rounded-full bg-[#9d234d] text-white disabled:opacity-40"
                    >
                        <Send className="h-4 w-4" />
                    </button>
                </form>
            </div>
        </>
    );
}
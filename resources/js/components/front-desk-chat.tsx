import { LoaderCircle, Send, X } from 'lucide-react';
import { FormEvent, useEffect, useRef, useState } from 'react';

interface Message {
    role: 'user' | 'assistant';
    content: string;
}

const GREETING =
    "Hi! I'm the DormEase front desk assistant. Having trouble signing in? Tell me what's happening.";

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

    const send = async (e: FormEvent) => {
        e.preventDefault();
        const text = input.trim();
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
            const json = await res.json();
            setMessages([
                ...next,
                {
                    role: 'assistant',
                    content: json.reply ?? 'Something went wrong. Please contact the front desk.',
                },
            ]);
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

    return (
        <div className="fixed inset-x-0 bottom-0 z-50 flex h-[75vh] flex-col overflow-hidden rounded-t-2xl bg-white shadow-2xl md:inset-x-auto md:bottom-6 md:right-6 md:h-[32rem] md:w-96 md:rounded-2xl">
            {/* Header */}
            <div className="flex items-center justify-between bg-[#9d234d] px-4 py-3 text-white">
                <div>
                    <p className="text-sm font-semibold">Front Desk Assistant</p>
                    <p className="text-[11px] text-white/70">Replies are AI-generated</p>
                </div>
                <button onClick={onClose} aria-label="Close chat" className="rounded-full p-1 hover:bg-white/15">
                    <X className="h-5 w-5" />
                </button>
            </div>

            {/* Messages */}
            <div className="flex-1 space-y-3 overflow-y-auto bg-neutral-50 p-4 text-sm">
                <div className="max-w-[85%] rounded-2xl rounded-bl-sm bg-white px-3 py-2 text-gray-700 shadow-sm">
                    {GREETING}
                </div>

                {messages.map((m, i) => (
                    <div
                        key={i}
                        className={
                            m.role === 'user'
                                ? 'ml-auto max-w-[85%] rounded-2xl rounded-br-sm bg-[#9d234d] px-3 py-2 text-white'
                                : 'max-w-[85%] rounded-2xl rounded-bl-sm bg-white px-3 py-2 text-gray-700 shadow-sm'
                        }
                    >
                        {m.content}
                    </div>
                ))}

                {loading && (
                    <div className="flex max-w-[85%] items-center gap-2 rounded-2xl rounded-bl-sm bg-white px-3 py-2 text-gray-400 shadow-sm">
                        <LoaderCircle className="h-4 w-4 animate-spin" />
                        Typing...
                    </div>
                )}
                <div ref={bottomRef} />
            </div>

            {/* Input */}
            <form onSubmit={send} className="flex items-center gap-2 border-t border-neutral-200 bg-white p-3">
                <input
                    value={input}
                    onChange={(e) => setInput(e.target.value)}
                    maxLength={1000}
                    placeholder="Type your question..."
                    className="h-10 flex-1 rounded-lg border border-neutral-300 px-3 text-base focus:border-[#9d234d] focus:outline-none sm:text-sm"
                />
                <button
                    type="submit"
                    disabled={loading || !input.trim()}
                    aria-label="Send"
                    className="flex h-10 w-10 items-center justify-center rounded-lg bg-[#9d234d] text-white disabled:opacity-50"
                >
                    <Send className="h-4 w-4" />
                </button>
            </form>
        </div>
    );
}
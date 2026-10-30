import AdminLayout from '@/layouts/admin-layout';
import { Head, router } from '@inertiajs/react';
import { Eraser, PenLine, Trash2 } from 'lucide-react';
import { PointerEvent, useEffect, useRef, useState } from 'react';

interface Props {
    signature: string | null;
    status?: string | null;
}

export default function Settings({ signature, status }: Props) {
    const canvasRef = useRef<HTMLCanvasElement>(null);
    const drawing = useRef(false);
    const [hasInk, setHasInk] = useState(false);
    const [processing, setProcessing] = useState(false);

    // Size the canvas for sharp lines on any screen.
    useEffect(() => {
        const c = canvasRef.current!;
        const ratio = window.devicePixelRatio || 1;
        const rect = c.getBoundingClientRect();
        c.width = rect.width * ratio;
        c.height = rect.height * ratio;
        const ctx = c.getContext('2d')!;
        ctx.scale(ratio, ratio);
        ctx.lineWidth = 2.5;
        ctx.lineCap = 'round';
        ctx.lineJoin = 'round';
        ctx.strokeStyle = '#111827';
    }, []);

    const pos = (e: PointerEvent<HTMLCanvasElement>) => {
        const rect = canvasRef.current!.getBoundingClientRect();
        return { x: e.clientX - rect.left, y: e.clientY - rect.top };
    };

    const start = (e: PointerEvent<HTMLCanvasElement>) => {
        const ctx = canvasRef.current!.getContext('2d')!;
        const { x, y } = pos(e);
        canvasRef.current!.setPointerCapture(e.pointerId);
        drawing.current = true;
        ctx.beginPath();
        ctx.moveTo(x, y);
        ctx.lineTo(x, y); // makes a dot on a simple tap
        ctx.stroke();
        setHasInk(true);
    };

    const move = (e: PointerEvent<HTMLCanvasElement>) => {
        if (!drawing.current) return;
        const ctx = canvasRef.current!.getContext('2d')!;
        const { x, y } = pos(e);
        ctx.lineTo(x, y);
        ctx.stroke();
    };

    const end = () => {
        drawing.current = false;
    };

    const clear = () => {
        const c = canvasRef.current!;
        c.getContext('2d')!.clearRect(0, 0, c.width, c.height);
        setHasInk(false);
    };

    const save = () => {
        if (!hasInk) return;
        // Transparent-background PNG, so it sits cleanly on the receipt line.
        const dataUrl = canvasRef.current!.toDataURL('image/png');
        router.post('/admin/settings/signature', { signature: dataUrl }, {
            preserveScroll: true,
            onStart: () => setProcessing(true),
            onFinish: () => setProcessing(false),
            onSuccess: clear,
        });
    };

    const remove = () => {
        if (confirm('Remove the authorized signature from all receipts?')) {
            router.delete('/admin/settings/signature', { preserveScroll: true });
        }
    };

    return (
        <AdminLayout breadcrumb="Settings">
            <Head title="Settings" />

            <div
                className="rounded-2xl p-8 text-white mb-6"
                style={{ background: 'linear-gradient(120deg, #4a1226 0%, #862846 100%)' }}
            >
                <p className="text-xs text-white/60 uppercase tracking-wide mb-2">Administration</p>
                <h1 className="text-2xl font-semibold mb-1">Settings</h1>
                <p className="text-white/70 text-sm max-w-sm">Manage details that appear on official receipts.</p>
            </div>

            {status && <div className="mb-4 rounded-lg bg-emerald-50 text-emerald-700 text-sm px-4 py-2.5">{status}</div>}

            <div className="bg-white rounded-2xl border border-neutral-200 p-6 max-w-xl">
                <div className="flex items-center gap-2 mb-1">
                    <PenLine className="w-4 h-4 text-[#862846]" />
                    <h2 className="text-base font-semibold text-neutral-900">Authorized Signature</h2>
                </div>
                <p className="text-sm text-neutral-500 mb-5">
                    Sign in the box below. Your signature appears on every official receipt. You can redraw it anytime.
                </p>

                <p className="text-xs text-neutral-400 uppercase tracking-wide mb-2">Current signature</p>
                <div className="h-24 rounded-lg border border-neutral-200 bg-neutral-50 flex items-center justify-center mb-5">
                    {signature ? (
                        <img src={signature} alt="Authorized signature" className="max-h-20 object-contain" />
                    ) : (
                        <span className="text-sm text-neutral-400">No signature set</span>
                    )}
                </div>

                <p className="text-xs text-neutral-400 uppercase tracking-wide mb-2">New signature</p>
                <div className="relative rounded-lg border border-dashed border-neutral-300 bg-neutral-50/50">
                    <canvas
                        ref={canvasRef}
                        onPointerDown={start}
                        onPointerMove={move}
                        onPointerUp={end}
                        onPointerLeave={end}
                        className="w-full h-40 rounded-lg"
                        style={{ touchAction: 'none', cursor: 'crosshair' }}
                    />
                    {!hasInk && (
                        <span className="pointer-events-none absolute inset-0 flex items-center justify-center text-sm text-neutral-400">
                            Sign here with your finger or mouse
                        </span>
                    )}
                </div>

                <div className="mt-2 mb-4 flex items-center justify-between">
                    <button
                        type="button"
                        onClick={clear}
                        disabled={!hasInk}
                        className="flex items-center gap-1.5 text-xs text-neutral-500 hover:text-neutral-700 disabled:opacity-40"
                    >
                        <Eraser className="w-3.5 h-3.5" /> Clear signature
                    </button>
                    {signature && (
                        <button
                            type="button"
                            onClick={remove}
                            className="flex items-center gap-1.5 text-xs text-rose-600 hover:text-rose-700"
                        >
                            <Trash2 className="w-3.5 h-3.5" /> Remove current
                        </button>
                    )}
                </div>

                <button
                    type="button"
                    onClick={save}
                    disabled={processing || !hasInk}
                    className="w-full py-3 rounded-lg text-white text-sm font-medium disabled:opacity-50"
                    style={{ background: 'linear-gradient(90deg, #b3395a 0%, #862846 100%)' }}
                >
                    {processing ? 'Saving...' : 'Save signature'}
                </button>
            </div>
        </AdminLayout>
    );
}
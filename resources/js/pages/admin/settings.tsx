import AdminLayout from '@/layouts/admin-layout';
import { Head, router, useForm } from '@inertiajs/react';
import { Eraser, Eye, EyeOff, KeyRound, LoaderCircle, PenLine, Trash2, User } from 'lucide-react';
import { FormEventHandler, InputHTMLAttributes, ReactNode, useEffect, useRef, useState } from 'react';

/* ---- URLs: change these if your routes are different ---- */
const PROFILE_URL = '/settings/profile'; // PATCH
const PASSWORD_URL = '/settings/password'; // PUT
const SIGNATURE_URL = '/admin/settings/signature'; // POST (save) / DELETE (remove)

interface Props {
    account: { full_name: string; username: string; contact_number: string | null; role: string };
    signature: string | null;
    status?: string | null;
}

type Tab = 'profile' | 'password' | 'signature';

const TABS: { key: Tab; label: string; icon: ReactNode }[] = [
    { key: 'profile', label: 'Profile', icon: <User className="h-4 w-4" /> },
    { key: 'password', label: 'Password', icon: <KeyRound className="h-4 w-4" /> },
    { key: 'signature', label: 'Receipt signature', icon: <PenLine className="h-4 w-4" /> },
];

const inputCls =
    'block w-full rounded-lg border border-neutral-300 bg-white px-3 py-2.5 text-sm text-neutral-900 placeholder:text-neutral-400 focus:outline-none focus:ring-2 focus:ring-[#862846] disabled:bg-neutral-50 disabled:text-neutral-500';
const primaryBtn = 'rounded-lg px-5 py-2.5 text-sm font-medium text-white disabled:opacity-50';
const primaryStyle = { background: 'linear-gradient(90deg, #b3395a 0%, #862846 100%)' };

export default function Settings({ account, signature, status }: Props) {
    const [tab, setTab] = useState<Tab>(() => {
        const t = typeof window !== 'undefined' ? new URLSearchParams(window.location.search).get('tab') : null;
        return t === 'password' || t === 'signature' ? t : 'profile';
    });

    const switchTab = (next: Tab) => {
        setTab(next);
        window.history.replaceState(null, '', `${window.location.pathname}?tab=${next}`);
    };

    return (
        <AdminLayout breadcrumb="Settings">
            <Head title="Settings" />

            <div
                className="mb-6 rounded-2xl p-8 text-white"
                style={{ background: 'linear-gradient(120deg, #4a1226 0%, #862846 100%)' }}
            >
                <p className="mb-2 text-xs uppercase tracking-wide text-white/60">System</p>
                <h1 className="mb-1 text-2xl font-semibold">Settings</h1>
                <p className="text-sm text-white/70">Manage your account, password and the signature on official receipts.</p>
            </div>

            {status && <div className="mx-auto mb-4 max-w-2xl rounded-lg bg-emerald-50 px-4 py-2.5 text-sm text-emerald-700">{status}</div>}

            <div className="mx-auto mb-4 flex max-w-2xl flex-wrap justify-center gap-2">
                {TABS.map((t) => (
                    <button
                        key={t.key}
                        type="button"
                        onClick={() => switchTab(t.key)}
                        className={`flex items-center gap-1.5 rounded-full px-4 py-2 text-sm font-medium transition ${
                            tab === t.key
                                ? 'bg-[#862846] text-white'
                                : 'border border-neutral-200 bg-white text-neutral-600 hover:bg-neutral-50'
                        }`}
                    >
                        {t.icon} {t.label}
                    </button>
                ))}
            </div>

            <div className="mx-auto max-w-2xl">
                {tab === 'profile' && <ProfileCard account={account} />}
                {tab === 'password' && <PasswordCard />}
                {tab === 'signature' && <SignatureCard signature={signature} />}
            </div>
        </AdminLayout>
    );
}

/* ---------------- shared bits ---------------- */

function Card({ title, subtitle, children }: { title: string; subtitle: string; children: ReactNode }) {
    return (
        <div className="overflow-hidden rounded-2xl border border-neutral-200 bg-white">
            <div className="border-b border-neutral-100 px-6 py-5">
                <h2 className="text-base font-semibold text-neutral-900">{title}</h2>
                <p className="text-sm text-neutral-500">{subtitle}</p>
            </div>
            <div className="px-6 py-5">{children}</div>
        </div>
    );
}

function Field({ label, error, hint, children }: { label: string; error?: string; hint?: string; children: ReactNode }) {
    return (
        <div>
            <label className="mb-1 block text-sm font-medium text-neutral-800">{label}</label>
            {children}
            {hint && !error && <p className="mt-1 text-xs text-neutral-400">{hint}</p>}
            {error && <p className="mt-1 text-xs text-rose-500">{error}</p>}
        </div>
    );
}

/** Password field with ONE show/hide icon, fully inside the input. */
function PasswordInput(props: Omit<InputHTMLAttributes<HTMLInputElement>, 'type'>) {
    const [show, setShow] = useState(false);
    return (
        <div className="relative w-full">
            <input {...props} type={show ? 'text' : 'password'} className={`${inputCls} pr-11`} />
            <button
                type="button"
                onClick={() => setShow((s) => !s)}
                aria-label={show ? 'Hide password' : 'Show password'}
                className="absolute inset-y-0 right-0 flex w-11 items-center justify-center rounded-r-lg text-neutral-400 hover:text-neutral-600"
            >
                {show ? <Eye className="h-4 w-4" /> : <EyeOff className="h-4 w-4" />}
            </button>
        </div>
    );
}

/* ---------------- Profile ---------------- */

function ProfileCard({ account }: { account: Props['account'] }) {
    const { data, setData, patch, processing, errors, isDirty } = useForm({
        full_name: account.full_name ?? '',
        username: account.username ?? '',
        contact_number: account.contact_number ?? '',
    });

    const submit: FormEventHandler = (e) => {
        e.preventDefault();
        patch(PROFILE_URL, { preserveScroll: true });
    };

    return (
        <Card title="Personal information" subtitle="This is how you appear in DormEase.">
            <form onSubmit={submit} className="space-y-4">
                <Field label="Full name" error={errors.full_name}>
                    <input value={data.full_name} onChange={(e) => setData('full_name', e.target.value)} className={inputCls} />
                </Field>

                <div className="grid gap-4 sm:grid-cols-2">
                    <Field label="Username" error={errors.username} hint="You use this to log in.">
                        <input
                            value={data.username}
                            onChange={(e) => setData('username', e.target.value)}
                            autoComplete="username"
                            className={inputCls}
                        />
                    </Field>
                    <Field label="Contact number" error={errors.contact_number}>
                        <input value={data.contact_number} onChange={(e) => setData('contact_number', e.target.value)} className={inputCls} />
                    </Field>
                </div>

                <Field label="Account type" hint="Only an administrator can change this.">
                    <input value={account.role === 'admin' ? 'Administrator' : account.role} disabled className={`${inputCls} capitalize`} />
                </Field>

                <div className="border-t border-neutral-100 pt-4">
                    <button type="submit" disabled={processing || !isDirty} className={primaryBtn} style={primaryStyle}>
                        {processing ? 'Saving...' : 'Save changes'}
                    </button>
                </div>
            </form>
        </Card>
    );
}

/* ---------------- Password ---------------- */

function PasswordCard() {
    const { data, setData, put, processing, errors, reset } = useForm({
        current_password: '',
        password: '',
        password_confirmation: '',
    });

    const submit: FormEventHandler = (e) => {
        e.preventDefault();
        put(PASSWORD_URL, {
            preserveScroll: true,
            onSuccess: () => reset(),
            onError: () => reset('password', 'password_confirmation'),
        });
    };

    return (
        <Card title="Change password" subtitle="Choose a new password for your account.">
            <form onSubmit={submit} className="space-y-4">
                <Field label="Current password" error={errors.current_password}>
                    <PasswordInput
                        value={data.current_password}
                        onChange={(e) => setData('current_password', e.target.value)}
                        autoComplete="current-password"
                    />
                </Field>
                <Field label="New password" error={errors.password} hint="Use at least 8 characters.">
                    <PasswordInput
                        value={data.password}
                        onChange={(e) => setData('password', e.target.value)}
                        autoComplete="new-password"
                    />
                </Field>
                <Field label="Confirm new password" error={errors.password_confirmation}>
                    <PasswordInput
                        value={data.password_confirmation}
                        onChange={(e) => setData('password_confirmation', e.target.value)}
                        autoComplete="new-password"
                    />
                </Field>

                <div className="border-t border-neutral-100 pt-4">
                    <button
                        type="submit"
                        disabled={processing || !data.current_password || !data.password}
                        className={primaryBtn}
                        style={primaryStyle}
                    >
                        {processing ? 'Updating...' : 'Update password'}
                    </button>
                </div>
            </form>
        </Card>
    );
}

/* ---------------- Receipt signature ---------------- */

/** Transparent-background drawing pad. Reports a PNG data URL, or null when empty. */
function SignaturePad({ onChange }: { onChange: (dataUrl: string | null) => void }) {
    const canvasRef = useRef<HTMLCanvasElement>(null);
    const drawing = useRef(false);
    const [empty, setEmpty] = useState(true);

    useEffect(() => {
        const ctx = canvasRef.current?.getContext('2d');
        if (!ctx) return;
        ctx.lineWidth = 3;
        ctx.lineCap = 'round';
        ctx.lineJoin = 'round';
        ctx.strokeStyle = '#111111';
    }, []);

    const point = (e: React.PointerEvent<HTMLCanvasElement>) => {
        const canvas = canvasRef.current!;
        const rect = canvas.getBoundingClientRect();
        return {
            x: ((e.clientX - rect.left) / rect.width) * canvas.width,
            y: ((e.clientY - rect.top) / rect.height) * canvas.height,
        };
    };

    const down = (e: React.PointerEvent<HTMLCanvasElement>) => {
        const ctx = canvasRef.current?.getContext('2d');
        if (!ctx) return;
        e.currentTarget.setPointerCapture(e.pointerId);
        drawing.current = true;
        const { x, y } = point(e);
        ctx.beginPath();
        ctx.moveTo(x, y);
        ctx.lineTo(x + 0.01, y + 0.01); // makes a dot on a simple tap
        ctx.stroke();
    };

    const move = (e: React.PointerEvent<HTMLCanvasElement>) => {
        if (!drawing.current) return;
        const ctx = canvasRef.current?.getContext('2d');
        if (!ctx) return;
        const { x, y } = point(e);
        ctx.lineTo(x, y);
        ctx.stroke();
    };

    const up = () => {
        if (!drawing.current) return;
        drawing.current = false;
        setEmpty(false);
        onChange(canvasRef.current!.toDataURL('image/png'));
    };

    const clear = () => {
        const canvas = canvasRef.current;
        canvas?.getContext('2d')?.clearRect(0, 0, canvas.width, canvas.height);
        setEmpty(true);
        onChange(null);
    };

    return (
        <div>
            <div className="relative overflow-hidden rounded-xl border border-dashed border-neutral-300 bg-neutral-50">
                <canvas
                    ref={canvasRef}
                    width={800}
                    height={300}
                    onPointerDown={down}
                    onPointerMove={move}
                    onPointerUp={up}
                    onPointerCancel={up}
                    className="block h-40 w-full cursor-crosshair"
                    style={{ touchAction: 'none' }}
                />
                {empty && (
                    <p className="pointer-events-none absolute inset-0 flex items-center justify-center text-sm text-neutral-400">
                        Sign here with your finger or mouse
                    </p>
                )}
            </div>
            <button
                type="button"
                onClick={clear}
                disabled={empty}
                className="mt-2 flex items-center gap-1.5 text-xs text-neutral-500 hover:text-neutral-700 disabled:opacity-40"
            >
                <Eraser className="h-3.5 w-3.5" /> Clear signature
            </button>
        </div>
    );
}

function SignatureCard({ signature }: { signature: string | null }) {
    const [drawn, setDrawn] = useState<string | null>(null);
    const [padKey, setPadKey] = useState(0);
    const [processing, setProcessing] = useState(false);
    const [confirmRemove, setConfirmRemove] = useState(false);
    const [error, setError] = useState('');

    const save = () => {
        if (!drawn) return;
        setError('');
        router.post(
            SIGNATURE_URL,
            { signature: drawn },
            {
                preserveScroll: true,
                onStart: () => setProcessing(true),
                onFinish: () => setProcessing(false),
                onSuccess: () => {
                    setDrawn(null);
                    setPadKey((k) => k + 1); // fresh, empty pad
                },
                onError: (errs) => setError(errs.signature ?? 'Could not save the signature.'),
            },
        );
    };

    const remove = () => {
        router.delete(SIGNATURE_URL, {
            preserveScroll: true,
            onStart: () => setProcessing(true),
            onFinish: () => {
                setProcessing(false);
                setConfirmRemove(false);
            },
        });
    };

    return (
        <Card
            title="Authorized signature"
            subtitle="Sign in the box below. Your signature appears on every official receipt. You can redraw it anytime."
        >
            <p className="mb-2 text-xs uppercase tracking-wide text-neutral-400">Current signature</p>
            <div className="mb-5 flex h-24 items-center justify-center rounded-xl border border-neutral-200 bg-neutral-50">
                {signature ? (
                    <img src={signature} alt="Current signature" className="max-h-20 object-contain" />
                ) : (
                    <span className="text-xs text-neutral-400">No signature saved yet</span>
                )}
            </div>

            <p className="mb-2 text-xs uppercase tracking-wide text-neutral-400">New signature</p>
            <SignaturePad key={padKey} onChange={setDrawn} />

            {error && <p className="mt-3 text-sm text-rose-500">{error}</p>}

            <div className="mt-5 flex items-center justify-between gap-3 border-t border-neutral-100 pt-4">
                <button type="button" onClick={save} disabled={!drawn || processing} className={`${primaryBtn} flex items-center gap-1.5`} style={primaryStyle}>
                    {processing && <LoaderCircle className="h-4 w-4 animate-spin" />}
                    Save signature
                </button>

                {signature &&
                    (confirmRemove ? (
                        <div className="flex items-center gap-2 text-xs">
                            <span className="text-neutral-500">Remove the saved signature?</span>
                            <button type="button" onClick={() => setConfirmRemove(false)} className="text-neutral-600 hover:underline">
                                Cancel
                            </button>
                            <button type="button" onClick={remove} disabled={processing} className="font-medium text-rose-600 hover:underline">
                                Yes, remove
                            </button>
                        </div>
                    ) : (
                        <button
                            type="button"
                            onClick={() => setConfirmRemove(true)}
                            className="flex items-center gap-1.5 text-xs font-medium text-rose-500 hover:underline"
                        >
                            <Trash2 className="h-3.5 w-3.5" /> Remove current
                        </button>
                    ))}
            </div>
        </Card>
    );
}
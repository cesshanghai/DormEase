import InputError from '@/components/input-error';
import { Head, useForm } from '@inertiajs/react';
import { ArrowRight, Bell, Building2, Check, Eye, EyeOff, LifeBuoy, Lock, LoaderCircle, User } from 'lucide-react';
import { FormEventHandler, ReactNode, useState } from 'react';

interface Props {
    firstName: string;
}

const Req = ({ ok, children }: { ok: boolean; children: ReactNode }) => (
    <li className="flex items-center gap-2 text-xs text-neutral-600">
        <span
            className={`flex h-4 w-4 shrink-0 items-center justify-center rounded-full border ${
                ok ? 'border-emerald-500 bg-emerald-500 text-white' : 'border-neutral-300'
            }`}
        >
            {ok && <Check className="h-2.5 w-2.5" />}
        </span>
        {children}
    </li>
);

export default function SetPassword({ firstName }: Props) {
    const [showNew, setShowNew] = useState(false);
    const [showConfirm, setShowConfirm] = useState(false);

    const { data, setData, post, processing, errors } = useForm({
        password: '',
        password_confirmation: '',
    });

    const hasLength = data.password.length >= 8;
    const hasMix = /[A-Za-z]/.test(data.password) && /\d/.test(data.password);
    const matches = data.password.length > 0 && data.password === data.password_confirmation;
    const canSubmit = hasLength && hasMix && matches && !processing;

    const submit: FormEventHandler = (e) => {
        e.preventDefault();
        post('/tenant/set-password');
    };

    const field =
        'w-full px-3 pr-11 py-3 rounded-lg bg-neutral-100 border border-transparent text-sm text-neutral-900 placeholder:text-neutral-400 focus:outline-none focus:ring-2 focus:ring-[#862846] focus:bg-white [&::-ms-reveal]:hidden [&::-ms-clear]:hidden';

    return (
        <div className="flex min-h-screen justify-center bg-neutral-50 md:items-center md:p-6">
            <Head title="Set up your password" />

            <div className="flex w-full max-w-sm flex-col overflow-hidden bg-white md:max-w-md md:rounded-2xl md:shadow-xl lg:grid lg:max-w-4xl lg:grid-cols-2">
                {/* Brand panel (desktop only) */}
                <aside
                    className="hidden flex-col justify-between p-10 text-white lg:flex"
                    style={{ background: 'linear-gradient(160deg, #3a0d1a 0%, #862846 100%)' }}
                >
                    <div className="flex items-center gap-2.5">
                        <div className="flex h-9 w-9 items-center justify-center rounded-lg bg-white/15">
                            <Building2 className="h-5 w-5" />
                        </div>
                        <p className="text-lg font-semibold">DormEase</p>
                    </div>

                    <div>
                        <h1 className="text-3xl font-semibold leading-tight">Welcome, {firstName}!</h1>
                        <p className="mt-3 text-sm text-rose-100">
                            For your security, please create a new personal password before continuing to your
                            resident portal.
                        </p>
                    </div>

                    <div className="rounded-xl bg-white/10 p-4 text-sm">
                        <p className="font-medium text-rose-100">Ladies Residence</p>
                        <p className="mt-1 text-rose-100/80">Your temporary password stops working after this step.</p>
                    </div>
                </aside>

                {/* Form side */}
                <div className="flex flex-col">
                    {/* Header (phone + tablet only) */}
                    <div className="flex items-center justify-between bg-rose-50/60 px-5 py-4 lg:hidden">
                        <div className="flex items-center gap-2">
                            <div className="flex h-7 w-7 items-center justify-center rounded-md bg-[#862846] text-white">
                                <Building2 className="h-4 w-4" />
                            </div>
                            <p className="text-sm font-semibold text-[#862846]">DormEase</p>
                        </div>
                        <div className="flex items-center gap-2">
                            <span className="flex h-8 w-8 items-center justify-center rounded-full bg-neutral-100 text-neutral-500">
                                <Bell className="h-4 w-4" />
                            </span>
                            <span className="flex h-8 w-8 items-center justify-center rounded-full bg-[#862846] text-white">
                                <User className="h-4 w-4" />
                            </span>
                        </div>
                    </div>

                    <div className="px-5 pb-8 pt-6 md:px-8 md:pb-8 lg:px-10 lg:py-10">
                        {/* Heading: phone/tablet */}
                        <div className="lg:hidden">
                            <h1 className="text-2xl font-semibold text-neutral-900">Welcome, {firstName}!</h1>
                            <p className="mt-2 text-sm text-neutral-500">
                                For your security, please create a new personal password before continuing to your
                                resident portal.
                            </p>
                        </div>

                        {/* Heading: desktop */}
                        <div className="hidden text-center lg:block">
                            <span className="mx-auto flex h-11 w-11 items-center justify-center rounded-full bg-rose-50 text-[#862846]">
                                <Lock className="h-5 w-5" />
                            </span>
                            <h2 className="mt-3 text-xl font-semibold text-neutral-900">Create your password</h2>
                            <p className="mt-1 text-sm text-neutral-500">Choose something only you will know.</p>
                        </div>

                        <form onSubmit={submit} className="mt-6 space-y-4 lg:mt-5">
                            <div>
                                <label htmlFor="password" className="mb-1.5 block text-sm font-semibold text-neutral-800">
                                    New Password
                                </label>
                                <div className="relative">
                                    <input
                                        id="password"
                                        name="password"
                                        type={showNew ? 'text' : 'password'}
                                        autoFocus
                                        autoComplete="new-password"
                                        value={data.password}
                                        onChange={(e) => setData('password', e.target.value)}
                                        placeholder="Create a strong password"
                                        className={field}
                                    />
                                    <button
                                        type="button"
                                        aria-label={showNew ? 'Hide password' : 'Show password'}
                                        onClick={() => setShowNew((v) => !v)}
                                        onMouseDown={(e) => e.preventDefault()}
                                        className="absolute right-2 top-1/2 flex h-8 w-8 -translate-y-1/2 items-center justify-center rounded-md text-neutral-500 hover:text-neutral-700"
                                    >
                                        {showNew ? <Eye className="h-4 w-4" /> : <EyeOff className="h-4 w-4" />}
                                    </button>
                                </div>
                                <InputError message={errors.password} />
                            </div>

                            <div className="rounded-xl bg-neutral-100 p-4">
                                <p className="mb-2.5 text-xs font-medium text-neutral-700">Password Requirements:</p>
                                <ul className="space-y-2">
                                    <Req ok={hasLength}>At least 8 characters</Req>
                                    <Req ok={hasMix}>Includes letters &amp; numbers</Req>
                                </ul>
                            </div>

                            <div>
                                <label
                                    htmlFor="password_confirmation"
                                    className="mb-1.5 block text-sm font-semibold text-neutral-800"
                                >
                                    Confirm New Password
                                </label>
                                <div className="relative">
                                    <input
                                        id="password_confirmation"
                                        name="password_confirmation"
                                        type={showConfirm ? 'text' : 'password'}
                                        autoComplete="new-password"
                                        value={data.password_confirmation}
                                        onChange={(e) => setData('password_confirmation', e.target.value)}
                                        placeholder="Re-enter your password"
                                        className={field}
                                    />
                                    <button
                                        type="button"
                                        aria-label={showConfirm ? 'Hide password' : 'Show password'}
                                        onClick={() => setShowConfirm((v) => !v)}
                                        onMouseDown={(e) => e.preventDefault()}
                                        className="absolute right-2 top-1/2 flex h-8 w-8 -translate-y-1/2 items-center justify-center rounded-md text-neutral-500 hover:text-neutral-700"
                                    >
                                        {showConfirm ? <Eye className="h-4 w-4" /> : <EyeOff className="h-4 w-4" />}
                                    </button>
                                </div>
                                {data.password_confirmation.length > 0 && !matches && (
                                    <p className="mt-1 text-xs text-rose-500">Passwords do not match.</p>
                                )}
                                <InputError message={errors.password_confirmation} />
                            </div>

                            <button
                                type="submit"
                                disabled={!canSubmit}
                                className="flex w-full items-center justify-center gap-2 rounded-lg py-3 text-sm font-medium text-white disabled:opacity-50"
                                style={{ background: 'linear-gradient(90deg, #862846 0%, #5a1029 100%)' }}
                            >
                                {processing ? (
                                    <>
                                        <LoaderCircle className="h-4 w-4 animate-spin" />
                                        Saving...
                                    </>
                                ) : (
                                    <>
                                        Continue
                                        <ArrowRight className="h-4 w-4" />
                                    </>
                                )}
                            </button>
                        </form>

                        <div className="mt-6 text-center text-xs text-neutral-500">
                            <p className="flex items-center justify-center gap-1.5">
                                <LifeBuoy className="h-3.5 w-3.5" />
                                Need assistance?
                            </p>
                            <p className="mt-1 font-medium text-[#862846]">Forgot password? Contact Front Desk</p>
                        </div>
                    </div>
                </div>
            </div>
        </div>
    );
}
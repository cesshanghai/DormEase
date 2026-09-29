import { type FormDataConvertible } from '@inertiajs/core';
import { Head, useForm } from '@inertiajs/react';
import { ArrowRight, Building2, Eye, EyeOff, Lock, LoaderCircle, User, Zap } from 'lucide-react';
import { FormEventHandler, useState } from 'react';

import InputError from '@/components/input-error';

interface LoginForm {
    username: string;
    password: string;
    remember: boolean;
    [key: string]: FormDataConvertible;
}

interface Props {
    status?: string;
    room?: { id: number; name: string } | null;
    redirecting?: boolean;
}

export default function Login({ status, room, redirecting }: Props) {
    const [showPassword, setShowPassword] = useState(false);

    const { data, setData, post, processing, errors, reset } = useForm<LoginForm>({
        username: '',
        password: '',
        remember: false,
    });

    const submit: FormEventHandler = (e) => {
        e.preventDefault();
        post(route('login'), { onFinish: () => reset('password') });
    };

    return (
        <div className="min-h-screen bg-neutral-50 flex md:items-center md:justify-center md:p-6">
            <Head title="Sign in" />

            <div className="w-full md:max-w-4xl md:grid md:grid-cols-2 md:rounded-2xl md:overflow-hidden md:shadow-xl flex justify-center md:block">
                {/* Desktop-only side panel */}
                <div
                    className="hidden md:flex flex-col justify-between p-10 text-white"
                    style={{ background: 'linear-gradient(160deg, #2b0a12 0%, #5c1327 55%, #8a1c3b 100%)' }}
                >
                    <div>
                        <div className="flex items-center gap-2 mb-10">
                            <div className="w-9 h-9 rounded-lg bg-white/10 flex items-center justify-center">
                                <Building2 className="w-5 h-5 text-rose-300" />
                            </div>
                            <span className="font-semibold text-lg">DormEase</span>
                        </div>
                        <p className="text-sm text-white/50 mb-3">Tenant Access</p>
                        <h1 className="text-3xl font-semibold leading-snug mb-6">
                            Manage your bookings, payments, and stay in one place.
                        </h1>
                    </div>
                    <div className="rounded-xl bg-rose-500/10 border border-rose-500/20 p-4 text-sm">
                        <p className="font-medium mb-1 text-rose-200">Welcome Back</p>
                        <p className="text-white/60 leading-relaxed">
                            Log in with the username and password provided by your dorm administrator.
                        </p>
                    </div>
                </div>

                {/* Card content — same structure on mobile and desktop */}
                <div className="w-full max-w-sm md:max-w-none bg-white flex flex-col md:justify-center md:px-12 md:py-10">
                    <div className="flex items-center gap-2 px-5 py-4 md:hidden bg-rose-50/60">
                        <div className="w-7 h-7 rounded-md bg-[#862846] text-white flex items-center justify-center">
                            <Building2 className="w-4 h-4" />
                        </div>
                        <div className="leading-tight">
                            <p className="text-sm font-semibold text-[#862846] flex items-center gap-1.5">
                                DormEase
                                <span className="text-[8px] px-1.5 py-0.5 rounded-full bg-rose-100 text-[#862846] uppercase">
                                    Ladies
                                </span>
                            </p>
                            <p className="text-[10px] text-neutral-500">Home</p>
                        </div>
                    </div>

                    <div className="px-5 md:px-0 pt-5 md:pt-0 pb-8 md:pb-0">
                        {room && (
                            <div
                                className="rounded-2xl py-5 text-center text-white font-semibold"
                                style={{ background: 'linear-gradient(90deg, #a83258 0%, #5a1029 100%)' }}
                            >
                                {room.name}
                            </div>
                        )}

                        <div className="mt-6 flex flex-col items-center text-center">
                            <div className="w-12 h-12 rounded-full bg-rose-50 text-[#862846] flex items-center justify-center mb-3">
                                <Lock className="w-5 h-5" />
                            </div>
                            <h1 className="text-xl font-semibold text-neutral-900">Sign in to continue</h1>
                            <p className="text-sm text-neutral-500 mt-2">
                                Log in to your DormEase account to report an issue or check your rent status
                                {room ? (
                                    <>
                                        {' '}
                                        for <span className="text-[#862846]">{room.name}</span>.
                                    </>
                                ) : (
                                    '.'
                                )}
                            </p>
                        </div>

                        {redirecting && (
                            <div className="mt-4 flex items-start gap-2 rounded-lg bg-neutral-100 p-3 text-xs text-neutral-600">
                                <Zap className="w-3.5 h-3.5 text-[#862846] shrink-0 mt-0.5" />
                                You will be automatically redirected to your requested action right after login.
                            </div>
                        )}

                        <form onSubmit={submit} className="mt-5 space-y-4">
                            <div>
                                <div className="flex justify-between mb-1.5 text-xs">
                                    <label htmlFor="username" className="font-semibold text-neutral-800">
                                        Username
                                    </label>
                                    <span className="text-neutral-400">Required</span>
                                </div>
                                <div className="relative">
                                    <User className="absolute left-3 top-1/2 -translate-y-1/2 w-4 h-4 text-neutral-400" />
                                    <input
                                        id="username"
                                        type="text"
                                        required
                                        autoFocus
                                        autoComplete="username"
                                        value={data.username}
                                        onChange={(e) => setData('username', e.target.value)}
                                        placeholder="Your username"
                                        className="w-full pl-9 pr-3 py-2.5 rounded-lg border border-neutral-300 bg-white text-sm focus:outline-none focus:ring-2 focus:ring-[#862846]"
                                    />
                                </div>
                                <InputError message={errors.username} />
                            </div>

                            <div>
                                <label htmlFor="password" className="block mb-1.5 text-xs font-semibold text-neutral-800">
                                    Password
                                </label>
                                <div className="relative">
                                    <Lock className="absolute left-3 top-1/2 -translate-y-1/2 w-4 h-4 text-neutral-400" />
                                    <input
                                        id="password"
                                        type={showPassword ? 'text' : 'password'}
                                        required
                                        autoComplete="current-password"
                                        value={data.password}
                                        onChange={(e) => setData('password', e.target.value)}
                                        placeholder="••••••••"
                                        className="w-full pl-9 pr-10 py-2.5 rounded-lg border border-neutral-300 bg-white text-sm focus:outline-none focus:ring-2 focus:ring-[#862846]"
                                    />
                                    <button
                                        type="button"
                                        aria-label={showPassword ? 'Hide password' : 'Show password'}
                                        onClick={() => setShowPassword((v) => !v)}
                                        className="absolute right-3 top-1/2 -translate-y-1/2 text-neutral-400 hover:text-neutral-600"
                                    >
                                        {showPassword ? <EyeOff className="w-4 h-4" /> : <Eye className="w-4 h-4" />}
                                    </button>
                                </div>
                                <InputError message={errors.password} />
                            </div>

                            <label className="flex items-center gap-2 text-xs text-neutral-600">
                                <input
                                    type="checkbox"
                                    checked={data.remember}
                                    onChange={(e) => setData('remember', e.target.checked)}
                                    className="rounded border-neutral-300"
                                />
                                Remember this device
                            </label>

                            <button
                                type="submit"
                                disabled={processing}
                                className="w-full py-3 rounded-lg text-white font-medium text-sm flex items-center justify-center gap-2 disabled:opacity-60"
                                style={{ background: 'linear-gradient(90deg, #862846 0%, #5a1029 100%)' }}
                            >
                                {processing ? (
                                    <LoaderCircle className="h-4 w-4 animate-spin" />
                                ) : (
                                    <>
                                        Log In <ArrowRight className="h-4 w-4" />
                                    </>
                                )}
                            </button>
                        </form>

                        {status && <p className="mt-4 text-center text-sm font-medium text-emerald-600">{status}</p>}

                        <div className="mt-6 text-center text-xs text-neutral-500">
                            <p>Need assistance?</p>
                            <p className="text-[#862846] font-medium mt-0.5">Forgot password? Contact Front Desk</p>
                        </div>
                    </div>
                </div>
            </div>
        </div>
    );
}
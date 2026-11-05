import { Head, Link, useForm } from '@inertiajs/react';
import { type FormDataConvertible } from '@inertiajs/core';
import {
    ArrowRight,
    Building2,
    Eye,
    EyeOff,
    Info,
    Lock,
    LoaderCircle,
    MapPin,
    ShieldCheck,
    User,
} from 'lucide-react';
import { FormEventHandler, useState } from 'react';

import InputError from '@/components/input-error';

interface AdminLoginForm {
    username: string;
    password: string;
    remember: boolean;
    [key: string]: FormDataConvertible;
}

interface AdminLoginProps {
    status?: string;
}

export default function AdminLogin({ status }: AdminLoginProps) {
    const [showPassword, setShowPassword] = useState(false);

    const { data, setData, post, processing, errors, reset } =
        useForm<AdminLoginForm>({
            username: '',
            password: '',
            remember: false,
        });

    const submit: FormEventHandler = (e) => {
        e.preventDefault();

        post(route('admin.login.store'), {
            onFinish: () => reset('password'),
        });
    };

    return (
        <div className="min-h-screen bg-[#3a0f1f] flex items-center justify-center p-3 sm:p-6">
            <Head title="Admin Login" />

            <div className="w-full max-w-md md:max-w-4xl grid grid-cols-1 md:grid-cols-2 rounded-2xl overflow-hidden shadow-2xl">

                {/* LEFT PANEL */}
                <div
                    className="relative flex flex-col justify-between gap-8 p-5 sm:p-8 md:p-10 text-white"
                    style={{
                        background:
                            'linear-gradient(160deg, #7a1233 0%, #5c1327 55%, #3a0f1f 100%)',
                    }}
                >
                    <div>
                        {/* LOGO + STATUS */}
                        <div className="flex items-center justify-between gap-2 md:mb-8">
                            <div className="flex items-center gap-2">
                                <div className="w-8 h-8 rounded-lg bg-white/15 flex items-center justify-center shrink-0">
                                    <Building2 className="w-4 h-4 text-white" />
                                </div>

                                <span className="font-semibold text-base">
                                    DormEase
                                </span>
                            </div>

                            <span className="text-[11px] px-3 py-1 rounded-full bg-white/15 text-white flex items-center gap-1.5 whitespace-nowrap">
                                <span className="w-1.5 h-1.5 rounded-full bg-emerald-400" />
                                Portal Active
                            </span>
                        </div>

                        {/* DESCRIPTION (tablet and up) */}
                        <p className="hidden md:flex items-center gap-1.5 text-xs text-white/60 mb-4">
                            <MapPin className="w-3.5 h-3.5" />
                            All-Female Boarding Portal
                        </p>

                        <h1 className="hidden md:block text-2xl lg:text-3xl font-bold leading-snug">
                            A simpler, smarter way
                            <br />
                            to run a dormitory.
                        </h1>
                    </div>

                    {/* SECURITY BOX (tablet and up) */}
                    <div className="hidden md:block rounded-xl bg-black/25 border border-white/10 p-4 text-sm">
                        <p className="flex items-center gap-1.5 font-medium mb-1 text-white">
                            <Lock className="w-3.5 h-3.5" />
                            Secure Closed Network
                        </p>

                        <p className="text-white/60 leading-relaxed text-xs">
                            Admin accounts are created and managed by the
                            system owner. Public registration is locked.
                        </p>
                    </div>
                </div>

                {/* RIGHT PANEL */}
                <div className="bg-white p-5 sm:p-8 md:p-10 flex flex-col justify-center">

                    {/* PORTAL STATUS */}
                    <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-1 mb-5 sm:mb-6 text-xs">
                        <span className="flex items-center gap-1.5 text-neutral-500">
                            <span className="w-1.5 h-1.5 rounded-full bg-emerald-500" />
                            Portal Operational
                        </span>

                        <span className="flex items-center gap-1 text-neutral-400">
                            <ShieldCheck className="w-3.5 h-3.5" />
                            SSL 256-Bit Standard
                        </span>
                    </div>

                    {/* HEADING */}
                    <h2 className="text-xl sm:text-2xl font-bold text-neutral-900 mb-1">
                        Sign In
                    </h2>

                    <p className="text-sm text-neutral-500 mb-5 sm:mb-6">
                        Enter your administrator credentials to manage the
                        dormitory portal
                    </p>

                    {/* STATUS MESSAGE (e.g. after password reset) */}
                    {status && (
                        <div className="mb-4 rounded-lg bg-emerald-50 px-3 py-2.5 text-center text-sm font-medium text-emerald-600">
                            {status}
                        </div>
                    )}

                    {/* LOGIN FORM */}
                    <form onSubmit={submit} className="space-y-4">

                        {/* USERNAME */}
                        <div>
                            <label
                                htmlFor="username"
                                className="block text-sm font-medium text-neutral-800 mb-1.5"
                            >
                                Username or Email
                            </label>

                            <div className="relative">
                                <User className="absolute left-3 top-1/2 -translate-y-1/2 w-4 h-4 text-neutral-400" />

                                <input
                                    id="username"
                                    type="text"
                                    required
                                    autoFocus
                                    autoComplete="username"
                                    value={data.username}
                                    onChange={(e) =>
                                        setData('username', e.target.value)
                                    }
                                    placeholder="admin@dormease.ph"
                                    className="w-full pl-9 pr-3 py-2.5 rounded-lg border border-neutral-300 text-base sm:text-sm focus:outline-none focus:ring-2 focus:ring-[#8a1c3b] focus:border-transparent"
                                />
                            </div>

                            <InputError message={errors.username} />
                        </div>

                        {/* PASSWORD */}
                        <div>
                            <div className="flex items-center justify-between gap-2 mb-1.5">
                                <label
                                    htmlFor="password"
                                    className="block text-sm font-medium text-neutral-800"
                                >
                                    Password
                                </label>

                                <Link
                                    href="/admin/forgot-password"
                                    className="text-xs font-medium text-rose-500 hover:text-rose-600"
                                >
                                    Forgot password?
                                </Link>
                            </div>

                            <div className="relative">

                                {/* LOCK ICON */}
                                <Lock className="absolute left-3 top-1/2 -translate-y-1/2 w-4 h-4 text-neutral-400" />

                                {/* PASSWORD INPUT */}
                                <input
                                    id="password"
                                    type={
                                        showPassword
                                            ? 'text'
                                            : 'password'
                                    }
                                    required
                                    autoComplete="current-password"
                                    value={data.password}
                                    onChange={(e) =>
                                        setData('password', e.target.value)
                                    }
                                    placeholder="••••••••••••"
                                    className="w-full pl-9 pr-10 py-2.5 rounded-lg border border-neutral-300 text-base sm:text-sm focus:outline-none focus:ring-2 focus:ring-[#8a1c3b] focus:border-transparent"
                                />

                                {/* EYE TOGGLE */}
                                <button
                                    type="button"
                                    aria-label={
                                        showPassword
                                            ? 'Hide password'
                                            : 'Show password'
                                    }
                                    onClick={() =>
                                        setShowPassword((prev) => !prev)
                                    }
                                    className="absolute right-3 top-1/2 -translate-y-1/2 flex items-center justify-center w-6 h-6 text-neutral-400 hover:text-neutral-600 transition-colors"
                                >
                                    {showPassword ? (
                                        /* OPEN EYE = PASSWORD VISIBLE */
                                        <Eye className="w-4 h-4" />
                                    ) : (
                                        /* CLOSED EYE = PASSWORD HIDDEN */
                                        <EyeOff className="w-4 h-4" />
                                    )}
                                </button>
                            </div>

                            <InputError message={errors.password} />
                        </div>

                        {/* REMEMBER ME */}
                        <div className="flex flex-col items-start gap-1.5 sm:flex-row sm:items-center sm:justify-between text-sm">
                            <label className="flex items-center gap-2 text-neutral-600 text-sm">
                                <input
                                    type="checkbox"
                                    checked={data.remember}
                                    onChange={(e) =>
                                        setData(
                                            'remember',
                                            e.target.checked,
                                        )
                                    }
                                    className="rounded border-neutral-300"
                                />

                                Keep me signed in
                            </label>

                            <span className="text-xs text-neutral-400">
                                Shared devices discouraged
                            </span>
                        </div>

                        {/* SIGN IN BUTTON */}
                        <button
                            type="submit"
                            disabled={processing}
                            className="w-full py-3 rounded-lg text-white font-medium text-sm flex items-center justify-center gap-2 disabled:opacity-60"
                            style={{
                                background:
                                    'linear-gradient(90deg, #e35d80 0%, #c23a5e 100%)',
                            }}
                        >
                            {processing ? (
                                <LoaderCircle className="h-4 w-4 animate-spin" />
                            ) : (
                                <>
                                    Sign In to DormEase
                                    <ArrowRight className="h-4 w-4" />
                                </>
                            )}
                        </button>
                    </form>

                    {/* INFORMATION BOX */}
                    <div className="mt-5 flex gap-2 rounded-lg bg-rose-50 border border-rose-100 p-3 text-xs text-neutral-600 leading-relaxed">
                        <Info className="w-3.5 h-3.5 text-rose-500 shrink-0 mt-0.5" />

                        <p>
                            <span className="font-medium text-rose-700">
                                Administrator access only.{' '}
                            </span>

                            This portal is restricted to authorized dorm
                            staff. If you can't sign in, contact the system
                            owner to reset your credentials.
                        </p>
                    </div>
                </div>
            </div>
        </div>
    );
}
import { Head, Link, useForm } from '@inertiajs/react';
import { type FormDataConvertible } from '@inertiajs/core';
import {
    ArrowLeft,
    ArrowRight,
    Building2,
    Eye,
    EyeOff,
    LoaderCircle,
    Lock,
    Mail,
} from 'lucide-react';
import { FormEventHandler, useState } from 'react';

import InputError from '@/components/input-error';

interface ResetForm {
    token: string;
    email: string;
    password: string;
    password_confirmation: string;
    [key: string]: FormDataConvertible;
}

interface Props {
    token: string;
    email: string;
}

const inputClass =
    'w-full pl-9 pr-10 py-2.5 rounded-lg border border-neutral-300 text-sm focus:outline-none focus:ring-2 focus:ring-[#8a1c3b] focus:border-transparent';

export default function AdminResetPassword({ token, email }: Props) {
    const [showPassword, setShowPassword] = useState(false);

    const { data, setData, post, processing, errors, reset } =
        useForm<ResetForm>({
            token,
            email,
            password: '',
            password_confirmation: '',
        });

    const submit: FormEventHandler = (e) => {
        e.preventDefault();

        post('/admin/reset-password', {
            onFinish: () => reset('password', 'password_confirmation'),
        });
    };

    return (
        <div className="min-h-screen bg-[#3a0f1f] flex items-center justify-center p-6">
            <Head title="Reset Password" />

            <div className="w-full max-w-md rounded-2xl bg-white p-10 shadow-2xl">
                <div className="flex items-center gap-2 mb-6">
                    <div className="w-8 h-8 rounded-lg bg-[#7a1233] flex items-center justify-center">
                        <Building2 className="w-4 h-4 text-white" />
                    </div>
                    <span className="font-semibold text-base text-neutral-900">
                        DormEase
                    </span>
                </div>

                <h2 className="text-2xl font-bold text-neutral-900 mb-1">
                    Set a new password
                </h2>

                <p className="text-sm text-neutral-500 mb-6">
                    Choose a new password for your admin account.
                </p>

                <form onSubmit={submit} className="space-y-4">
                    {/* EMAIL (read only) */}
                    <div>
                        <label
                            htmlFor="email"
                            className="block text-sm font-medium text-neutral-800 mb-1.5"
                        >
                            Email Address
                        </label>

                        <div className="relative">
                            <Mail className="absolute left-3 top-1/2 -translate-y-1/2 w-4 h-4 text-neutral-400" />
                            <input
                                id="email"
                                type="email"
                                readOnly
                                value={data.email}
                                className={`${inputClass} bg-neutral-50 text-neutral-500`}
                            />
                        </div>

                        <InputError message={errors.email} />
                    </div>

                    {/* NEW PASSWORD */}
                    <div>
                        <label
                            htmlFor="password"
                            className="block text-sm font-medium text-neutral-800 mb-1.5"
                        >
                            New Password
                        </label>

                        <div className="relative">
                            <Lock className="absolute left-3 top-1/2 -translate-y-1/2 w-4 h-4 text-neutral-400" />
                            <input
                                id="password"
                                type={showPassword ? 'text' : 'password'}
                                required
                                autoFocus
                                minLength={8}
                                autoComplete="new-password"
                                value={data.password}
                                onChange={(e) =>
                                    setData('password', e.target.value)
                                }
                                className={inputClass}
                            />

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
                                    <Eye className="w-4 h-4" />
                                ) : (
                                    <EyeOff className="w-4 h-4" />
                                )}
                            </button>
                        </div>

                        <InputError message={errors.password} />
                    </div>

                    {/* CONFIRM */}
                    <div>
                        <label
                            htmlFor="password_confirmation"
                            className="block text-sm font-medium text-neutral-800 mb-1.5"
                        >
                            Confirm New Password
                        </label>

                        <div className="relative">
                            <Lock className="absolute left-3 top-1/2 -translate-y-1/2 w-4 h-4 text-neutral-400" />
                            <input
                                id="password_confirmation"
                                type={showPassword ? 'text' : 'password'}
                                required
                                minLength={8}
                                autoComplete="new-password"
                                value={data.password_confirmation}
                                onChange={(e) =>
                                    setData(
                                        'password_confirmation',
                                        e.target.value,
                                    )
                                }
                                className={inputClass}
                            />
                        </div>

                        <InputError message={errors.password_confirmation} />
                    </div>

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
                                Reset Password
                                <ArrowRight className="h-4 w-4" />
                            </>
                        )}
                    </button>
                </form>

                <Link
                    href="/admin/login"
                    className="mt-5 flex items-center justify-center gap-1.5 text-xs font-medium text-rose-500 hover:text-rose-600"
                >
                    <ArrowLeft className="w-3.5 h-3.5" />
                    Back to sign in
                </Link>
            </div>
        </div>
    );
}
import { Head, Link, useForm } from '@inertiajs/react';
import { type FormDataConvertible } from '@inertiajs/core';
import {
    ArrowLeft,
    ArrowRight,
    Building2,
    LoaderCircle,
    Mail,
} from 'lucide-react';
import { FormEventHandler } from 'react';

import InputError from '@/components/input-error';

interface ForgotForm {
    email: string;
    [key: string]: FormDataConvertible;
}

interface Props {
    status?: string;
}

export default function AdminForgotPassword({ status }: Props) {
    const { data, setData, post, processing, errors } = useForm<ForgotForm>({
        email: '',
    });

    const submit: FormEventHandler = (e) => {
        e.preventDefault();
        post('/admin/forgot-password');
    };

    return (
        <div className="min-h-screen bg-[#3a0f1f] flex items-center justify-center p-6">
            <Head title="Forgot Password" />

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
                    Forgot your password?
                </h2>

                <p className="text-sm text-neutral-500 mb-6">
                    Enter your admin email and we will send you a link to
                    reset your password.
                </p>

                {status && (
                    <div className="mb-4 rounded-lg bg-emerald-50 px-3 py-2.5 text-sm font-medium text-emerald-600">
                        {status}
                    </div>
                )}

                <form onSubmit={submit} className="space-y-4">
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
                                required
                                autoFocus
                                autoComplete="email"
                                value={data.email}
                                onChange={(e) =>
                                    setData('email', e.target.value)
                                }
                                placeholder="admin@dormease.ph"
                                className="w-full pl-9 pr-3 py-2.5 rounded-lg border border-neutral-300 text-sm focus:outline-none focus:ring-2 focus:ring-[#8a1c3b] focus:border-transparent"
                            />
                        </div>

                        <InputError message={errors.email} />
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
                                Send Reset Link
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
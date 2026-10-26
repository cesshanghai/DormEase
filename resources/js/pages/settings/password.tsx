import AccountLayout, { Card, Field, inputClass } from '@/layouts/account-layout';
import { Head, useForm } from '@inertiajs/react';
import { Check, Eye, EyeOff, LoaderCircle } from 'lucide-react';
import { FormEventHandler, useState } from 'react';

function PasswordInput({
    value,
    onChange,
    autoComplete,
    placeholder,
}: {
    value: string;
    onChange: (v: string) => void;
    autoComplete: string;
    placeholder?: string;
}) {
    const [show, setShow] = useState(false);

    return (
        <div className="relative">
            <input
                type={show ? 'text' : 'password'}
                value={value}
                onChange={(e) => onChange(e.target.value)}
                autoComplete={autoComplete}
                placeholder={placeholder}
                className={`${inputClass} pr-10`}
            />
            <button
                type="button"
                onClick={() => setShow((s) => !s)}
                aria-label={show ? 'Hide password' : 'Show password'}
                className="absolute right-3 top-1/2 -translate-y-1/2 text-neutral-400 hover:text-neutral-600"
            >
                {show ? <EyeOff className="h-4 w-4" /> : <Eye className="h-4 w-4" />}
            </button>
        </div>
    );
}

export default function Password() {
    const { data, setData, put, processing, errors, reset, recentlySuccessful } = useForm({
        current_password: '',
        password: '',
        password_confirmation: '',
    });

    const submit: FormEventHandler = (e) => {
        e.preventDefault();
        put('/settings/password', {
            preserveScroll: true,
            onSuccess: () => reset(),
            onError: () => reset('password', 'password_confirmation'),
        });
    };

    const ready = data.current_password !== '' && data.password !== '' && data.password_confirmation !== '';

    return (
        <AccountLayout>
            <Head title="Change password" />

            <form onSubmit={submit}>
                <Card title="Change password" description="Choose a new password for your account.">
                    <div className="space-y-4">
                        <Field label="Current password" error={errors.current_password}>
                            <PasswordInput
                                value={data.current_password}
                                onChange={(v) => setData('current_password', v)}
                                autoComplete="current-password"
                            />
                        </Field>

                        <Field label="New password" hint="Use at least 8 characters." error={errors.password}>
                            <PasswordInput value={data.password} onChange={(v) => setData('password', v)} autoComplete="new-password" />
                        </Field>

                        <Field label="Confirm new password" error={errors.password_confirmation}>
                            <PasswordInput
                                value={data.password_confirmation}
                                onChange={(v) => setData('password_confirmation', v)}
                                autoComplete="new-password"
                            />
                        </Field>
                    </div>

                    <div className="mt-6 flex items-center gap-4 border-t border-neutral-100 pt-5">
                        <button
                            type="submit"
                            disabled={processing || !ready}
                            className="flex items-center gap-2 rounded-lg px-5 py-2.5 text-sm font-medium text-white disabled:opacity-50"
                            style={{ background: 'linear-gradient(90deg, #b3395a 0%, #862846 100%)' }}
                        >
                            {processing && <LoaderCircle className="h-4 w-4 animate-spin" />}
                            Update password
                        </button>
                        {recentlySuccessful && (
                            <span className="flex items-center gap-1.5 text-sm text-emerald-600">
                                <Check className="h-4 w-4" /> Password updated
                            </span>
                        )}
                    </div>
                </Card>
            </form>
        </AccountLayout>
    );
}
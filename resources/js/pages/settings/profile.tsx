import AccountLayout, { Card, Field, inputClass } from '@/layouts/account-layout';
import { Head, useForm } from '@inertiajs/react';
import { Check, LoaderCircle } from 'lucide-react';
import { FormEventHandler } from 'react';

interface Props {
    account: {
        full_name: string | null;
        username: string | null;
        contact_number: string | null;
        role: string | null;
    };
}

const roleLabel: Record<string, string> = {
    admin: 'Administrator',
    staff: 'Staff',
    tenant: 'Tenant',
};

export default function Profile({ account }: Props) {
    const { data, setData, patch, processing, errors, recentlySuccessful, isDirty } = useForm({
        full_name: account.full_name ?? '',
        username: account.username ?? '',
        contact_number: account.contact_number ?? '',
    });

    const submit: FormEventHandler = (e) => {
        e.preventDefault();
        patch('/settings/profile', { preserveScroll: true });
    };

    return (
        <AccountLayout>
            <Head title="Profile" />

            <form onSubmit={submit}>
                <Card title="Personal information" description="This is how you appear in DormEase.">
                    <div className="space-y-4">
                        <Field label="Full name" error={errors.full_name}>
                            <input
                                value={data.full_name}
                                onChange={(e) => setData('full_name', e.target.value)}
                                placeholder="Your full name"
                                autoComplete="name"
                                className={inputClass}
                            />
                        </Field>

                        <div className="grid grid-cols-1 gap-4 sm:grid-cols-2">
                            <Field label="Username" hint="You use this to log in." error={errors.username}>
                                <input
                                    value={data.username}
                                    onChange={(e) => setData('username', e.target.value)}
                                    placeholder="username"
                                    autoComplete="username"
                                    className={inputClass}
                                />
                            </Field>
                            <Field label="Contact number" error={errors.contact_number}>
                                <input
                                    value={data.contact_number}
                                    onChange={(e) => setData('contact_number', e.target.value)}
                                    placeholder="09171234567"
                                    inputMode="tel"
                                    autoComplete="tel"
                                    className={inputClass}
                                />
                            </Field>
                        </div>

                        <Field label="Account type" hint="Only an administrator can change this.">
                            <input
                                value={roleLabel[account.role ?? ''] ?? account.role ?? ''}
                                disabled
                                className={`${inputClass} bg-neutral-50 text-neutral-500`}
                            />
                        </Field>
                    </div>

                    <div className="mt-6 flex items-center gap-4 border-t border-neutral-100 pt-5">
                        <button
                            type="submit"
                            disabled={processing || !isDirty}
                            className="flex items-center gap-2 rounded-lg px-5 py-2.5 text-sm font-medium text-white disabled:opacity-50"
                            style={{ background: 'linear-gradient(90deg, #b3395a 0%, #862846 100%)' }}
                        >
                            {processing && <LoaderCircle className="h-4 w-4 animate-spin" />}
                            Save changes
                        </button>
                        {recentlySuccessful && (
                            <span className="flex items-center gap-1.5 text-sm text-emerald-600">
                                <Check className="h-4 w-4" /> Saved
                            </span>
                        )}
                    </div>
                </Card>
            </form>
        </AccountLayout>
    );
}
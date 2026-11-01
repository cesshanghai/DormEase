import AdminLayout from '@/layouts/admin-layout';
import StaffLayout from '@/layouts/staff-layout';
import { Link, usePage } from '@inertiajs/react';
import { ArrowLeft, Building2 } from 'lucide-react';
import { ReactNode } from 'react';

interface AuthUser {
    full_name?: string;
    role?: string;
    position?: string | null;
}

const roleLabel: Record<string, string> = {
    admin: 'Administrator',
    staff: 'Staff',
    tenant: 'Tenant',
};

const tabs = [
    { label: 'Profile', href: '/settings/profile' },
    { label: 'Password', href: '/settings/password' },
];

/**
 * Shared shell for the account pages (Profile, Password).
 * Admins get the admin layout, staff get the staff layout,
 * tenants get a light header with a back link.
 */
export default function AccountLayout({ children }: { children: ReactNode }) {
    const { props, url } = usePage<{ auth: { user: AuthUser } }>();
    const user = props.auth?.user;
    const role = user?.role ?? 'admin';
    const name = user?.full_name ?? 'Account';

    const content = (
        <div className="mx-auto w-full max-w-2xl">
            {/* Header card */}
            <div
                className="mb-5 flex items-center gap-4 rounded-2xl p-6 text-white"
                style={{ background: 'linear-gradient(120deg, #4a1226 0%, #862846 100%)' }}
            >
                <div className="flex h-14 w-14 shrink-0 items-center justify-center rounded-full bg-white/20 text-xl font-semibold">
                    {name.charAt(0).toUpperCase()}
                </div>
                <div className="min-w-0">
                    <p className="text-[11px] uppercase tracking-wide text-white/60">Account settings</p>
                    <h1 className="truncate text-xl font-semibold">{name}</h1>
                    <span className="mt-1 inline-block rounded-full bg-white/15 px-2.5 py-0.5 text-[11px] font-medium">
                        {user?.position ?? roleLabel[role] ?? role}
                    </span>
                </div>
            </div>

            {/* Tabs */}
            <div className="mb-5 flex gap-2">
                {tabs.map((tab) => {
                    const active = url.startsWith(tab.href);
                    return (
                        <Link
                            key={tab.href}
                            href={tab.href}
                            className={`rounded-full px-4 py-2 text-sm font-medium transition-colors ${
                                active ? 'bg-[#862846] text-white' : 'border border-neutral-200 bg-white text-neutral-600 hover:bg-neutral-50'
                            }`}
                        >
                            {tab.label}
                        </Link>
                    );
                })}
            </div>

            {children}
        </div>
    );

    if (role === 'tenant') {
        return (
            <div className="min-h-screen bg-neutral-50">
                <header className="sticky top-0 z-40 border-b border-rose-100 bg-rose-50/90 backdrop-blur">
                    <div className="mx-auto flex max-w-2xl items-center justify-between px-5 py-3">
                        <div className="flex items-center gap-2.5">
                            <div className="flex h-8 w-8 items-center justify-center rounded-lg bg-[#862846] text-white">
                                <Building2 className="h-4 w-4" />
                            </div>
                            <p className="text-sm font-semibold text-[#862846]">DormEase</p>
                        </div>
                        <Link href="/tenant/dashboard" className="flex items-center gap-1.5 text-sm font-medium text-[#862846] hover:underline">
                            <ArrowLeft className="h-4 w-4" /> Back to dashboard
                        </Link>
                    </div>
                </header>
                <main className="px-5 py-6">{content}</main>
            </div>
        );
    }

    if (role === 'staff') {
        return (
            <StaffLayout name={name} position={user?.position} active="account" title="Account">
                {content}
            </StaffLayout>
        );
    }

    return <AdminLayout breadcrumb="Account settings">{content}</AdminLayout>;
}

/* ---------------- Small shared form pieces ---------------- */

export const inputClass =
    'w-full rounded-lg border border-neutral-300 bg-white px-3 py-2.5 text-sm text-neutral-900 placeholder:text-neutral-400 focus:outline-none focus:ring-2 focus:ring-[#862846]';

export function Card({ title, description, children }: { title: string; description: string; children: ReactNode }) {
    return (
        <section className="rounded-2xl border border-neutral-200 bg-white">
            <div className="border-b border-neutral-100 px-6 py-4">
                <h2 className="text-base font-semibold text-neutral-900">{title}</h2>
                <p className="mt-0.5 text-sm text-neutral-500">{description}</p>
            </div>
            <div className="p-6">{children}</div>
        </section>
    );
}

export function Field({
    label,
    hint,
    error,
    children,
}: {
    label: string;
    hint?: string;
    error?: string;
    children: ReactNode;
}) {
    return (
        <div>
            <label className="mb-1.5 block text-sm font-medium text-neutral-700">{label}</label>
            {children}
            {error ? <p className="mt-1 text-xs text-rose-500">{error}</p> : hint ? <p className="mt-1 text-xs text-neutral-400">{hint}</p> : null}
        </div>
    );
}
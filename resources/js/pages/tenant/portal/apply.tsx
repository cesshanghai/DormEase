import { RuleBlocks } from '@/components/contract-rules';
import { Head, Link, useForm } from '@inertiajs/react';
import { ArrowLeft, Building2, Eye, EyeOff, LoaderCircle, Search } from 'lucide-react';
import { FormEventHandler, ReactNode, useState } from 'react';

interface RoomOption {
    room_id: number;
    room_number: string;
    free: number;
    monthly_rate: number;
}

interface Props {
    rooms: RoomOption[];
    preferredRoom: number | null;
}

const input =
    'w-full h-11 rounded-xl border border-neutral-300 bg-white px-3.5 text-sm text-neutral-800 placeholder:text-neutral-400 focus:outline-none focus:border-[#862846]';

function Field({ label, error, required, children }: { label: string; error?: string; required?: boolean; children: ReactNode }) {
    return (
        <label className="block">
            <span className="block text-xs font-medium text-neutral-600 mb-1">
                {label} {required && <span className="text-rose-500">*</span>}
            </span>
            {children}
            {error && <span className="block text-xs text-rose-600 mt-1">{error}</span>}
        </label>
    );
}

function PasswordInput({
    value,
    onChange,
    autoComplete,
}: {
    value: string;
    onChange: (e: { target: { value: string } }) => void;
    autoComplete: string;
}) {
    const [show, setShow] = useState(false);

    return (
        <div className="relative">
            <input
                type={show ? 'text' : 'password'}
                className={`${input} pr-11`}
                value={value}
                onChange={onChange}
                autoComplete={autoComplete}
            />
            <button
                type="button"
                onClick={() => setShow((v) => !v)}
                aria-label={show ? 'Hide password' : 'Show password'}
                className="absolute right-3 top-1/2 -translate-y-1/2 text-neutral-500 hover:text-neutral-700"
            >
                {show ? <Eye className="h-4 w-4" /> : <EyeOff className="h-4 w-4" />}
            </button>
        </div>
    );
}

function Section({ title, hint, children }: { title: string; hint?: string; children: ReactNode }) {
    return (
        <section className="rounded-2xl border border-neutral-200 bg-white p-5">
            <h2 className="text-sm font-semibold text-[#862846]">{title}</h2>
            {hint && <p className="text-xs text-neutral-500 mt-0.5">{hint}</p>}
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-4 mt-4">{children}</div>
        </section>
    );
}

export default function Apply({ rooms, preferredRoom }: Props) {
    const { data, setData, post, processing, errors } = useForm({
        last_name: '',
        first_name: '',
        middle_name: '',
        gender: '',
        birth_date: '',
        mobile_number: '',
        email: '',
        username: '',
        password: '',
        password_confirmation: '',
        address: '',
        father_name: '',
        father_contact: '',
        mother_maiden_name: '',
        mother_contact: '',
        medical_conditions: '',
        course: '',
        school: '',
        room_id: preferredRoom ? String(preferredRoom) : '',
        agree: false as boolean,
    });

    const text = (key: keyof typeof data) => ({
        value: data[key] as string,
        onChange: (e: { target: { value: string } }) => setData(key, e.target.value as never),
    });

    const submit: FormEventHandler = (e) => {
        e.preventDefault();
        post('/portal/apply', { preserveScroll: true });
    };

    const back = preferredRoom ? `/portal/room/${preferredRoom}` : '/login';

    return (
        <div className="min-h-screen bg-neutral-50 text-neutral-900">
            <Head title="Apply as Tenant · DormEase" />

            <header className="bg-rose-50/70 border-b border-rose-100">
                <div className="max-w-2xl mx-auto px-5 py-4 flex items-center justify-between">
                    <div className="flex items-center gap-2">
                        <div className="w-7 h-7 rounded-md bg-[#862846] text-white flex items-center justify-center">
                            <Building2 className="w-4 h-4" />
                        </div>
                        <span className="font-semibold text-[#862846]">DormEase</span>
                    </div>
                    <Link href={back} className="flex items-center gap-1 text-sm text-neutral-700">
                        <ArrowLeft className="w-4 h-4" /> Back
                    </Link>
                </div>
            </header>

            <form onSubmit={submit} className="max-w-2xl mx-auto px-5 py-6 space-y-5">
                <div
                    className="rounded-2xl p-6 text-white"
                    style={{ background: 'linear-gradient(180deg, #862846 0%, #4a1226 100%)' }}
                >
                    <h1 className="text-xl font-semibold">Tenant Application</h1>
                    <p className="text-sm text-white/70 mt-1">
                        Fill in your Tenant Information Sheet. Management will review it and you’ll be told when you can come
                        to the dormitory to sign your contract.
                    </p>
                </div>

                <Section title="Personal information">
                    <Field label="Last name" required error={errors.last_name}>
                        <input className={input} {...text('last_name')} autoComplete="family-name" />
                    </Field>
                    <Field label="First name" required error={errors.first_name}>
                        <input className={input} {...text('first_name')} autoComplete="given-name" />
                    </Field>
                    <Field label="Middle name" error={errors.middle_name}>
                        <input className={input} {...text('middle_name')} />
                    </Field>
                    <Field label="Gender" required error={errors.gender}>
                        <select className={input} {...text('gender')}>
                            <option value="">Select…</option>
                            <option>Male</option>
                            <option>Female</option>
                        </select>
                    </Field>
                    <Field label="Date of birth" required error={errors.birth_date}>
                        <input
                            type="date"
                            className={input}
                            max={new Date().toISOString().slice(0, 10)}
                            {...text('birth_date')}
                        />
                    </Field>
                    <Field label="Mobile number" required error={errors.mobile_number}>
                        <input className={input} inputMode="tel" placeholder="09xx xxx xxxx" {...text('mobile_number')} />
                    </Field>
                    <div className="sm:col-span-2">
                        <Field label="Email (optional, we’ll email you the result)" error={errors.email}>
                            <input type="email" className={input} {...text('email')} />
                        </Field>
                    </div>
                    <div className="sm:col-span-2">
                        <Field label="Permanent home address" required error={errors.address}>
                            <input className={input} {...text('address')} autoComplete="street-address" />
                        </Field>
                    </div>
                </Section>

                <Section title="Create your account" hint="You’ll use these to log in once your application is approved.">
                    <div className="sm:col-span-2">
                        <Field label="Username" required error={errors.username}>
                            <input
                                className={input}
                                value={data.username}
                                onChange={(e) => setData('username', e.target.value.toLowerCase().replace(/\s/g, ''))}
                                autoComplete="username"
                                placeholder="e.g. juan.delacruz"
                            />
                        </Field>
                    </div>
                    <Field label="Password" required error={errors.password}>
                        <PasswordInput {...text('password')} autoComplete="new-password" />
                    </Field>
                    <Field label="Confirm password" required error={errors.password_confirmation}>
                        <PasswordInput {...text('password_confirmation')} autoComplete="new-password" />
                    </Field>
                    <p className="sm:col-span-2 text-xs text-neutral-500 -mt-1">At least 8 characters. Remember it, you’ll need it to log in.</p>
                </Section>

                <Section title="Parents / guardian" hint="Provide at least one parent. This is used as your emergency contact.">
                    <Field label="Full name of father" error={errors.father_name}>
                        <input className={input} {...text('father_name')} />
                    </Field>
                    <Field label="Father’s contact number" error={errors.father_contact}>
                        <input className={input} inputMode="tel" {...text('father_contact')} />
                    </Field>
                    <Field label="Mother’s maiden name" error={errors.mother_maiden_name}>
                        <input className={input} {...text('mother_maiden_name')} />
                    </Field>
                    <Field label="Mother’s contact number" error={errors.mother_contact}>
                        <input className={input} inputMode="tel" {...text('mother_contact')} />
                    </Field>
                </Section>

                <Section title="School & health">
                    <Field label="Course" error={errors.course}>
                        <input className={input} {...text('course')} />
                    </Field>
                    <Field label="School" error={errors.school}>
                        <input className={input} {...text('school')} />
                    </Field>
                    <div className="sm:col-span-2">
                        <Field label="Medical conditions (write “None” if none)" error={errors.medical_conditions}>
                            <textarea
                                rows={2}
                                className="w-full rounded-xl border border-neutral-300 bg-white px-3.5 py-2.5 text-sm text-neutral-800 placeholder:text-neutral-400 focus:outline-none focus:border-[#862846]"
                                {...text('medical_conditions')}
                            />
                        </Field>
                    </div>
                </Section>

                <Section title="Room" hint="Only rooms with a free bed are listed. Management may assign a different room.">
                    <div className="sm:col-span-2">
                        <Field label="Preferred room" required error={errors.room_id}>
                            <select className={input} {...text('room_id')}>
                                <option value="">{rooms.length ? 'Select a room…' : 'No rooms available right now'}</option>
                                {rooms.map((r) => (
                                    <option key={r.room_id} value={r.room_id}>
                                        {r.room_number} · {r.free} bed{r.free > 1 ? 's' : ''} free · ₱
                                        {r.monthly_rate.toLocaleString()}/month
                                    </option>
                                ))}
                            </select>
                        </Field>
                    </div>
                </Section>

                <section className="rounded-2xl border border-neutral-200 bg-white p-5">
                    <h2 className="text-sm font-semibold text-[#862846] mb-2">Rules and regulations</h2>
                    <div className="max-h-56 overflow-y-auto rounded-xl bg-neutral-50 border border-neutral-200 p-4 text-neutral-800">
                        <RuleBlocks size="text-xs" />
                    </div>
                    <label className="flex items-start gap-2.5 mt-4 text-sm text-neutral-700">
                        <input
                            type="checkbox"
                            className="mt-0.5 w-4 h-4 accent-[#862846]"
                            checked={data.agree}
                            onChange={(e) => setData('agree', e.target.checked)}
                        />
                        <span>I have read the rules and regulations and the information above is true.</span>
                    </label>
                    {errors.agree && <p className="text-xs text-rose-600 mt-1">{errors.agree}</p>}
                </section>

                <button
                    type="submit"
                    disabled={processing || rooms.length === 0}
                    className="w-full h-12 rounded-xl text-white text-sm font-semibold flex items-center justify-center gap-2 disabled:opacity-60"
                    style={{ background: 'linear-gradient(90deg, #b3395a 0%, #862846 100%)' }}
                >
                    {processing && <LoaderCircle className="w-4 h-4 animate-spin" />}
                    Submit application
                </button>

                <p className="text-center text-xs text-neutral-500 pb-6">
                    Already applied?{' '}
                    <Link href="/portal/apply/status" className="text-[#862846] font-medium inline-flex items-center gap-1">
                        <Search className="w-3 h-3" /> Check application status
                    </Link>
                </p>
            </form>
        </div>
    );
}
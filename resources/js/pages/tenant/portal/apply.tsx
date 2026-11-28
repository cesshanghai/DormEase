import { AddressPicker, SelectOrOther } from '@/components/apply-fields';
import { RuleBlocks } from '@/components/contract-rules';
import { COURSES, SCHOOLS } from '@/lib/apply-options';
import { Head, Link, useForm } from '@inertiajs/react';
import { ArrowLeft, Building2, LoaderCircle, Search } from 'lucide-react';
import { FormEventHandler, ReactNode } from 'react';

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
                        <Field label="Email (Gmail)" required error={errors.email}>
                            <input type="email" className={input} {...text('email')} autoComplete="email" />
                            <span className="block text-xs text-neutral-500 mt-1">
                                Your username and temporary password will be sent to this email once you are approved.
                            </span>
                        </Field>
                    </div>
                    <div className="sm:col-span-2">
                        <Field label="Permanent home address" required error={errors.address}>
                            <AddressPicker onChange={(address) => setData('address', address)} />
                        </Field>
                    </div>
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
                        <SelectOrOther options={COURSES} placeholder="Select course" onChange={(v) => setData('course', v)} />
                    </Field>
                    <Field label="School" error={errors.school}>
                        <SelectOrOther options={SCHOOLS} placeholder="Select school" onChange={(v) => setData('school', v)} />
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
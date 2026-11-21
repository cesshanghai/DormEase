import FrontDeskChat from '@/components/front-desk-chat';
import InputError from '@/components/input-error';
import { type FormDataConvertible } from '@inertiajs/core';
import { Head, Link, useForm } from '@inertiajs/react';
import {
    ArrowLeft,
    ArrowRight,
    Bell,
    Building2,
    Eye,
    EyeOff,
    HelpCircle,
    LoaderCircle,
    Lock,
    User,
    Zap,
} from 'lucide-react';
import { FormEventHandler, useState } from 'react';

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
    const [chatOpen, setChatOpen] = useState(false);

    const { data, setData, post, processing, errors, reset } = useForm<LoginForm>({
        username: '',
        password: '',
        remember: false,
    });

    const submit: FormEventHandler = (e) => {
        e.preventDefault();

        post(route('login'), { onFinish: () => reset('password') });
    };

    const inputBase =
        'w-full h-[48px] rounded-xl border-2 bg-white px-4 text-[14px] text-gray-800 placeholder:text-gray-400 focus:outline-none focus:ring-0';

    return (
        <div className="min-h-screen bg-white md:bg-neutral-50 flex md:items-center md:justify-center md:p-6">
            <Head title="Login | DormEase" />

            <div className="w-full md:max-w-4xl md:grid md:grid-cols-2 md:rounded-2xl md:overflow-hidden md:shadow-[0_8px_25px_rgba(0,0,0,0.12)] flex justify-center md:block">
                {/* ================= DESKTOP SIDE PANEL ================= */}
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

                        <p className="text-sm text-white/50 mb-3">Tenant Portal</p>
                        <h2 className="text-3xl font-semibold leading-snug mb-6">
                            Manage your rent, requests, and stay in one place.
                        </h2>

                        {room && (
                            <span className="inline-flex items-center gap-1.5 text-xs px-3 py-1.5 rounded-full bg-white/10">
                                <Building2 className="w-3.5 h-3.5" />
                                {room.name}
                            </span>
                        )}
                    </div>

                    <div className="rounded-xl bg-rose-500/10 border border-rose-500/20 p-4 text-sm">
                        <p className="font-medium mb-1 text-rose-200">Welcome Back</p>
                        <p className="text-white/60 leading-relaxed">
                            Log in with the username and password provided by your dorm administrator.
                        </p>
                    </div>
                </div>

                {/* ================= FORM CARD ================= */}
                <div className="w-full max-w-md md:max-w-none bg-white flex flex-col md:justify-center md:px-12 md:py-10">
                    {/* Mobile header */}
                    <div className="h-[64px] bg-[#fff8fa] border-b border-[#f3e8eb] px-5 flex items-center justify-between md:hidden">
                        <div className="flex items-center gap-2">
                            <div className="w-8 h-8 rounded-lg bg-[#9d234d] flex items-center justify-center">
                                <Building2 className="w-4 h-4 text-white" />
                            </div>
                            <span className="font-semibold text-base text-[#9d234d]">DormEase</span>
                        </div>

                        <div className="flex items-center gap-3">
                            <span
                                className="w-9 h-9 rounded-full bg-[#f7f7f7] flex items-center justify-center"
                                aria-hidden="true"
                            >
                                <Bell className="w-[18px] h-[18px] text-gray-500" />
                            </span>
                            <span className="w-9 h-9 rounded-full bg-[#9d234d] flex items-center justify-center" aria-hidden="true">
                                <User className="w-[18px] h-[18px] text-white" />
                            </span>
                        </div>
                    </div>

                    {/* Content */}
                    <div className="px-5 md:px-0 pt-7 md:pt-0 pb-8 md:pb-0">
                        {room && (
                            <Link
                                href={`/portal/room/${room.id}`}
                                className="mb-4 inline-flex items-center gap-1.5 text-sm font-medium text-[#9d234d] hover:underline"
                            >
                                <ArrowLeft className="w-4 h-4" /> Back to {room.name}
                            </Link>
                        )}

                        {room && (
                            <div
                                className="rounded-2xl py-5 text-center text-white font-semibold mb-6"
                                style={{ background: 'linear-gradient(90deg, #a83258 0%, #5a1029 100%)' }}
                            >
                                {room.name}
                            </div>
                        )}

                        {room ? (
                            <div className="flex flex-col items-center text-center">
                                <div className="w-12 h-12 rounded-full bg-rose-50 text-[#9d234d] flex items-center justify-center mb-3">
                                    <Lock className="w-5 h-5" />
                                </div>
                                <h1 className="text-[25px] leading-tight font-semibold text-gray-900">Sign in to continue</h1>
                                <p className="mt-2 text-[15px] leading-6 text-gray-500">
                                    Log in to your DormEase account to report an issue or check your rent status for{' '}
                                    <span className="text-[#9d234d]">{room.name}</span>.
                                </p>
                            </div>
                        ) : (
                            <>
                                <h1 className="text-[25px] leading-tight font-semibold text-gray-900">Welcome Back!</h1>
                                <p className="mt-2 text-[15px] leading-6 text-gray-500">
                                    Sign in to access your DormEase Tenant portal.
                                </p>
                            </>
                        )}

                        {status && (
                            <p className="mt-4 rounded-lg bg-emerald-50 px-3 py-2.5 text-center text-sm font-medium text-emerald-600">
                                {status}
                            </p>
                        )}

                        {redirecting && (
                            <div className="mt-4 flex items-start gap-2 rounded-lg bg-neutral-100 p-3 text-xs text-neutral-600">
                                <Zap className="w-3.5 h-3.5 text-[#9d234d] shrink-0 mt-0.5" />
                                You will be automatically redirected to your requested action right after login.
                            </div>
                        )}

                        {/* ================= LOGIN FORM ================= */}
                        <form onSubmit={submit} className="mt-7 space-y-5">
                            {/* USERNAME */}
                            <div>
                                <label htmlFor="username" className="block text-[14px] font-semibold text-gray-800 mb-2">
                                    Username
                                </label>

                                <input
                                    id="username"
                                    name="username"
                                    type="text"
                                    autoFocus
                                    autoComplete="username"
                                    value={data.username}
                                    onChange={(e) => setData('username', e.target.value)}
                                    placeholder="Enter your username"
                                    className={`${inputBase} ${errors.username ? 'border-red-400' : 'border-[#9d234d]'}`}
                                />

                                <InputError message={errors.username} />
                            </div>

                            {/* PASSWORD */}
                            <div>
                                <label htmlFor="password" className="block text-[14px] font-semibold text-gray-800 mb-2">
                                    Password
                                </label>

                                <div className="relative">
                                    <input
                                        id="password"
                                        name="password"
                                        type={showPassword ? 'text' : 'password'}
                                        autoComplete="current-password"
                                        value={data.password}
                                        onChange={(e) => setData('password', e.target.value)}
                                        placeholder="Enter your password"
                                        className={`${inputBase} pr-12 ${errors.password ? 'border-red-400' : 'border-[#9d234d]'}`}
                                    />

                                    <button
                                        type="button"
                                        onClick={() => setShowPassword((prev) => !prev)}
                                        aria-label={showPassword ? 'Hide password' : 'Show password'}
                                        className="absolute right-4 top-1/2 -translate-y-1/2 text-gray-400 hover:text-gray-600"
                                    >
                                        {showPassword ? <Eye className="w-5 h-5" /> : <EyeOff className="w-5 h-5" />}
                                    </button>
                                </div>

                                <InputError message={errors.password} />
                            </div>

                            {/* REMEMBER ME */}
                            <div className="flex items-center justify-between">
                                <label className="flex items-center gap-2 cursor-pointer">
                                    <input
                                        type="checkbox"
                                        checked={data.remember}
                                        onChange={(e) => setData('remember', e.target.checked)}
                                        className="w-4 h-4 rounded border-gray-300 text-[#9d234d] focus:ring-[#9d234d]"
                                    />

                                    <span className="text-[12px] text-gray-500">Remember me</span>
                                </label>

                                <button
                                    type="button"
                                    onClick={() => setChatOpen(true)}
                                    className="text-[12px] text-[#9d234d] font-medium hover:underline"
                                >
                                    Need help?
                                </button>
                            </div>

                            {/* LOGIN BUTTON */}
                            <button
                                type="submit"
                                disabled={processing}
                                className={`w-full h-[45px] rounded-lg text-white text-[14px] font-semibold flex items-center justify-center gap-2 transition-all duration-200 ${
                                    processing ? 'bg-[#c38ca0] cursor-not-allowed' : 'bg-[#9d234d] hover:bg-[#861d41]'
                                }`}
                            >
                                {processing ? (
                                    <>
                                        <LoaderCircle className="w-4 h-4 animate-spin" />
                                        Signing in...
                                    </>
                                ) : (
                                    <>
                                        Sign In
                                        <ArrowRight className="w-4 h-4" />
                                    </>
                                )}
                            </button>
                        </form>

                        {/* ================= HELP ================= */}
                        <div className="mt-8 text-center">
                            <div className="flex items-center justify-center gap-1.5 text-gray-400">
                                <HelpCircle className="w-4 h-4" />

                                <span className="text-[12px]">Having trouble signing in?</span>
                            </div>

                            <button
                                type="button"
                                onClick={() => setChatOpen(true)}
                                className="mt-2 text-[12px] font-medium text-[#9d234d] hover:underline"
                            >
                                Contact Front Desk
                            </button>
                        </div>
                    </div>
                </div>
            </div>

            {/* ================= FRONT DESK AI CHAT ================= */}
            <FrontDeskChat open={chatOpen} onClose={() => setChatOpen(false)} />
        </div>
    );
}
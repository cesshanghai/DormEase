import { Head, Link, useForm } from '@inertiajs/react';
import {
    ArrowLeft,
    ArrowRight,
    Armchair,
    Building2,
    Camera,
    CheckCircle2,
    ClipboardList,
    Clock,
    Droplet,
    DoorOpen,
    Image as ImageIcon,
    Lightbulb,
    LoaderCircle,
    ShieldCheck,
    Sparkles,
    Wand2,
    Wrench,
    Zap,
} from 'lucide-react';
import { FormEventHandler, useEffect, useRef, useState } from 'react';

interface Submitted {
    room: string;
    category: string;
    ticket: string;
    status: string;
}

interface Report {
    request_id: number;
    ticket: string;
    category: string | null;
    priority: string | null;
    description: string;
    photo_url: string | null;
    status: string;
    room: string | null;
    assigned_to: string | null;
    created_at: string | null;
    resolved_at: string | null;
}

interface Props {
    room: string | null;
    categories: string[];
    submitted: Submitted | null;
    reports?: Report[];
    tab?: 'new' | 'reports';
}

const statusInfo: Record<string, { label: string; badge: string; Icon: typeof Clock }> = {
    pending: { label: 'Pending', badge: 'bg-amber-50 text-amber-600', Icon: Clock },
    in_progress: { label: 'In Progress', badge: 'bg-blue-50 text-blue-600', Icon: Wrench },
    resolved: { label: 'Fixed', badge: 'bg-emerald-50 text-emerald-600', Icon: CheckCircle2 },
};

const statusNote = (r: Report) => {
    if (r.status === 'resolved') return r.resolved_at ? `Fixed on ${r.resolved_at}` : 'This issue has been fixed.';
    if (r.status === 'in_progress') return r.assigned_to ? `${r.assigned_to} is working on this.` : 'A staff member is working on this.';
    return 'Waiting for the admin to assign a staff member.';
};

const categoryIcon: Record<string, typeof Droplet> = {
    Plumbing: Droplet,
    Electrical: Zap,
    Furniture: Armchair,
    Cleaning: Sparkles,
};

const MAX_DESC = 300;

/* ---------------------------------------------------------------------
   Offline fallback: used only if the /tenant/report/suggest request fails.
   Each keyword is matched at the START of a word, so "leak" also matches
   "leaks" / "leaking", and "light" matches "lights" (but not "flight").
   English and Tagalog words are both included. Add more words any time.
   --------------------------------------------------------------------- */
const CATEGORY_KEYWORDS: Record<string, string[]> = {
    Plumbing: [
        'plumb', 'faucet', 'leak', 'drip', 'pipe', 'toilet', 'flush', 'clog', 'drain', 'shower', 'sink', 'bidet',
        'water', 'tap', 'heater', 'sewer', 'overflow', 'flood', 'gripo', 'tulo', 'barado', 'inidoro', 'tubig', 'lababo',
    ],
    Electrical: [
        'electric', 'light', 'bulb', 'outlet', 'socket', 'switch', 'wiring', 'wire', 'power', 'breaker', 'fuse', 'spark',
        'short circuit', 'plug', 'extension', 'charger', 'aircon', 'air con', 'fan', 'blackout', 'brownout', 'voltage',
        'ilaw', 'kuryente', 'saksakan', 'kable', 'bentilador',
    ],
    Furniture: [
        'furniture', 'bed', 'mattress', 'chair', 'table', 'desk', 'cabinet', 'closet', 'wardrobe', 'drawer', 'shelf',
        'door', 'window', 'lock', 'hinge', 'knob', 'handle', 'curtain', 'broken', 'kama', 'kutson', 'upuan', 'mesa',
        'aparador', 'kabinet', 'pinto', 'bintana', 'kandado',
    ],
    Cleaning: [
        'clean', 'dirty', 'dirt', 'trash', 'garbage', 'rubbish', 'cockroach', 'roach', 'ant', 'rat', 'mice', 'mouse',
        'pest', 'insect', 'bug', 'mold', 'mould', 'smell', 'odor', 'odour', 'stink', 'stain', 'dust', 'sweep', 'mop',
        'basura', 'ipis', 'daga', 'langgam', 'surot', 'marumi', 'mabaho', 'amoy', 'linis', 'alikabok',
    ],
};

const escapeRegex = (s: string) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

function detectCategory(text: string, available: string[]): string | null {
    const lower = text.toLowerCase();
    if (!lower.trim()) return null;

    let best: string | null = null;
    let bestScore = 0;

    for (const category of available) {
        const words = CATEGORY_KEYWORDS[category];
        if (!words) continue;

        let score = 0;
        for (const w of words) {
            if (new RegExp(`(^|[^a-z0-9])${escapeRegex(w)}`, 'i').test(lower)) score++;
        }
        if (score > bestScore) {
            best = category;
            bestScore = score;
        }
    }

    return best;
}

// The room value may already read "Room 1", so avoid showing "Room Room 1".
const roomLabel = (room: string) => (/^room\b/i.test(room.trim()) ? room.trim() : `Room ${room}`);

export default function ReportIssue({ room, categories, submitted, reports = [], tab = 'new' }: Props) {
    const [view, setView] = useState<'new' | 'list'>(tab === 'reports' ? 'list' : 'new');
    const [step, setStep] = useState(1);
    const [preview, setPreview] = useState<string | null>(null);
    const [localError, setLocalError] = useState('');
    // true once the tenant taps a category themselves; auto-detect then stays out of the way
    const [manualCategory, setManualCategory] = useState(false);
    const [autoDetected, setAutoDetected] = useState(false);
    const [suggestSource, setSuggestSource] = useState<'ai' | 'rules' | null>(null);
    const cameraRef = useRef<HTMLInputElement>(null);
    const galleryRef = useRef<HTMLInputElement>(null);

    const { data, setData, post, processing, errors, reset } = useForm({
        photo: null as File | null,
        category: '',
        ai_suggested_category: '',
        description: '',
    });

    useEffect(() => {
        return () => {
            if (preview) URL.revokeObjectURL(preview);
        };
    }, [preview]);

    // Ask the server for a suggestion ~600ms after the resident stops typing.
    useEffect(() => {
        if (manualCategory) return;

        const text = data.description.trim();

        const apply = (category: string | null, source: 'ai' | 'rules' | null) => {
            setData((d) => ({ ...d, category: category ?? '', ai_suggested_category: category ?? '' }));
            setAutoDetected(!!category);
            setSuggestSource(category ? source : null);
            if (category) setLocalError('');
        };

        if (text.length < 10) {
            if (autoDetected) apply(null, null);
            return;
        }

        const controller = new AbortController();
        const timer = setTimeout(async () => {
            // Show the keyword suggestion right away, then upgrade it if the AI answers.
            const local = detectCategory(text, categories);
            if (local) apply(local, 'rules');

            try {
                const res = await fetch(`/tenant/report/suggest?description=${encodeURIComponent(text)}`, {
                    headers: { Accept: 'application/json' },
                    signal: controller.signal,
                });
                if (!res.ok) throw new Error('suggest failed');
                const json = await res.json();
                apply(json.category ?? null, json.source ?? null);
            } catch {
                // Server unreachable: the keyword suggestion shown above stays.
            }
        }, 600);

        return () => {
            clearTimeout(timer);
            controller.abort();
        };
    }, [data.description, manualCategory]); // eslint-disable-line react-hooks/exhaustive-deps

    const pickFile = (file: File | undefined) => {
        if (!file) return;
        if (file.size > 10 * 1024 * 1024) {
            setLocalError('Photo must be 10MB or smaller.');
            return;
        }
        setLocalError('');
        setData('photo', file);
        setPreview(URL.createObjectURL(file));
    };

    const goDetails = () => {
        if (!data.photo) return setLocalError('Please add a photo to continue.');
        setLocalError('');
        setStep(2);
    };

    const onDescriptionChange = (value: string) => {
        setData('description', value.slice(0, MAX_DESC));
    };

    const chooseCategory = (c: string) => {
        setManualCategory(true);
        setAutoDetected(false);
        setData('category', c);
        setLocalError('');
    };

    const submit: FormEventHandler = (e) => {
        e.preventDefault();
        if (!data.category) return setLocalError('Please choose a category.');
        setLocalError('');
        post('/tenant/report', {
            forceFormData: true,
            preserveScroll: true,
            onSuccess: () => {
                reset();
                setPreview(null);
                setStep(1);
                setManualCategory(false);
                setAutoDetected(false);
                setSuggestSource(null);
            },
        });
    };

    const done = !!submitted;
    const currentStep = done ? 3 : step;
    const serverError = errors.photo || errors.category || errors.description;
    const sizeMb = data.photo ? (data.photo.size / (1024 * 1024)).toFixed(1) : '0';

    const fileInputs = (
        <>
            <input
                ref={cameraRef}
                type="file"
                accept="image/*"
                capture="environment"
                className="hidden"
                onChange={(e) => pickFile(e.target.files?.[0])}
            />
            <input
                ref={galleryRef}
                type="file"
                accept="image/jpeg,image/png"
                className="hidden"
                onChange={(e) => pickFile(e.target.files?.[0])}
            />
        </>
    );

    return (
        <div className="min-h-screen md:h-screen md:overflow-hidden bg-white md:bg-neutral-50 flex md:items-center md:justify-center md:p-4">
            <Head title="Report an Issue | DormEase" />

            <div className="w-full md:max-w-3xl md:h-[680px] md:max-h-[calc(100vh-2rem)] md:grid md:grid-cols-[0.8fr_1.2fr] md:rounded-2xl md:overflow-hidden md:shadow-[0_8px_25px_rgba(0,0,0,0.12)] flex justify-center md:block">
                {/* Desktop side panel */}
                <div
                    className="hidden md:flex flex-col justify-between p-7 text-white"
                    style={{ background: 'linear-gradient(160deg, #2b0a12 0%, #5c1327 55%, #8a1c3b 100%)' }}
                >
                    <div>
                        <div className="flex items-center gap-2 mb-6">
                            <div className="w-9 h-9 rounded-lg bg-white/10 flex items-center justify-center">
                                <Building2 className="w-5 h-5 text-rose-300" />
                            </div>
                            <span className="font-semibold text-lg">DormEase</span>
                        </div>
                        <p className="text-sm text-white/50 mb-3">Resident Portal</p>
                        <h2 className="text-2xl font-semibold leading-snug mb-5">Report a maintenance issue in three quick steps.</h2>

                        <ol className="space-y-3">
                            {['Photo', 'Details', 'Submitted'].map((label, i) => {
                                const n = i + 1;
                                const finished = currentStep > n || (done && n === 3);
                                const active = !finished && currentStep === n;
                                return (
                                    <li key={label} className="flex items-center gap-3 text-sm">
                                        <span
                                            className={`w-7 h-7 rounded-full flex items-center justify-center text-xs font-semibold ${
                                                finished || active ? 'bg-white text-[#862846]' : 'bg-white/10 text-white/60'
                                            }`}
                                        >
                                            {finished ? '✓' : n}
                                        </span>
                                        <span className={active ? 'text-white font-medium' : 'text-white/60'}>{label}</span>
                                    </li>
                                );
                            })}
                        </ol>
                    </div>
                    <div className="rounded-xl bg-rose-500/10 border border-rose-500/20 p-4 text-sm">
                        <p className="font-medium mb-1 text-rose-200">{room ? roomLabel(room) : 'No room assigned'}</p>
                        <p className="text-white/60 leading-relaxed">Our maintenance team will review your report and assign someone.</p>
                    </div>
                </div>

                {/* Content */}
                <div className="w-full max-w-md md:max-w-none bg-white flex flex-col md:justify-start md:px-8 md:py-6 min-h-screen md:min-h-0 md:overflow-hidden">
                    <div className="px-5 md:px-0 pt-5 md:pt-0 flex items-center justify-between">
                        {step === 2 && !done ? (
                            <button type="button" onClick={() => setStep(1)} className="flex items-center gap-2 text-sm text-gray-800">
                                <ArrowLeft className="w-4 h-4" /> Report an Issue
                            </button>
                        ) : (
                            <Link href="/tenant/dashboard" className="flex items-center gap-2 text-sm text-gray-800">
                                <ArrowLeft className="w-4 h-4" /> Report an Issue
                            </Link>
                        )}
                        {view === 'new' && (
                            <span className="text-[10px] font-semibold px-2.5 py-1 rounded-full bg-rose-100 text-[#9d234d]">
                                STEP {currentStep} OF 3
                            </span>
                        )}
                    </div>

                    {/* Tabs: new report / my reports */}
                    <div className="px-5 md:px-0 mt-3 grid grid-cols-2 gap-1 rounded-xl bg-neutral-100 p-1 text-sm font-medium">
                        <button
                            type="button"
                            onClick={() => setView('new')}
                            className={`rounded-lg py-2 transition ${view === 'new' ? 'bg-white text-[#862846] shadow-sm' : 'text-gray-500'}`}
                        >
                            New Report
                        </button>
                        <button
                            type="button"
                            onClick={() => setView('list')}
                            className={`rounded-lg py-2 transition flex items-center justify-center gap-1.5 ${
                                view === 'list' ? 'bg-white text-[#862846] shadow-sm' : 'text-gray-500'
                            }`}
                        >
                            My Reports
                            {reports.length > 0 && (
                                <span className="text-[10px] px-1.5 py-0.5 rounded-full bg-rose-100 text-[#9d234d]">{reports.length}</span>
                            )}
                        </button>
                    </div>

                    {view === 'new' && (
                        <div className="px-5 md:px-0 mt-3">
                            <div className="h-1 rounded-full bg-neutral-200 overflow-hidden">
                                <div className="h-full bg-[#862846] transition-all" style={{ width: `${(currentStep / 3) * 100}%` }} />
                            </div>
                        </div>
                    )}

                    <div className="px-5 md:px-0 mt-4 md:mt-3 flex-1 flex flex-col pb-6 md:pb-0 md:min-h-0 md:overflow-y-auto">
                        {/* MY REPORTS */}
                        {view === 'list' && (
                            <div className="flex-1">
                                <h1 className="text-lg font-semibold text-gray-900">My Reports</h1>
                                <p className="mt-1 text-sm text-gray-500">Track the issues you reported and see when they are fixed.</p>

                                {reports.length === 0 ? (
                                    <div className="mt-6 flex flex-col items-center text-center rounded-2xl border border-dashed border-neutral-300 p-8">
                                        <ClipboardList className="w-8 h-8 text-gray-300" />
                                        <p className="mt-3 text-sm font-medium text-gray-700">No reports yet</p>
                                        <button
                                            type="button"
                                            onClick={() => setView('new')}
                                            className="mt-2 text-xs font-medium text-[#9d234d] hover:underline"
                                        >
                                            Report an issue
                                        </button>
                                    </div>
                                ) : (
                                    <ul className="mt-4 space-y-3">
                                        {reports.map((r) => {
                                            const info = statusInfo[r.status] ?? statusInfo.pending;
                                            const Icon = categoryIcon[r.category ?? ''] ?? Sparkles;
                                            return (
                                                <li key={r.request_id} className="rounded-2xl border border-neutral-200 p-3.5 text-sm">
                                                    <div className="flex items-start gap-3">
                                                        <div className="w-14 h-14 rounded-xl bg-neutral-100 overflow-hidden shrink-0 flex items-center justify-center">
                                                            {r.photo_url ? (
                                                                <img src={r.photo_url} alt="" className="w-full h-full object-cover" />
                                                            ) : (
                                                                <Icon className="w-5 h-5 text-gray-400" />
                                                            )}
                                                        </div>
                                                        <div className="flex-1 min-w-0">
                                                            <div className="flex items-center justify-between gap-2">
                                                                <p className="font-semibold text-gray-900 flex items-center gap-1.5">
                                                                    <Icon className="w-3.5 h-3.5 text-[#9d234d]" /> {r.category ?? 'General'}
                                                                </p>
                                                                <span className={`shrink-0 flex items-center gap-1 text-[11px] px-2.5 py-1 rounded-full ${info.badge}`}>
                                                                    <info.Icon className="w-3 h-3" /> {info.label}
                                                                </span>
                                                            </div>
                                                            <p className="text-[11px] text-gray-400 mt-0.5">
                                                                {r.ticket}
                                                                {r.created_at ? ` · ${r.created_at}` : ''}
                                                            </p>
                                                        </div>
                                                    </div>
                                                    <p className="mt-2.5 text-gray-600 line-clamp-2">{r.description}</p>
                                                    <p
                                                        className={`mt-2 text-xs rounded-lg px-3 py-2 ${
                                                            r.status === 'resolved' ? 'bg-emerald-50 text-emerald-700' : 'bg-neutral-100 text-gray-600'
                                                        }`}
                                                    >
                                                        {statusNote(r)}
                                                    </p>
                                                </li>
                                            );
                                        })}
                                    </ul>
                                )}
                            </div>
                        )}

                        {/* STEP 3: success */}
                        {view === 'new' && done && submitted && (
                            <div className="flex-1 flex flex-col">
                                <div className="flex flex-col items-center text-center pt-4">
                                    <div className="w-20 h-20 rounded-full bg-emerald-50 flex items-center justify-center">
                                        <div className="w-12 h-12 rounded-full bg-emerald-500 text-white flex items-center justify-center">
                                            <CheckCircle2 className="w-7 h-7" />
                                        </div>
                                    </div>
                                    <h1 className="mt-4 text-xl font-semibold text-gray-900">Report submitted!</h1>
                                    <p className="mt-1 text-sm text-gray-500">Your maintenance request has been recorded.</p>
                                </div>

                                <div className="mt-6 rounded-2xl border border-neutral-200 p-4 space-y-4 text-sm">
                                    <div className="flex justify-between">
                                        <span className="text-gray-500">Room</span>
                                        <span className="font-semibold text-gray-900">{roomLabel(submitted.room)}</span>
                                    </div>
                                    <div className="flex justify-between">
                                        <span className="text-gray-500">Category</span>
                                        <span className="font-medium text-[#9d234d]">{submitted.category}</span>
                                    </div>
                                    <div className="flex justify-between">
                                        <span className="text-gray-500">Ticket Number</span>
                                        <span className="font-semibold text-[#9d234d]">{submitted.ticket}</span>
                                    </div>
                                    <div className="flex justify-between items-center">
                                        <span className="text-gray-500">Status</span>
                                        <span className="text-[11px] px-2.5 py-1 rounded-full bg-amber-50 text-amber-600">● {submitted.status}</span>
                                    </div>
                                    <div className="flex items-start gap-2 rounded-lg bg-neutral-100 p-3 text-xs text-gray-600">
                                        <ShieldCheck className="w-4 h-4 text-[#9d234d] shrink-0" />
                                        Your dorm admin will review this and update you on the progress.
                                    </div>
                                </div>

                                <div className="mt-auto pt-6 space-y-2">
                                    <button
                                        type="button"
                                        onClick={() => setView('list')}
                                        className="w-full h-[48px] rounded-xl border border-[#862846] text-[#862846] text-sm font-semibold flex items-center justify-center gap-2"
                                    >
                                        <ClipboardList className="w-4 h-4" /> View My Reports
                                    </button>
                                    <Link
                                        href="/tenant/dashboard"
                                        className="w-full h-[48px] rounded-xl bg-[#862846] hover:bg-[#6f1f3a] text-white text-sm font-semibold flex items-center justify-center gap-2"
                                    >
                                        Back to Dashboard <ArrowRight className="w-4 h-4" />
                                    </Link>
                                </div>
                            </div>
                        )}

                        {/* STEPS 1 & 2 */}
                        {view === 'new' && !done && (
                            <>
                                <div
                                    className="rounded-2xl px-4 py-3.5 md:py-2.5 text-white flex items-center gap-3"
                                    style={{ background: 'linear-gradient(90deg, #862846 0%, #5a1029 100%)' }}
                                >
                                    <span className="w-9 h-9 rounded-lg bg-white/15 flex items-center justify-center">
                                        <DoorOpen className="w-4 h-4" />
                                    </span>
                                    <div>
                                        <p className="text-[9px] tracking-wide uppercase text-white/60">Residence context</p>
                                        <p className="text-sm font-semibold">
                                            {room ? `Reporting issue for ${roomLabel(room)}` : 'No room assigned yet'}
                                        </p>
                                    </div>
                                </div>

                                {!room ? (
                                    <p className="mt-6 text-sm text-gray-500">
                                        You are not assigned to a room yet. Please contact the front desk.
                                    </p>
                                ) : (
                                    <form onSubmit={submit} className="flex-1 flex flex-col">
                                        {step === 1 && (
                                            <div className="flex-1">
                                                <h1 className="mt-6 md:mt-4 text-[22px] md:text-lg font-semibold text-gray-900">Add Photo of the Issue</h1>
                                                <p className="mt-1 text-sm text-gray-500">
                                                    Please upload or capture a clear photo of the maintenance concern so our team can
                                                    evaluate it quickly.
                                                </p>

                                                <div className="mt-5 md:mt-3 rounded-2xl border border-neutral-200 bg-white p-6 md:p-4 text-center shadow-sm">
                                                    {preview ? (
                                                        <div>
                                                            <img src={preview} alt="Issue preview" className="mx-auto max-h-64 md:max-h-36 rounded-xl object-contain" />
                                                            <button
                                                                type="button"
                                                                onClick={() => galleryRef.current?.click()}
                                                                className="mt-3 text-xs font-medium text-[#9d234d] hover:underline"
                                                            >
                                                                Replace photo
                                                            </button>
                                                        </div>
                                                    ) : (
                                                        <>
                                                            <button
                                                                type="button"
                                                                onClick={() => galleryRef.current?.click()}
                                                                className="mx-auto w-14 h-14 rounded-full bg-rose-100 text-[#9d234d] flex items-center justify-center"
                                                                aria-label="Choose photo"
                                                            >
                                                                <Camera className="w-6 h-6" />
                                                            </button>
                                                            <p className="mt-3 text-sm font-semibold text-gray-900">
                                                                Tap to take a photo or choose from gallery
                                                            </p>
                                                            <p className="text-xs text-gray-400 mt-1">JPG, PNG supported (up to 10MB)</p>
                                                            <div className="mt-3 flex justify-center gap-2">
                                                                <button
                                                                    type="button"
                                                                    onClick={() => cameraRef.current?.click()}
                                                                    className="flex items-center gap-1 text-[11px] px-2.5 py-1 rounded-md bg-neutral-100 text-gray-600"
                                                                >
                                                                    <Camera className="w-3 h-3" /> Camera
                                                                </button>
                                                                <button
                                                                    type="button"
                                                                    onClick={() => galleryRef.current?.click()}
                                                                    className="flex items-center gap-1 text-[11px] px-2.5 py-1 rounded-md bg-neutral-100 text-gray-600"
                                                                >
                                                                    <ImageIcon className="w-3 h-3" /> Gallery
                                                                </button>
                                                            </div>
                                                        </>
                                                    )}
                                                    {fileInputs}
                                                </div>

                                                <div className="mt-4 md:mt-3 flex gap-2 rounded-xl bg-neutral-100 p-3 text-xs text-gray-600">
                                                    <Lightbulb className="w-4 h-4 text-[#9d234d] shrink-0" />
                                                    <div>
                                                        <p className="font-semibold text-gray-800">Helpful Tip</p>
                                                        Include sufficient lighting and capture both the problem area and its immediate
                                                        surroundings for accurate repairs.
                                                    </div>
                                                </div>
                                            </div>
                                        )}

                                        {step === 2 && (
                                            <div className="flex-1">
                                                {/* Photo attached */}
                                                <div className="mt-5 md:mt-3 flex items-center gap-3">
                                                    <div className="w-14 h-14 rounded-xl bg-neutral-100 overflow-hidden shrink-0">
                                                        {preview && <img src={preview} alt="" className="w-full h-full object-cover" />}
                                                    </div>
                                                    <div className="flex-1 min-w-0">
                                                        <p className="flex items-center gap-1 text-sm font-semibold text-gray-900">
                                                            <CheckCircle2 className="w-3.5 h-3.5 text-[#9d234d]" /> Photo attached
                                                        </p>
                                                        <p className="text-xs text-gray-400 truncate">
                                                            {data.photo?.name} · {sizeMb} MB
                                                        </p>
                                                        <button
                                                            type="button"
                                                            onClick={() => galleryRef.current?.click()}
                                                            className="text-xs font-medium text-[#9d234d] hover:underline"
                                                        >
                                                            Change
                                                        </button>
                                                    </div>
                                                    <button
                                                        type="button"
                                                        onClick={() => cameraRef.current?.click()}
                                                        className="w-9 h-9 rounded-full bg-neutral-100 flex items-center justify-center text-gray-600"
                                                        aria-label="Retake photo"
                                                    >
                                                        <Camera className="w-4 h-4" />
                                                    </button>
                                                    {fileInputs}
                                                </div>

                                                <hr className="my-5 md:my-3 border-neutral-200" />

                                                <div className="flex items-center justify-between">
                                                    <p className="flex items-center gap-1.5 text-sm font-semibold text-gray-800">
                                                        <Sparkles className="w-4 h-4 text-[#9d234d]" /> What does this look like?
                                                    </p>
                                                    {autoDetected && data.category && (
                                                        <span className="flex items-center gap-1 text-[11px] px-2 py-0.5 rounded-full bg-rose-100 text-[#9d234d]">
                                                            <Wand2 className="w-3 h-3" /> {suggestSource === 'ai' ? 'AI suggested' : 'Auto-detected'}
                                                        </span>
                                                    )}
                                                </div>
                                                <div className="mt-3 grid grid-cols-2 gap-2">
                                                    {categories.map((c) => {
                                                        const Icon = categoryIcon[c] ?? Sparkles;
                                                        const selected = data.category === c;
                                                        return (
                                                            <button
                                                                key={c}
                                                                type="button"
                                                                onClick={() => chooseCategory(c)}
                                                                className={`flex items-center justify-center gap-2 py-3 md:py-2 rounded-xl text-sm font-medium transition ${
                                                                    selected ? 'bg-[#862846] text-white' : 'bg-neutral-100 text-gray-600'
                                                                }`}
                                                            >
                                                                <Icon className="w-4 h-4" /> {c}
                                                                {selected && <CheckCircle2 className="w-3.5 h-3.5" />}
                                                            </button>
                                                        );
                                                    })}
                                                </div>

                                                <div className="mt-5 md:mt-3 flex items-center justify-between">
                                                    <label htmlFor="desc" className="text-sm font-semibold text-gray-800">
                                                        Description (Optional)
                                                    </label>
                                                    <span className="text-[11px] text-gray-400">{roomLabel(room)}</span>
                                                </div>
                                                <textarea
                                                    id="desc"
                                                    value={data.description}
                                                    onChange={(e) => onDescriptionChange(e.target.value)}
                                                    rows={3}
                                                    placeholder="e.g. The bathroom faucet is continuously dripping and won't turn off tightly."
                                                    className="mt-2 w-full rounded-xl bg-neutral-100 border border-transparent px-4 py-3 text-sm focus:bg-white focus:outline-none focus:border-[#9d234d]"
                                                />
                                                <div className="flex items-start justify-between gap-3">
                                                    <p className="text-[11px] text-gray-400">
                                                        Tip: type the problem and we'll pick the category for you. You can still change it.
                                                    </p>
                                                    <p className="shrink-0 text-right text-[11px] text-gray-400">
                                                        {data.description.length} / {MAX_DESC}
                                                    </p>
                                                </div>
                                            </div>
                                        )}

                                        {(localError || serverError) && <p className="mt-4 text-sm text-red-500">{localError || serverError}</p>}

                                        <div className="mt-6 md:mt-4">
                                            {step === 1 ? (
                                                <>
                                                    <button
                                                        type="button"
                                                        onClick={goDetails}
                                                        className="w-full h-[48px] rounded-xl bg-[#862846] hover:bg-[#6f1f3a] text-white text-sm font-semibold flex items-center justify-center gap-2"
                                                    >
                                                        Continue to Details <ArrowRight className="w-4 h-4" />
                                                    </button>
                                                    <p className="mt-3 text-center text-xs text-gray-400">Upload a photo to continue</p>
                                                </>
                                            ) : (
                                                <button
                                                    type="submit"
                                                    disabled={processing}
                                                    className="w-full h-[48px] rounded-xl bg-[#862846] hover:bg-[#6f1f3a] text-white text-sm font-semibold flex items-center justify-center gap-2 disabled:opacity-60"
                                                >
                                                    {processing ? (
                                                        <>
                                                            <LoaderCircle className="w-4 h-4 animate-spin" /> Submitting...
                                                        </>
                                                    ) : (
                                                        <>
                                                            Submit Report <ArrowRight className="w-4 h-4" />
                                                        </>
                                                    )}
                                                </button>
                                            )}
                                        </div>
                                    </form>
                                )}
                            </>
                        )}

                        <p className="mt-6 md:mt-3 text-center text-[11px] text-gray-400">A simpler, smarter way to run a dormitory</p>
                    </div>
                </div>
            </div>
        </div>
    );
}
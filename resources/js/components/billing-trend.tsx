import { useState } from 'react';

export interface TrendPoint {
    label: string;
    billed: number;
    collected: number;
}

interface BillingTrendProps {
    data: TrendPoint[];
    format: (n: number) => string;
}

const W = 520;
const H = 220;
const PAD = { top: 16, right: 16, bottom: 28, left: 48 };

function niceMax(v: number) {
    if (v <= 0) return 1000;
    const pow = Math.pow(10, Math.floor(Math.log10(v)));
    const n = v / pow;
    const step = n <= 1 ? 1 : n <= 2 ? 2 : n <= 5 ? 5 : 10;
    return step * pow;
}

export default function BillingTrend({ data, format }: BillingTrendProps) {
    const [hover, setHover] = useState<number | null>(null);

    const innerW = W - PAD.left - PAD.right;
    const innerH = H - PAD.top - PAD.bottom;
    const max = niceMax(Math.max(...data.map((d) => Math.max(d.billed, d.collected)), 0));
    const ticks = [0, 0.25, 0.5, 0.75, 1].map((t) => t * max);

    const x = (i: number) => PAD.left + (data.length === 1 ? innerW / 2 : (i / (data.length - 1)) * innerW);
    const y = (v: number) => PAD.top + innerH - (v / max) * innerH;
    const line = (key: 'billed' | 'collected') => data.map((d, i) => `${i === 0 ? 'M' : 'L'}${x(i)},${y(d[key])}`).join(' ');

    const short = (n: number) => (n >= 1000 ? `${n / 1000}k` : String(n));
    const active = hover !== null ? data[hover] : null;

    return (
        <div>
            <div className="flex items-center gap-4 text-xs text-neutral-500 mb-2">
                <span className="flex items-center gap-1.5">
                    <span className="w-4 border-t-2 border-dashed border-neutral-400" /> Billed
                </span>
                <span className="flex items-center gap-1.5">
                    <span className="w-4 border-t-2 border-[#862846]" /> Collected
                </span>
            </div>

            <div className="relative">
                <svg viewBox={`0 0 ${W} ${H}`} className="w-full h-auto" role="img" aria-label="Billed versus collected per month">
                    {ticks.map((t) => (
                        <g key={t}>
                            <line x1={PAD.left} x2={W - PAD.right} y1={y(t)} y2={y(t)} stroke="#f0f0f0" />
                            <text x={PAD.left - 8} y={y(t) + 4} textAnchor="end" fontSize="10" fill="#a3a3a3">
                                {short(t)}
                            </text>
                        </g>
                    ))}

                    {data.map((d, i) => (
                        <text key={d.label + i} x={x(i)} y={H - 8} textAnchor="middle" fontSize="10" fill="#a3a3a3">
                            {d.label}
                        </text>
                    ))}

                    <path d={line('billed')} fill="none" stroke="#a3a3a3" strokeWidth="2" strokeDasharray="5 4" />
                    <path d={line('collected')} fill="none" stroke="#862846" strokeWidth="2.5" strokeLinejoin="round" />

                    {data.map((d, i) => (
                        <g key={i}>
                            <circle cx={x(i)} cy={y(d.billed)} r="3" fill="#fff" stroke="#a3a3a3" strokeWidth="2" />
                            <circle cx={x(i)} cy={y(d.collected)} r={hover === i ? 5 : 3.5} fill="#862846" />
                            <rect
                                x={x(i) - innerW / Math.max(data.length, 1) / 2}
                                y={PAD.top}
                                width={innerW / Math.max(data.length, 1)}
                                height={innerH}
                                fill="transparent"
                                onMouseEnter={() => setHover(i)}
                                onMouseLeave={() => setHover(null)}
                            />
                        </g>
                    ))}
                </svg>

                {active && hover !== null && (
                    <div
                        className="absolute -translate-x-1/2 -translate-y-full bg-white border border-neutral-200 shadow-md rounded-lg px-3 py-2 text-xs pointer-events-none"
                        style={{ left: `${(x(hover) / W) * 100}%`, top: `${(Math.min(y(active.billed), y(active.collected)) / H) * 100}%` }}
                    >
                        <p className="font-medium text-neutral-900 mb-0.5">{active.label}</p>
                        <p className="text-neutral-500">Billed: {format(active.billed)}</p>
                        <p className="text-[#862846]">Collected: {format(active.collected)}</p>
                    </div>
                )}
            </div>

            {data.length < 3 && (
                <p className="text-xs text-neutral-400 mt-2">Lalawak ang trend na ito habang dumadami ang buwan ng data.</p>
            )}
        </div>
    );
}
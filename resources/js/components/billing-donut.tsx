import { useState } from 'react';

export interface DonutSegment {
    key: string;
    label: string;
    value: number;
    color: string; // hex color used for the SVG stroke
    dot: string; // tailwind bg class for the legend dot
}

interface BillingDonutProps {
    segments: DonutSegment[];
    target: number;
    format: (n: number) => string;
}

const SIZE = 180;
const STROKE = 22;
const RADIUS = (SIZE - STROKE) / 2;
const CIRCUMFERENCE = 2 * Math.PI * RADIUS;

export default function BillingDonut({ segments, target, format }: BillingDonutProps) {
    const [active, setActive] = useState<string | null>(null);

    const total = segments.reduce((sum, s) => sum + s.value, 0);
    const paid = segments.find((s) => s.key === 'paid')?.value ?? 0;
    const collectedPct = target > 0 ? Math.round((paid / target) * 100) : 0;
    const activeSegment = segments.find((s) => s.key === active);

    // Build arcs only for segments that have a value (0 amounts are hidden from the ring)
    let offset = 0;
    const arcs = segments
        .filter((s) => s.value > 0)
        .map((s) => {
            const length = total > 0 ? (s.value / total) * CIRCUMFERENCE : 0;
            const arc = { ...s, length, offset };
            offset += length;
            return arc;
        });

    return (
        <div className="flex flex-col md:flex-row items-center gap-8">
            {/* Donut */}
            <div className="relative shrink-0" style={{ width: SIZE, height: SIZE }}>
                <svg
                    width={SIZE}
                    height={SIZE}
                    viewBox={`0 0 ${SIZE} ${SIZE}`}
                    role="img"
                    aria-label={`Collected ${format(paid)} of ${format(target)}`}
                    className="-rotate-90"
                >
                    <circle cx={SIZE / 2} cy={SIZE / 2} r={RADIUS} fill="none" stroke="#f5f5f5" strokeWidth={STROKE} />
                    {arcs.map((a) => (
                        <circle
                            key={a.key}
                            cx={SIZE / 2}
                            cy={SIZE / 2}
                            r={RADIUS}
                            fill="none"
                            stroke={a.color}
                            strokeWidth={active === a.key ? STROKE + 4 : STROKE}
                            strokeDasharray={`${Math.max(a.length - 2, 0)} ${CIRCUMFERENCE}`}
                            strokeDashoffset={-a.offset}
                            className="transition-all duration-200 cursor-pointer"
                            onMouseEnter={() => setActive(a.key)}
                            onMouseLeave={() => setActive(null)}
                        />
                    ))}
                </svg>

                <div className="absolute inset-0 flex flex-col items-center justify-center text-center pointer-events-none">
                    {activeSegment ? (
                        <>
                            <p className="text-xs text-neutral-500 px-4 leading-tight">{activeSegment.label}</p>
                            <p className="text-lg font-semibold text-neutral-900">{format(activeSegment.value)}</p>
                        </>
                    ) : (
                        <>
                            <p className="text-2xl font-semibold text-neutral-900">{collectedPct}%</p>
                            <p className="text-xs text-neutral-500">Collected</p>
                        </>
                    )}
                </div>
            </div>

            {/* Legend */}
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-x-10 gap-y-4 flex-1 w-full text-sm">
                {segments.map((s) => {
                    const pct = target > 0 ? Math.round((s.value / target) * 100) : 0;
                    return (
                        <div
                            key={s.key}
                            className="flex items-center gap-2"
                            onMouseEnter={() => s.value > 0 && setActive(s.key)}
                            onMouseLeave={() => setActive(null)}
                        >
                            <span className={`w-2.5 h-2.5 rounded-full shrink-0 ${s.dot}`} />
                            <div>
                                <p className="text-neutral-500 text-xs">
                                    {s.label} ({pct}%)
                                </p>
                                <p className="font-medium text-neutral-900">{format(s.value)}</p>
                            </div>
                        </div>
                    );
                })}
            </div>
        </div>
    );
}
import { useEffect, useState } from 'react';

const base =
    'w-full h-11 rounded-xl border border-neutral-300 bg-white px-3.5 text-sm text-neutral-800 placeholder:text-neutral-400 focus:outline-none focus:border-[#862846]';

const OTHER = '__other__';

/** A dropdown of choices, plus "Other" which reveals a text box. */
export function SelectOrOther({
    options,
    placeholder,
    onChange,
}: {
    options: string[];
    placeholder: string;
    onChange: (value: string) => void;
}) {
    const [choice, setChoice] = useState('');
    const [other, setOther] = useState('');

    return (
        <div className="space-y-2">
            <select
                className={base}
                value={choice}
                onChange={(e) => {
                    setChoice(e.target.value);
                    onChange(e.target.value === OTHER ? other : e.target.value);
                }}
            >
                <option value="">{placeholder}</option>
                {options.map((o) => (
                    <option key={o} value={o}>
                        {o}
                    </option>
                ))}
                <option value={OTHER}>Other (type it in)</option>
            </select>
            {choice === OTHER && (
                <input
                    className={base}
                    value={other}
                    onChange={(e) => {
                        setOther(e.target.value);
                        onChange(e.target.value);
                    }}
                    placeholder="Type here"
                />
            )}
        </div>
    );
}

interface Geo {
    code: string;
    name: string;
    isRegion?: boolean;
}

const getList = async (url: string): Promise<Geo[]> => {
    const res = await fetch(url, { headers: { Accept: 'application/json' } });
    if (!res.ok) throw new Error('Request failed');
    return res.json();
};

/**
 * Province > City/Municipality > Barangay dropdowns (+ street). Reports one combined
 * address string, or '' until the barangay is chosen. If the lists can't be loaded
 * (no internet), it falls back to a plain text box.
 */
export function AddressPicker({ onChange }: { onChange: (address: string) => void }) {
    const [provinces, setProvinces] = useState<Geo[]>([]);
    const [cities, setCities] = useState<Geo[]>([]);
    const [barangays, setBarangays] = useState<Geo[]>([]);
    const [province, setProvince] = useState<Geo | null>(null);
    const [city, setCity] = useState<Geo | null>(null);
    const [barangay, setBarangay] = useState<Geo | null>(null);
    const [street, setStreet] = useState('');
    const [loading, setLoading] = useState<'' | 'provinces' | 'cities' | 'barangays'>('provinces');
    const [failed, setFailed] = useState(false);

    useEffect(() => {
        getList('/portal/psgc/provinces')
            .then(setProvinces)
            .catch(() => setFailed(true))
            .finally(() => setLoading(''));
    }, []);

    const commit = (p: Geo | null, c: Geo | null, b: Geo | null, s: string) =>
        onChange(c && b ? [s.trim(), b.name, c.name, p?.name].filter(Boolean).join(', ') : '');

    const pickProvince = async (code: string) => {
        const p = provinces.find((x) => x.code === code) ?? null;
        setProvince(p);
        setCity(null);
        setBarangay(null);
        setCities([]);
        setBarangays([]);
        commit(p, null, null, street);
        if (!p) return;
        setLoading('cities');
        try {
            setCities(await getList(`/portal/psgc/cities?province=${p.code}${p.isRegion ? '&region=1' : ''}`));
        } catch {
            setFailed(true);
        } finally {
            setLoading('');
        }
    };

    const pickCity = async (code: string) => {
        const c = cities.find((x) => x.code === code) ?? null;
        setCity(c);
        setBarangay(null);
        setBarangays([]);
        commit(province, c, null, street);
        if (!c) return;
        setLoading('barangays');
        try {
            setBarangays(await getList(`/portal/psgc/barangays?city=${c.code}`));
        } catch {
            setFailed(true);
        } finally {
            setLoading('');
        }
    };

    const pickBarangay = (code: string) => {
        const b = barangays.find((x) => x.code === code) ?? null;
        setBarangay(b);
        commit(province, city, b, street);
    };

    if (failed) {
        return (
            <input
                className={base}
                placeholder="Street, Barangay, City, Province"
                onChange={(e) => onChange(e.target.value)}
            />
        );
    }

    return (
        <div className="space-y-2">
            <select className={base} value={province?.code ?? ''} onChange={(e) => pickProvince(e.target.value)}>
                <option value="">{loading === 'provinces' ? 'Loading provinces...' : 'Select province'}</option>
                {provinces.map((p) => (
                    <option key={p.code} value={p.code}>
                        {p.name}
                    </option>
                ))}
            </select>
            <select className={base} value={city?.code ?? ''} onChange={(e) => pickCity(e.target.value)} disabled={!province}>
                <option value="">{loading === 'cities' ? 'Loading...' : 'City / Municipality'}</option>
                {cities.map((c) => (
                    <option key={c.code} value={c.code}>
                        {c.name}
                    </option>
                ))}
            </select>
            <select className={base} value={barangay?.code ?? ''} onChange={(e) => pickBarangay(e.target.value)} disabled={!city}>
                <option value="">{loading === 'barangays' ? 'Loading...' : 'Barangay'}</option>
                {barangays.map((b) => (
                    <option key={b.code} value={b.code}>
                        {b.name}
                    </option>
                ))}
            </select>
            <input
                className={base}
                value={street}
                onChange={(e) => {
                    setStreet(e.target.value);
                    commit(province, city, barangay, e.target.value);
                }}
                placeholder="Street / Purok / House no. (optional)"
            />
        </div>
    );
}
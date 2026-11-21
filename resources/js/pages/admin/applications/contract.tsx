import { BUILDING_ADDRESS, BUILDING_NAME, REMINDERS, RuleBlocks, RuleList } from '@/components/contract-rules';
import { Head, Link } from '@inertiajs/react';
import { ArrowLeft, Printer } from 'lucide-react';
import { ReactNode } from 'react';

interface Props {
    application: {
        reference: string;
        status: string;
        formal_name: string;
        gender: string;
        age: number;
        birth_date: string | null;
        mobile_number: string;
        address: string;
        father_name: string | null;
        father_contact: string | null;
        mother_maiden_name: string | null;
        mother_contact: string | null;
        medical_conditions: string | null;
        room_number: string | null;
        deposit: number | null;
        course: string | null;
        school: string | null;
    };
}

function Line({ label, value, className = '' }: { label: string; value?: ReactNode; className?: string }) {
    return (
        <div className={`flex items-end gap-2 ${className}`}>
            <span className="font-bold whitespace-nowrap">{label}</span>
            <span className="flex-1 border-b border-black min-h-[1.25rem] px-1">{value}</span>
        </div>
    );
}

export default function Contract({ application: a }: Props) {
    const deposit = a.deposit !== null ? `₱${a.deposit.toLocaleString('en-PH', { minimumFractionDigits: 2 })}` : '';

    return (
        <div className="min-h-screen bg-neutral-100 print:bg-white">
            <Head title={`Contract · ${a.formal_name}`} />

            {/* Screen-only toolbar */}
            <div className="print:hidden sticky top-0 z-10 bg-white border-b border-neutral-200">
                <div className="max-w-[210mm] mx-auto px-4 py-3 flex items-center justify-between">
                    <Link href="/admin/applications" className="flex items-center gap-1.5 text-sm text-neutral-700">
                        <ArrowLeft className="w-4 h-4" /> Back to applications
                    </Link>
                    <button
                        onClick={() => window.print()}
                        className="flex items-center gap-1.5 px-4 py-2 rounded-lg text-white text-sm font-medium"
                        style={{ background: 'linear-gradient(90deg, #b3395a 0%, #862846 100%)' }}
                    >
                        <Printer className="w-4 h-4" /> Print contract
                    </button>
                </div>
            </div>

            <style>{`@page { size: A4; margin: 14mm; }`}</style>

            <div className="max-w-[210mm] mx-auto py-6 space-y-6 print:py-0 print:space-y-0 text-black">
                {/* Page 1: Rules and Regulations */}
                <div className="bg-white shadow p-[14mm] print:shadow-none print:p-0 print:break-after-page">
                    <div className="text-center mb-5">
                        <p className="font-bold text-sm">{BUILDING_NAME}</p>
                        <p className="font-bold text-sm">{BUILDING_ADDRESS}</p>
                        <p className="font-bold text-sm mt-3">RULES AND REGULATIONS</p>
                    </div>
                    <RuleBlocks size="text-[11.5px]" />
                </div>

                {/* Page 2: Reminders + Tenant Information Sheet */}
                <div className="bg-white shadow p-[14mm] print:shadow-none print:p-0">
                    <h3 className="font-bold text-[12px] mb-2">IMPORTANT BOARDING HOUSE REMINDERS</h3>
                    <RuleList items={REMINDERS} size="text-[10.5px]" />

                    <h3 className="font-bold text-[12px] text-center mt-5 mb-3">TENANT INFORMATION SHEET</h3>
                    <div className="space-y-2 text-[11.5px]">
                        <Line label="Full Name (Last, First, Middle Name):" value={a.formal_name} />
                        <div className="grid grid-cols-[1fr_0.6fr_1.4fr_1.6fr] gap-4">
                            <Line label="Gender:" value={a.gender} />
                            <Line label="Age:" value={a.age} />
                            <Line label="Date of Birth:" value={a.birth_date} />
                            <Line label="Mobile Number:" value={a.mobile_number} />
                        </div>
                        <Line label="Permanent Home Address:" value={a.address} />
                        <div className="grid grid-cols-[1.7fr_1fr] gap-4">
                            <Line label="Full Name of Father:" value={a.father_name} />
                            <Line label="Contact Number:" value={a.father_contact} />
                        </div>
                        <div className="grid grid-cols-[1.7fr_1fr] gap-4">
                            <Line label="Mother's Maiden Name:" value={a.mother_maiden_name} />
                            <Line label="Contact Number:" value={a.mother_contact} />
                        </div>
                        <div className="grid grid-cols-2 gap-4">
                            <Line label="Medical Conditions:" value={a.medical_conditions} />
                            <Line label="Assigned Floor/Room Number:" value={a.room_number} />
                        </div>
                        <div className="grid grid-cols-2 gap-4">
                            <Line label="Deposit:" value={deposit} />
                            <Line label="Course:" value={a.course} />
                        </div>
                        <Line label="School:" value={a.school} />
                    </div>

                    <p className="font-bold text-[11.5px] mt-8">Agreed By:</p>
                    <div className="grid grid-cols-2 gap-16 mt-12 text-[11.5px]">
                        <div>
                            <div className="border-b border-black text-center pb-0.5 min-h-[1.25rem]">{a.formal_name}</div>
                            <p className="font-bold mt-1">Tenant Signature Over Printed Name</p>
                        </div>
                        <div>
                            <div className="border-b border-black min-h-[1.25rem]" />
                            <p className="font-bold mt-1">Management Signature Over Printed Name</p>
                        </div>
                    </div>

                    <p className="text-[9px] text-neutral-500 mt-6 text-right">Ref. {a.reference}</p>
                </div>
            </div>
        </div>
    );
}

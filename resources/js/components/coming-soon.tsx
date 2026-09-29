import AdminLayout from '@/layouts/admin-layout';
import { Head } from '@inertiajs/react';
import { Construction } from 'lucide-react';

export default function ComingSoon({ title }: { title: string }) {
    return (
        <AdminLayout breadcrumb={title}>
            <Head title={title} />
            <div className="h-[60vh] flex flex-col items-center justify-center text-center">
                <div className="w-14 h-14 rounded-full bg-[#862846]/10 flex items-center justify-center mb-4">
                    <Construction className="w-6 h-6 text-[#862846]" />
                </div>
                <h2 className="text-lg font-semibold text-neutral-900">{title}</h2>
                <p className="text-sm text-neutral-500 mt-1">This section is coming soon.</p>
            </div>
        </AdminLayout>
    );
}
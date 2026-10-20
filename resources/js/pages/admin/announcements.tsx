export type Announcement = {
    id: number;
    title: string;
    message: string;
    posted_at: string | null;
};

export default function AnnouncementsCard({ announcements = [] }: { announcements?: Announcement[] }) {
    return (
        <div className="rounded-xl border bg-white p-5">
            <h3 className="mb-3 font-semibold">Announcements</h3>

            {announcements.length === 0 ? (
                <p className="py-6 text-center text-sm text-muted-foreground">No announcements yet.</p>
            ) : (
                <ul className="space-y-3">
                    {announcements.map((a) => (
                        <li key={a.id} className="rounded-lg border p-3">
                            <p className="font-medium">{a.title}</p>
                            <p className="text-sm text-muted-foreground">{a.message}</p>
                            {a.posted_at && (
                                <p className="mt-1 text-xs text-muted-foreground">
                                    {new Date(a.posted_at).toLocaleString()}
                                </p>
                            )}
                        </li>
                    ))}
                </ul>
            )}
        </div>
    );
}
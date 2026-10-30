<?php

namespace App\Http\Controllers\Admin;

use App\Http\Controllers\Controller;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Inertia\Inertia;

class SettingsController extends Controller
{
    private const KEY = 'authorized_signature';

    // Gamit ng Settings page AT ng Payments page (receipts).
    public static function signature(): ?string
    {
        return DB::table('settings')->where('key', self::KEY)->value('value');
    }

    public function index()
    {
        return Inertia::render('admin/settings', [
            'signature' => self::signature(),
            'status' => session('status'),
        ]);
    }

    public function updateSignature(Request $request)
    {
        $request->validate([
            'signature' => ['required', 'string', 'starts_with:data:image/png;base64,', 'max:500000'],
        ]);

        DB::table('settings')->updateOrInsert(
            ['key' => self::KEY],
            ['value' => $request->signature, 'created_at' => now(), 'updated_at' => now()]
        );

        return back()->with('status', 'Authorized signature updated.');
    }

    public function removeSignature()
    {
        DB::table('settings')->where('key', self::KEY)->delete();

        return back()->with('status', 'Authorized signature removed.');
    }
}
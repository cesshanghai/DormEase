<?php

namespace App\Http\Controllers\Admin;

use App\Http\Controllers\Controller;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Http;

class PsgcController extends Controller
{
    private const BASE = 'https://psgc.gitlab.io/api';

    // National Capital Region has no provinces, so it is offered as one entry.
    private const NCR_CODE = '130000000';

    public function provinces(): JsonResponse
    {
        $list = $this->load('/provinces/');
        if ($list === null) {
            return response()->json([], 502);
        }

        $list[] = ['code' => self::NCR_CODE, 'name' => 'Metro Manila (NCR)', 'isRegion' => true];
        usort($list, fn ($a, $b) => strnatcasecmp($a['name'], $b['name']));

        return response()->json($list);
    }

    public function cities(Request $request): JsonResponse
    {
        $code = (string) $request->query('province');
        if (! preg_match('/^\d{9,10}$/', $code)) {
            return response()->json([], 422);
        }

        $path = $request->boolean('region')
            ? "/regions/{$code}/cities-municipalities/"
            : "/provinces/{$code}/cities-municipalities/";

        $list = $this->load($path);

        return $list === null ? response()->json([], 502) : response()->json($list);
    }

    public function barangays(Request $request): JsonResponse
    {
        $code = (string) $request->query('city');
        if (! preg_match('/^\d{9,10}$/', $code)) {
            return response()->json([], 422);
        }

        $list = $this->load("/cities-municipalities/{$code}/barangays/");

        return $list === null ? response()->json([], 502) : response()->json($list);
    }

    /** Fetch a list from PSGC, keep only code + name, sort A-Z, cache it. Returns null on failure. */
    private function load(string $path): ?array
    {
        $key = 'psgc:' . md5($path);

        $cached = Cache::get($key);
        if (is_array($cached)) {
            return $cached;
        }

        try {
            $res = Http::timeout(20)->acceptJson()->get(self::BASE . $path);
        } catch (\Throwable $e) {
            return null;
        }

        if (! $res->successful() || ! is_array($res->json())) {
            return null;
        }

        $list = collect($res->json())
            ->filter(fn ($i) => is_array($i) && ! empty($i['code']) && ! empty($i['name']))
            ->map(fn ($i) => ['code' => (string) $i['code'], 'name' => (string) $i['name']])
            ->sortBy('name', SORT_NATURAL | SORT_FLAG_CASE)
            ->values()
            ->all();

        Cache::put($key, $list, now()->addDays(30));

        return $list;
    }
}
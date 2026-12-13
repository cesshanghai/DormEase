<?php

namespace App\Support;

use Carbon\Carbon;

/**
 * Billing rules in one place. Save as app/Support/Billing.php
 *
 * Rule: a tenant does not pay for the month they move in (unless they move in
 * on the 1st). Their first bill is the full rent, due on the 1st of next month.
 */
class Billing
{
    /** Is a bill owed for the month of $ref? False if the tenant moves in after the 1st of that month. */
    public static function isBillable($moveIn, ?Carbon $ref = null): bool
    {
        $monthStart = ($ref ?? now())->copy()->startOfMonth();

        if (! $moveIn) {
            return true;
        }

        return Carbon::parse($moveIn)->startOfDay()->lte($monthStart);
    }

    /**
     * Due date of the tenant's bill for the billing period that applies at $ref:
     * the 1st of this month, or the 1st of next month for a tenant who just moved in.
     */
    public static function dueDate($moveIn, ?Carbon $ref = null): Carbon
    {
        $monthStart = ($ref ?? now())->copy()->startOfMonth();

        return self::isBillable($moveIn, $monthStart) ? $monthStart : $monthStart->copy()->addMonth();
    }

    /** Grace period: no rent penalty up to this many days after the due date (4 days = through the 5th, for a bill due on the 1st). */
    public const GRACE_DAYS = 4;

    /** Rent penalty for the first stretch after the grace period (up to 15 days after the due date). */
    public const LATE_FEE_FIRST = 100.00;

    /** Extra rent penalty once the cutoff passes (more than 15 days after the due date). */
    public const LATE_FEE_CUTOFF = 50.00;

    /** Utilities (electricity and water): penalty after the 15th, and again after the 30th. */
    public const UTILITY_FEE_FIRST = 50.00;
    public const UTILITY_FEE_CUTOFF = 50.00;

    /**
     * Late penalty from the house rules, worked out automatically.
     * $type is 'rent', 'electricity' or 'water'.
     */
    public static function lateFee($dueDate, $paidOn, string $type = 'rent'): float
    {
        return $type === 'rent'
            ? self::rentLateFee($dueDate, $paidOn)
            : self::utilityLateFee($dueDate, $paidOn);
    }

    /**
     *  - paid within the grace period (up to the 5th) ... 0
     *  - 6 to 15 days after the due date ................ 100
     *  - more than 15 days after the due date (cutoff) .. 100 + 50 = 150
     */
    public static function rentLateFee($dueDate, $paidOn): float
    {
        $due = Carbon::parse($dueDate)->startOfDay();
        $paid = Carbon::parse($paidOn)->startOfDay();

        $daysLate = (int) $due->diffInDays($paid, false);

        if ($daysLate <= self::GRACE_DAYS) {
            return 0.0;
        }

        return $daysLate <= 15
            ? self::LATE_FEE_FIRST
            : self::LATE_FEE_FIRST + self::LATE_FEE_CUTOFF;
    }

    /**
     * Electricity and water bills are due 7 days after the billing date.
     *  - not paid by the 15th (of the due month) ...... 50
     *  - still not paid by the 30th (cutoff) .......... 50 more (100 in total)
     * If the due date is already past the 15th/30th, the penalty starts after the due date instead.
     */
    public static function utilityLateFee($dueDate, $paidOn): float
    {
        [$first, $second] = self::utilityCutoffs($dueDate);
        $paid = Carbon::parse($paidOn)->startOfDay();

        $fee = 0.0;

        if ($paid->gt($first)) {
            $fee += self::UTILITY_FEE_FIRST;
        }

        if ($paid->gt($second)) {
            $fee += self::UTILITY_FEE_CUTOFF;
        }

        return $fee;
    }

    /** The two "last safe days" for a utility bill: [after-this-day first fee, after-this-day cutoff fee]. */
    private static function utilityCutoffs($dueDate): array
    {
        $due = Carbon::parse($dueDate)->startOfDay();

        $first = $due->copy()->day(15);
        if ($first->lt($due)) {
            $first = $due->copy();
        }

        $second = $due->copy()->day(min(30, $due->daysInMonth));
        if ($second->lt($due)) {
            $second = $due->copy();
        }

        return [$first, $second];
    }

    /**
     * Next point where the late fee goes up, for the "heads up" note shown to tenants.
     * Returns ['starts_on' => 'Y-m-d', 'fee' => total fee from that day], or null if already at the highest.
     */
    public static function nextLateFeeStep($dueDate, $paidOn, string $type = 'rent'): ?array
    {
        $due = Carbon::parse($dueDate)->startOfDay();
        $paid = Carbon::parse($paidOn)->startOfDay();

        if ($type === 'rent') {
            $steps = [
                [$due->copy()->addDays(self::GRACE_DAYS), self::LATE_FEE_FIRST],
                [$due->copy()->addDays(15), self::LATE_FEE_FIRST + self::LATE_FEE_CUTOFF],
            ];
        } else {
            [$first, $second] = self::utilityCutoffs($dueDate);
            $steps = [
                [$first, self::UTILITY_FEE_FIRST],
                [$second, self::UTILITY_FEE_FIRST + self::UTILITY_FEE_CUTOFF],
            ];
        }

        // The fee applies when paid AFTER the step date, so it starts the day after.
        foreach ($steps as [$lastSafeDay, $fee]) {
            if ($paid->lte($lastSafeDay)) {
                return ['starts_on' => $lastSafeDay->copy()->addDay()->toDateString(), 'fee' => $fee];
            }
        }

        return null;
    }
}
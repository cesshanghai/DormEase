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
}
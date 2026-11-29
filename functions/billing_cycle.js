'use strict';

const { BILLING_TIME_ZONE } = require('./billing');

function manilaParts(value) {
  const date = value instanceof Date ? value : value?.toDate?.() ?? new Date(value);
  if (!(date instanceof Date) || Number.isNaN(date.getTime())) {
    throw new TypeError('A valid date is required.');
  }
  const parts = new Intl.DateTimeFormat('en-CA', {
    timeZone: BILLING_TIME_ZONE,
    year: 'numeric', month: '2-digit', day: '2-digit',
  }).formatToParts(date);
  const values = Object.fromEntries(parts.map(({ type, value: part }) => [type, part]));
  return { year: Number(values.year), month: Number(values.month), day: Number(values.day) };
}

function calendarDay(year, month, day) {
  const maxDay = new Date(Date.UTC(year, month, 0)).getUTCDate();
  const clamped = Math.min(day, maxDay);
  return `${year}-${String(month).padStart(2, '0')}-${String(clamped).padStart(2, '0')}`;
}

function nextMonth(year, month) {
  return month === 12 ? { year: year + 1, month: 1 } : { year, month: month + 1 };
}

function previousMonth(year, month) {
  return month === 1 ? { year: year - 1, month: 12 } : { year, month: month - 1 };
}

/** Returns the move-in-anchored monthly period containing asOf in Manila time. */
function billingCycleForDate(moveInDate, asOf = new Date()) {
  const anchor = manilaParts(moveInDate);
  const current = manilaParts(asOf);
  const firstCycleStart = calendarDay(anchor.year, anchor.month, anchor.day);
  const today = calendarDay(current.year, current.month, current.day);
  if (today < firstCycleStart) return null;

  const thisMonthStart = calendarDay(current.year, current.month, anchor.day);
  const start = today >= thisMonthStart
    ? thisMonthStart
    : calendarDay(previousMonth(current.year, current.month).year,
      previousMonth(current.year, current.month).month, anchor.day);
  const [startYear, startMonth, startDay] = start.split('-').map(Number);
  const following = nextMonth(startYear, startMonth);
  const nextStart = calendarDay(following.year, following.month, anchor.day);
  const endDate = new Date(`${nextStart}T00:00:00Z`);
  endDate.setUTCDate(endDate.getUTCDate() - 1);
  const end = `${endDate.getUTCFullYear()}-${String(endDate.getUTCMonth() + 1).padStart(2, '0')}-${String(endDate.getUTCDate()).padStart(2, '0')}`;

  return {
    anchorDay: anchor.day,
    start,
    end,
    dueDate: start,
    id: `cycle_${start}`,
    month: start.slice(0, 7),
  };
}

/** Returns the anniversary cycle whose period start falls in targetMonth (YYYY-MM). */
function billingCycleForMonth(moveInDate, targetMonth) {
  const anchor = manilaParts(moveInDate);
  if (typeof targetMonth !== 'string' || !/^\d{4}-\d{2}$/.test(targetMonth)) {
    throw new TypeError('A valid target billing month is required.');
  }
  const [year, month] = targetMonth.split('-').map(Number);
  if (year < 2020 || year > 2100 || month < 1 || month > 12) {
    throw new TypeError('A valid target billing month is required.');
  }
  const start = calendarDay(year, month, anchor.day);
  const moveInDay = calendarDay(anchor.year, anchor.month, anchor.day);
  if (start < moveInDay) return null;

  const [startYear, startMonth] = start.split('-').map(Number);
  const following = nextMonth(startYear, startMonth);
  const nextStart = calendarDay(following.year, following.month, anchor.day);
  const endDate = new Date(`${nextStart}T00:00:00Z`);
  endDate.setUTCDate(endDate.getUTCDate() - 1);
  const end = `${endDate.getUTCFullYear()}-${String(endDate.getUTCMonth() + 1).padStart(2, '0')}-${String(endDate.getUTCDate()).padStart(2, '0')}`;
  return {
    anchorDay: anchor.day,
    start,
    end,
    dueDate: start,
    id: `cycle_${start}`,
    month: start.slice(0, 7),
  };
}

/** Legacy calendar billing is only valid after an official move-in date exists. */
function isEligibleForCalendarBill(tenant, periodEnd) {
  if (tenant?.status !== 'active') return false;
  const moveInDate = tenant.moveInDate?.toDate?.() ?? tenant.moveInDate;
  const end = periodEnd instanceof Date ? periodEnd : new Date(periodEnd);
  if (!(moveInDate instanceof Date) || Number.isNaN(moveInDate.getTime()) ||
      Number.isNaN(end.getTime())) return false;
  return moveInDate <= end;
}

module.exports = {
  billingCycleForDate,
  billingCycleForMonth,
  calendarDay,
  isEligibleForCalendarBill,
  manilaParts,
};

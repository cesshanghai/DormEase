'use strict';

function nextReceiptNumber(counterSnapshot) {
  if (!counterSnapshot?.exists) {
    throw new Error('Receipt counter is not initialized. Admin verification is required.');
  }
  const last = counterSnapshot.data()?.last;
  if (!Number.isSafeInteger(last) || last < 0 || last >= Number.MAX_SAFE_INTEGER) {
    throw new Error('Receipt counter is invalid. Admin reconciliation is required.');
  }
  return last + 1;
}

module.exports = { nextReceiptNumber };

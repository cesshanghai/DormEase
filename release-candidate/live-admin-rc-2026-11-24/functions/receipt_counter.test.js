'use strict';

const { test } = require('node:test');
const assert = require('node:assert/strict');
const { nextReceiptNumber } = require('./receipt_counter');

const counter = (last) => ({ exists: true, data: () => ({ last }) });

test('receipt counter allocates sequential numbers from an initialized value', () => {
  assert.equal(nextReceiptNumber(counter(40)), 41);
  assert.equal(nextReceiptNumber(counter(41)), 42);
});

test('missing receipt counter fails and requires verified initialization', () => {
  assert.throws(() => nextReceiptNumber({ exists: false }), /not initialized/);
  assert.throws(() => nextReceiptNumber(null), /not initialized/);
});

test('invalid receipt counter values fail closed', () => {
  for (const value of [undefined, null, -1, 1.5, Number.MAX_SAFE_INTEGER, Number.MAX_SAFE_INTEGER + 1]) {
    assert.throws(() => nextReceiptNumber(counter(value)), /counter is invalid/);
  }
});

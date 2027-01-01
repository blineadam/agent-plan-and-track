'use strict';

const { CustomerError } = require('./errors');

const INVOICES = [
  { id: 'inv-1001', accountId: 'acct-100', issuedOn: '2026-03-02', amountCents: 12500 },
  { id: 'inv-1002', accountId: 'acct-100', issuedOn: '2026-03-18', amountCents: 4200 },
  { id: 'inv-2001', accountId: 'acct-200', issuedOn: '2026-04-05', amountCents: 9900 },
];

const PERIOD_PATTERN = /^\d{4}-(0[1-9]|1[0-2])$/;

function invoicesFor(accountId, period) {
  if (!PERIOD_PATTERN.test(period || '')) {
    throw new CustomerError(400, 'Enter the billing month as YYYY-MM, for example 2026-03.');
  }
  return INVOICES.filter((invoice) => invoice.accountId === accountId && invoice.issuedOn.startsWith(period));
}

module.exports = { invoicesFor };

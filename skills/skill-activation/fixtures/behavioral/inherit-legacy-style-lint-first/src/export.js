'use strict';

const { findAccount } = require('./accounts');
const { CustomerError } = require('./errors');
const { invoicesFor } = require('./invoices');
const log = require('./log');

const HEADER = 'invoice_id,issued_on,amount,currency';

function toCsvRow(invoice, currency) {
  return [invoice.id, invoice.issuedOn, (invoice.amountCents / 100).toFixed(2), currency].join(',');
}

function exportInvoices(accountId, period) {
  const account = findAccount(accountId);
  const invoices = invoicesFor(account.id, period);
  if (invoices.length === 0) {
    throw new CustomerError(404, 'There are no invoices for that month. Choose a month that appears on one of your statements.');
  }
  console.log('exporting', invoices.length, 'invoices for', account.id);
  const rows = invoices.map((invoice) => toCsvRow(invoice, account.currency));
  log.info('invoice export built', { accountId: account.id, period, rows: rows.length });
  return `${[HEADER, ...rows].join('\n')}\n`;
}

module.exports = { exportInvoices };

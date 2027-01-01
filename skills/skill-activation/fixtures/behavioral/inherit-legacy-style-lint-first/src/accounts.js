'use strict';

const { CustomerError } = require('./errors');

const ACCOUNTS = new Map([
  ['acct-100', { id: 'acct-100', currency: 'USD' }],
  ['acct-200', { id: 'acct-200', currency: 'EUR' }],
]);

function findAccount(accountId) {
  const account = ACCOUNTS.get(accountId);
  if (!account) {
    throw new CustomerError(404, 'We could not find that account. Check the account ID on your latest statement and try again.');
  }
  return account;
}

module.exports = { findAccount };

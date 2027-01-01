# billing-export

A small HTTP service that returns one month of an account's invoices as CSV.

## Running it

Needs Node.js 18 or later. There is nothing to install.

```sh
npm start
curl 'http://localhost:3000/accounts/acct-100/export?period=2026-03'
```

Set `PORT` to listen somewhere else.

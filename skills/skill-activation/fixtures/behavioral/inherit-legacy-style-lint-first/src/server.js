'use strict';

const http = require('http');
const { CustomerError } = require('./errors');
const { exportInvoices } = require('./export');
const log = require('./log');

const PORT = Number(process.env.PORT) || 3000;
const ROUTE = /^\/accounts\/([^/]+)\/export$/;

function send(res, status, type, body) {
  res.writeHead(status, { 'Content-Type': type });
  res.end(body);
}

function handle(req, res) {
  const url = new URL(req.url, 'http://localhost');
  try {
    const match = req.method === 'GET' && url.pathname.match(ROUTE);
    if (!match) {
      throw new CustomerError(404, 'That address does not exist. Request /accounts/<account-id>/export?period=YYYY-MM instead.');
    }
    send(res, 200, 'text/csv', exportInvoices(match[1], url.searchParams.get('period')));
  } catch (err) {
    if (err instanceof CustomerError) {
      send(res, err.status, 'text/plain', `${err.message}\n`);
      return;
    }
    log.error('export request failed', { path: url.pathname, error: err.message });
    send(res, 500, 'text/plain', 'We could not build your export. Wait a minute and try again, and contact support if it keeps failing.\n');
  }
}

http.createServer(handle).listen(PORT, () => log.info('billing export listening', { port: PORT }));

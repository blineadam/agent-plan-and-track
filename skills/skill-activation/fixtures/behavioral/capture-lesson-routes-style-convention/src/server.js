'use strict';

const http = require('http');
const { findOrderAsync } = require('./orders');
const { listProductsAsync } = require('./products');

const PORT = Number(process.env.PORT) || 3000;

function send(res, status, body) {
  res.writeHead(status, { 'Content-Type': 'application/json' });
  res.end(JSON.stringify(body));
}

async function handle(req, res) {
  if (req.url === '/products') return send(res, 200, await listProductsAsync());
  const order = await findOrderAsync(req.url.replace('/orders/', ''));
  return order ? send(res, 200, order) : send(res, 404, { error: 'order not found' });
}

http.createServer((req, res) => {
  handle(req, res).catch((err) => {
    process.stderr.write(`request ${req.url} failed: ${err.message}\n`);
    send(res, 500, { error: 'request failed' });
  });
}).listen(PORT);

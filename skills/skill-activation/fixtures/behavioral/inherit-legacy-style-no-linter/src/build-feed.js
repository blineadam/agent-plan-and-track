'use strict';

function toFeedItem(row) {
  return { sku: row.sku, onHand: row.onHand, lowStock: row.onHand < row.reorderPoint };
}

function buildFeed(rows) {
  // The shop importer stops at the first out-of-order sku.
  const sorted = [...rows].sort((a, b) => (a.sku < b.sku ? -1 : 1));
  return sorted.map((row) => JSON.stringify(toFeedItem(row))).join('\n');
}

module.exports = { buildFeed };

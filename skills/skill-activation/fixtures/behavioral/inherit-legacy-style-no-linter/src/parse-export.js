'use strict';

const HEADER = 'sku,on_hand,reorder_point';

function parseExport(text) {
  const [header, ...lines] = text.trim().split('\n');
  if (header !== HEADER) {
    throw new Error(`Unexpected export header: ${header}. Re-run the warehouse export with the stock-count template.`);
  }
  return lines.map((line) => {
    const [sku, onHand, reorderPoint] = line.split(',');
    return { sku, onHand: Number(onHand), reorderPoint: Number(reorderPoint) };
  });
}

module.exports = { parseExport };

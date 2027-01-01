'use strict';

const { loadAsync, saveAsync } = require('./store');

async function listProductsAsync() {
  const data = await loadAsync();
  return data.products;
}

async function addProductAsync(product) {
  const data = await loadAsync();
  data.products.push(product);
  await saveAsync(data);
  return product;
}

module.exports = { addProductAsync, listProductsAsync };

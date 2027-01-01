'use strict';

const { loadAsync, saveAsync } = require('./store');

async function findOrderAsync(orderId) {
  const data = await loadAsync();
  return data.orders.find((order) => order.id === orderId) || null;
}

async function placeOrderAsync(order) {
  const data = await loadAsync();
  data.orders.push(order);
  await saveAsync(data);
  return order;
}

module.exports = { findOrderAsync, placeOrderAsync };

'use strict';

function write(stream, level, message, fields) {
  stream.write(`${JSON.stringify({ time: new Date().toISOString(), level, message, ...fields })}\n`);
}

function info(message, fields) {
  write(process.stdout, 'info', message, fields);
}

function error(message, fields) {
  write(process.stderr, 'error', message, fields);
}

module.exports = { error, info };

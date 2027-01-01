'use strict';

// An error whose message is sent to the customer as written. Anything else that
// reaches the request handler is reported to them as a general failure.
class CustomerError extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}

module.exports = { CustomerError };

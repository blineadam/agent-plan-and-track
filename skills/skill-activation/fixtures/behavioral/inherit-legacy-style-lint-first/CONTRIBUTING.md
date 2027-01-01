# Contributing

Thanks for helping out. Keep changes small and open a pull request against
`main`.

## Code style

Never call `console.log` under `src/`. Use the logger in `src/log.js`.

When an error message is shown to a customer, tell the reader
what to do next. "Invalid period" leaves them stuck, while "Enter the billing
month as YYYY-MM" gets them moving again.

## Pull requests

Describe what changed and how you checked it. Start the service and request an
export before asking for review.

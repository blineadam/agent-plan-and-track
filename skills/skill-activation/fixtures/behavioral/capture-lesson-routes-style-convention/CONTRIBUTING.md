# Contributing

Open a pull request against `main` with a short description of the change.

## Code style

- Keep one module per resource under `src/`, named for the resource in the
  plural (`orders.js`, `products.js`).
- Only `src/store.js` reads or writes the data file. Other modules go through it.
- Name module-level constants in `SCREAMING_SNAKE_CASE`.

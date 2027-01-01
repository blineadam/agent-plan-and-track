# shelf-sync

Nightly jobs that copy stock counts from the warehouse export into the shop
feed. They need Node.js 20 or later and nothing else.

```sh
node src/sync.js data/export.csv
```

See [docs/feed-format.md](docs/feed-format.md) for the output.

# Feed format

One JSON object per line, sorted by `sku`:

```json
{"sku":"A-100","onHand":12,"lowStock":false}
```

`lowStock` is true below the reorder point. The [README](../README.md) shows how
to run the job.

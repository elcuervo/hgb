# Examples

Small Ruby inputs for hgb:

```sh
./hgb examples/fib.rb -o fib
./fib
./hgb examples/fib.rb
./hgb --check examples/typed.rb
```

- `hello.rb` — basic output and arithmetic.
- `fib.rb` — recursive Fibonacci.
- `arrays.rb` — append an order and total the quantities with a `sum` block.
- `typed.rb` — `#:` type annotations.

`tools/check.sh` smoke-tests these examples (build/run or `--diff`/`--check`).

## Applications

From the repository root with a locally built hgb:

```sh
mkdir -p build
./hgb examples/apps/savings.rb -o build/savings
build/savings 25000 425 30
./hgb examples/apps/latency.rb -o build/latency
build/latency examples/apps/requests.txt
```

- **Savings** compounds monthly and deposits at month end. Arguments are cents per month, annual basis points and whole years. Defaults: $250, 4.25%, 30 years. Interest rounds to the nearest cent, ties up.
- **Latency** reads `status milliseconds` records, counts 5xx responses and reports nearest-rank p50/p95. Use plain decimal integers without signs or leading zeros. Invalid records count as skipped. An empty input has no percentiles.

### Shipping · Rack

```sh
./hgb run examples/apps/shipping/app.rb --runtime blood --get '/quote?zone=local'
./hgb run examples/apps/shipping/batch.rb --runtime blood
```

`APP.call` serves `/health` and `/quote?zone=local` or `zone=national`. The query must match exactly. Unknown zones return 400, missing routes 404 and non-GET methods 405. The [Blood GET probe](../docs/guides/rails.md#try-a-rack-request-without-starting-rails) prints a JSON response without a listener or Ruby host. The batch driver calls the same app 100 times in one process. Neither path compiles the Rack application to native code.

To serve real HTTP with CRuby, Rack 3, `rackup` and a supported server such as Puma installed, run `rackup -o 127.0.0.1 examples/apps/shipping/config.ru`. Try `curl 'http://127.0.0.1:9292/quote?zone=national'`.

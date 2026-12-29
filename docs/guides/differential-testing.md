# Compare native code with CRuby

```sh
nix develop
blood build hgb.main -o hgb
./hgb --diff
./hgb --diff examples/typed.rb
```

With no file, `--diff` requires the folding model to prove its invariant, then batches all 628 expressions into one Ruby array and compares its printed values in model order. With a file, it compiles a snapshot to a temporary executable and runs that executable and the same source under `ruby --disable-gems --enable-frozen-string-literal -EUTF-8`. Both must exit successfully with byte-identical stdout and stderr. The first difference reports the stream, line and byte. Each run has a ten-second limit; output is captured in memory. **Only compare trusted programs**: both versions execute on your machine.

This follows [Spinel's CRuby comparison policy](https://github.com/matz/spinel/blob/master/CONTRIBUTING.md). The development shell and `tools/check.sh` use CRuby 4.0. Outside that shell, put CRuby on `PATH` for `--diff`. Neither normal compilation nor the native executable requires Ruby. Differential checks cover the tested programs, not every Ruby program or every runtime error.

For the default differential suite, see [Testing](../testing.md) and `test/run.sh`.

## RubySpec differential checks

Run the fixed selection of 68 upstream files with CRuby 4, Prism and trusted checkouts of `ruby/spec` and `ruby/mspec`. No gems or Ruby runtime are linked into the generated programs.

```sh
git clone https://github.com/ruby/spec build/ruby-spec
git -C build/ruby-spec checkout 1e9bdcb94f8442c00d78c21b4670866d118962e8
git clone https://github.com/ruby/mspec build/mspec
git -C build/mspec checkout 521207f313abfaffd56dca274475c56012f90221
ruby --disable-gems -I build/mspec/lib bench/harnesses/rubyspec.rb ./hgb build/ruby-spec build/rubyspec.json
```

Use a new report path. To select other files, append paths relative to `build/ruby-spec`. MSpec runs the original examples on CRuby. The adapter translates whole, unambiguous examples with supported assertions into probes, substitutes MSpec integer fixtures, and compares native output against CRuby with `--diff`. This tests the values under assertion, not a native implementation of MSpec. The report separates matches, unsupported examples (including hooks and complex matchers), compiler rejections and failures. Failed probes or zero matches fail the command. See [measured coverage](../history/optimizations.md) for the denominator and limitations.

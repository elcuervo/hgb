# Development

The Nix flake pins Blood 0.0.28, its standard library and matching package sources for Apple Silicon macOS and x86-64 or arm64 Linux.

## Development install

To build untagged source from a trusted checkout, run `nix build .#hgb` and use `./result/bin/hgb`. The website installer only installs binaries.

## Precompiled packages

For the latest published stable release:

```sh
curl -fsSL https://hgb.dev/install.sh | sh
export PATH="$HOME/.hgb/bin:$PATH"
hgb --version
```

The package contains the compiler, its private Blood distribution, the Rails host bridge and the sources required for profile builds. The optional viewer is separate. Project linking, `--diff` and Ruby host modes still need Ruby.

Alternatively, install the native gem with `gem install hgb -v 0.0.3`. The gem contains the same archive and extracts it into `~/.hgb/versions` on first use. It requires `tar` and a writable home, not a separate download. Check `hgb --version` against `gem list hgb`.

To pin the standalone installer, use the same published tag in both places:

```sh
curl -fsSL https://github.com/elcuervo/hgb/releases/download/v0.0.3/install.sh \
  | sh -s -- --version v0.0.3
export PATH="$HOME/.hgb/bin:$PATH"
```

For offline installation, download `install.sh`, the archive below and its matching `.sha256` file from the **same trusted [GitHub release](https://github.com/elcuervo/hgb/releases)** into a new directory. Run `sh install.sh .` there and add `export PATH="$HOME/.hgb/bin:$PATH"` to your shell profile. The checksum detects corruption, not a compromised release.

| Host | Archive | Native build tools |
| --- | --- | --- |
| Apple Silicon, macOS 15+ | `hgb-macos-arm64.tar.gz` | `xcode-select --install` |
| Linux x86-64, glibc | `hgb-linux-x86_64.tar.gz` | Clang 16+ with LTO support |
| Linux arm64, glibc | `hgb-linux-arm64.tar.gz` | Clang 16+ with LTO support |

The installer switches `~/.hgb/bin` to the verified package under `~/.hgb/versions/`. Run it again to update. It does not edit shell profiles or replace an existing system Blood installation. For a custom location, verify the archive, unpack it into a private directory and put the extracted `hgb/bin` on `PATH`. Keep the rest of the directory intact.

## Building a release

From the repository root **outside** `nix develop`, with Ruby 3.0+ on `PATH`, run `bash tools/release/package.sh`. Nix fetches the pinned Blood archive and SDK; the host Clang builds hgb without Nix runtime paths. The script installs both the standalone archive and the gem in isolated homes, checks their versions, runs a native example and exercises `hirb`. It writes the archive, checksum, installer and platform gem to `build/release/`.

The [release workflow](../.github/workflows/release.yml) runs on packaging and compiler PRs or on demand from **Actions → Release → Run workflow**. It builds and tests natively on macOS 15 (Apple Silicon) and Ubuntu 24.04 (x86-64 and arm64). Older Linux distributions are not covered by release CI.

Each host has one archive, its SHA-256 checksum and one matching native gem. The installer is shared. The gem contains the same single-host archive plus its launchers. The only source files needed at runtime are the host bridge and the subset compiled by profile builds. The compiler source tree, tests, examples, viewer and Blood development guides are not distributed in these packages.

Download the artifact for your platform from the workflow run to smoke-test it without changing your own install. For example, from a checkout on Linux x86-64:

```sh
gh run download RUN_ID --name hgb-linux-x86_64 --dir ./release-test
bash tools/release/smoke.sh ./release-test
```

Run `just release 0.0.3` to update [`VERSION`](../VERSION), the pinned install commands in the docs, and the prepared compiler version. The README and website install the latest release, so they stay unpinned. The CLI, Nix packages, Ruby API (`Hgb::VERSION`) and all three native gems use it. The Blood toolchain pin is independent. Commit the version change, then build and smoke-test that commit before tagging it:

```sh
just release 0.0.3
bash tools/release/package.sh || exit 1
version=$(ruby tools/release/release.rb version) || exit 1
git tag "v$version" && git push origin "v$version"
```

A mismatched tag or executable fails packaging. For prereleases, RubyGems normalizes the suffix (`-rc.1` becomes `.pre.rc.1`); the GitHub tag and CLI preserve the spelling in `VERSION`.

GitHub drafts the release only after all three platforms pass. Review the archives and native gems before publishing the draft: publication makes the archives available to the installer and triggers the [RubyGems workflow](../.github/workflows/rubygem.yml). A push to `main` does not publish gems.

The workflow validates all three gems before requesting a short-lived token through [RubyGems Trusted Publishing](https://guides.rubygems.org/trusted-publishing/). The publisher for `hgb` must match `elcuervo/hgb` and `rubygem.yml` (no GitHub environment). The first release uses the pending publisher for RubyGems account `elcuervo` (ID `49510`). No repository API key is needed.

## Enter the development shell

Run `nix develop` from the repository root. It populates the ignored `pkg/` directory for `workspace.blood` and generates `src/version.blood` from `VERSION`. After a version change, re-enter the shell or run `ruby tools/release/release.rb prepare` before a direct Blood build. If the SDK changes, move `pkg/` aside and re-enter the shell.

```sh
nix develop
blood test
blood check
blood lint
blood build hgb.main -o hgb
./hgb examples/fib.rb -o fib
./fib
```

`nix build` packages the compiler with its Blood toolchain. `nix flake check` runs the Blood checks, differential tests, and native output checks through `tools/check.sh`.

## Direct commands

Without entering the Nix shell, ensure `pkg/` matches the pinned SDK and use a Blood 0.0.28 toolchain on `PATH`. The repository's `tools/check.sh` runs the full gate (Blood unit tests, type check, lint, grouped Ruby differential tests, shell harnesses, examples smoke checks and compiler inspection checks).

```sh
blood test src/
blood check src/ viewer/
blood lint src/ viewer/
bash tools/check.sh
bash test/run.sh ./hgb
```

When building `hgb` for tests, compile to a local executable or use the Nix-built binary:

```sh
blood build hgb.main -o hgb
```

## Native build cache

`hgb FILE.rb -o PATH` builds in a temporary Blood package outside the project. The first build uses full release optimization and LTO. Subsequent builds, including `run` and `--diff`, reuse the executable when the generated Blood, flags and toolchain match. Project linking, type checks and comparisons still run.

Set `HGB_CACHE=0` to force a fresh build. To clear the cache, remove `${XDG_CACHE_HOME:-$HOME/.cache}/hgb`. Keep this directory private: it contains compiled program data.

## Website

The [hgb website](https://hgb.dev/) uses plain HTML, CSS and JavaScript in [`site/`](../site/). Its compiler tour uses inline SVG and selectable text. The benchmark chart reads [recorded hgb, Spinel and CRuby results](../site/native.csv); see [performance](performance.md) for the timing and size methodology. Build the browser tools and serve `site/` over HTTP:

```sh
nix build .#web-demo --out-link site/wasm
python3 -m http.server 8000 --directory site
```

Visit `http://localhost:8000/#hirb` or `http://localhost:8000/#proof`. The ignored `site/wasm` link supplies the browser build of the Blood interpreter and proof checker. Rebuild it after changing hgb or `tools/web/`. The console keeps state in a worker until reset or reload. It has an empty environment, in-memory files and no system entropy. Only run trusted snippets. The proof checker analyzes the source without executing it.

Use `hgb --inspect site/viewer/fib.rb --optimizations` to check the tour’s expression IDs, type annotations and rewrite examples against the compiler.

For GitHub Pages, choose **Settings → Pages → Build and deployment → Source → GitHub Actions** and restrict the `github-pages` environment to `main`. The [Pages workflow](../.github/workflows/pages.yml) builds the browser tools and publishes only `site/` on changes to the site, compiler, browser tools or build configuration on `main`. For the first deployment, you can also run **Actions → Pages → Run workflow** on `main`.

## Environment variables

| Variable | Purpose |
| --- | --- |
| `HGB_RUNTIME_SRC` | Source directory for runtime allowlisted files used by profile-built executables. Defaults to `src` in the Nix shell/wrapper and `test/scripts/profile.sh`. |
| `HGB_RAILS_FRONTEND` | Path to `host/rails/extract.rb`; set by the Nix shell/wrapper. |
| `HGB_RAILS_RUBY` | Ruby executable for host scripts; defaults to `ruby`. |
| `HGB_CACHE` | Set to `0` to disable reuse of finished native builds. |
| `XDG_CACHE_HOME` | Controls the default `hgb` cache location. Use a private cache; entries contain compiled program data. |
| `BLOOD_CC`, `BLOOD_WASM_LD` | Compiler and linker used for WASM/library targets outside Nix. |
| `HGB_APP_RUBY`, `HGB_JRUBY` | Engine executables for hybrid Rails hosts. |

## Generated and ignored paths

- `pkg/` — SDK packages copied from the pinned Blood source (gitignored).
- `build/`, `target/`, `.blood/` — local build/compiler state (gitignored).
- `hgb`, `hgb-viewer`, `fib`, `result*`, `rubyspec_temp/` — local build outputs and temporary reports (gitignored).
- `*.dylib`, `*.so`, `*.wasm`, ABI JSON/headers — generated target outputs; keep them under ignored paths.

## Reference

See the [Blood guide](https://github.com/anomalyco/blood/blob/v0.0.28/skills/blood/SKILL.md) or `blood guide` for language help. Contracts live in `docs/architecture.md`, `docs/testing.md`, and `AGENTS.md`.

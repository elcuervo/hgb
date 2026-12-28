{
  description = "hgb — a Ruby-to-Blood ahead-of-time compiler";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

  outputs = { nixpkgs, ... }:
    let
      version = builtins.head (builtins.match ''.*toolchain: "([0-9.]+)".*''
        (builtins.readFile ./workspace.blood));
      releases = {
        aarch64-darwin = {
          host = "macos-arm64";
          hash = "sha256-1IDxPIBaEagpKX/V3MnLDO9x+8u6yuh3Jd0+2qvb5WY=";
        };
        aarch64-linux = {
          host = "linux-arm64";
          hash = "sha256-aKDdCfQ4buijnEEghX4BX8lK+hgwypg0G7eg+ylLIkk=";
        };
        x86_64-linux = {
          host = "linux-x86_64";
          hash = "sha256-DF6Qh37aKhdFANvgLzezWwxedxp+YJGbPrQstRf9foQ=";
        };
      };
      forEachSystem = nixpkgs.lib.genAttrs (builtins.attrNames releases);
      projects = forEachSystem (system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (pkgs) lib clangStdenv;
          inherit (releases.${system}) host hash;
          sources = pkgs.fetchFromGitHub {
            owner = "anomalyco";
            repo = "blood";
            tag = "v${version}";
            hash = "sha256-2u4qny62ikTgKrgdQzO0ZXVj7nXwHL4GJCtEB6c1bFE=";
          };
          # Blood's workspace reader needs regular files, not symlinks into the store.
          sdk = pkgs.runCommand "blood-packages-${version}" { } ''
            mkdir -p $out
            cp -R ${sources}/pkg/{abi,color,gpu,motion,verify,ui} $out/
            # ui.app's own tests provide WindowHost and are only valid when
            # ui.app itself is the workspace root. Import its library batch.
            chmod u+w $out/ui/app
            rm $out/ui/app/*_tests.blood
            echo "$out" > $out/.hgb-sdk
          '';
          project = lib.fileset.toSource {
            root = ./.;
            fileset = lib.fileset.unions [ ./package.blood ./workspace.blood ./src ./viewer ];
          };
          blood = pkgs.stdenvNoCC.mkDerivation {
            pname = "blood";
            inherit version;
            src = pkgs.fetchurl {
              url = "https://github.com/anomalyco/blood/releases/download/v${version}/blood-${version}-${host}.tar.gz";
              inherit hash;
            };
            nativeBuildInputs = [ pkgs.makeWrapper ]
              ++ lib.optional clangStdenv.hostPlatform.isLinux pkgs.autoPatchelfHook;
            dontUnpack = true;
            dontStrip = true;
            installPhase = ''
              mkdir -p $out/libexec/blood $out/bin
              tar -xzf $src -C $out/libexec/blood blood std-store share LICENSE
              makeWrapper $out/libexec/blood/blood $out/bin/blood \
                --set-default BLOOD_WASM_LD ${pkgs.llvmPackages.lld}/bin/wasm-ld \
                --set-default BLOOD_CC ${clangStdenv.cc}/bin/clang
            '';
            meta.mainProgram = "blood";
          };
          # Metal's MTLCompileOptions.mathMode requires macOS 15 headers.
          desktopInputs = lib.optionals clangStdenv.hostPlatform.isDarwin [
            pkgs.apple-sdk_15 (pkgs.darwinMinVersionHook "15.0")
          ];
          buildProgram = name: entry: clangStdenv.mkDerivation {
            pname = name;
            version = "0.1.0";
            src = project;
            nativeBuildInputs = [ blood pkgs.makeWrapper ];
            buildInputs = lib.optionals (name == "hgb-viewer") desktopInputs;
            buildPhase = ''
              cp -R ${sdk} pkg
              blood build ${entry} -o ${name}
            '';
            installPhase = ''
              install -Dm755 ${name} $out/bin/${name}
            '' + lib.optionalString (name == "hgb") ''
              wrapProgram $out/bin/hgb --prefix PATH : ${lib.makeBinPath [ blood ]} \
                --set-default BLOOD_CC ${clangStdenv.cc}/bin/clang \
                --set-default HGB_RUNTIME_SRC ${./src} \
                --set HGB_RAILS_FRONTEND ${./rails}/extract.rb \
                --set HGB_RAILS_RUBY ${pkgs.ruby_4_0}/bin/ruby
            '';
            meta.mainProgram = name;
          };
          hgb = buildProgram "hgb" "hgb.main";
          viewer = buildProgram "hgb-viewer" "viewer.main";
        in {
          packages = { inherit blood hgb; default = hgb; }
            // lib.optionalAttrs clangStdenv.hostPlatform.isDarwin { inherit viewer; };
          shell = (pkgs.mkShell.override { stdenv = clangStdenv; }) {
            packages = [ blood pkgs.ruby_4_0 ];
            buildInputs = desktopInputs;
            shellHook = ''
              if [ -f workspace.blood ]; then
                export HGB_RAILS_FRONTEND="$PWD/rails/extract.rb"
                export HGB_RUNTIME_SRC="$PWD/src"
                if [ ! -e pkg ]; then
                  cp -R ${sdk} pkg
                  chmod -R u+w pkg
                elif ! cmp -s ${sdk}/.hgb-sdk pkg/.hgb-sdk; then
                  echo 'Blood SDK mismatch: move pkg/ aside and re-enter nix develop.' >&2
                  return 1
                fi
              fi
            '';
          };
          check = pkgs.runCommandWith {
            name = "hgb-check";
            stdenv = clangStdenv;
            derivationArgs = {
              nativeBuildInputs = [ blood hgb pkgs.ruby_4_0 ];
              buildInputs = desktopInputs;
            };
          } ''
            cp -R ${project}/. .
            cp -R ${sdk} pkg
            blood test src/ ${lib.optionalString clangStdenv.hostPlatform.isDarwin "viewer/"}
            blood check src/ viewer/
            blood lint src/ viewer/
            ruby --disable-gems ${./test/rails.rb} hgb ${./rails}/replay.rb
            ruby --disable-gems ${./test/workers.rb} hgb
            ruby --disable-gems ${./test/rack.rb} hgb
            ruby --disable-gems ${./test/project.rb} hgb
            ruby --disable-gems ${./test/native_cache.rb} hgb
            ruby --disable-gems ${./test/syntax.rb} hgb
            ruby --disable-gems ${./test/integers.rb} hgb
            ruby --disable-gems ${./test/float_reads.rb} hgb
            ruby --disable-gems ${./test/core.rb} hgb
            ruby --disable-gems ${./test/unroll.rb} hgb
            ruby --disable-gems ${./test/scans.rb} hgb
            ruby --disable-gems ${./test/dense.rb} hgb
            ruby --disable-gems ${./test/dense_sweep.rb} hgb
            ruby --disable-gems ${./test/output.rb} hgb
            ruby --disable-gems ${./test/text_fast.rb} hgb
            ruby --disable-gems ${./test/text_selectors.rb} hgb
            ruby --disable-gems ${./test/iteration.rb} hgb
            ruby --disable-gems ${./test/affine.rb} hgb
            ruby --disable-gems ${./test/rectangular.rb} hgb
            ruby --disable-gems ${./test/scalar_updates.rb} hgb
            ruby --disable-gems ${./test/runtime_values.rb} "$(type -P hgb)"
            ruby --disable-gems ${./test/runtime_loops.rb} "$(type -P hgb)"
            ruby --disable-gems ${./test/numeric.rb} hgb
            ruby --disable-gems ${./test/buffers.rb} hgb
            ruby --disable-gems ${./test/value_objects.rb} hgb
            ruby --disable-gems ${./test/collections.rb} hgb
            ruby --disable-gems ${./test/graphs.rb} hgb
            ruby --disable-gems ${./test/arena.rb} hgb
            ruby --disable-gems ${./test/array_pool.rb} hgb
            ruby --disable-gems ${./test/wide.rb} hgb
            ruby --disable-gems ${./test/lists.rb} hgb
            ruby --disable-gems ${./test/blocks.rb} hgb
            ruby --disable-gems ${./test/strings.rb} hgb
            ruby --disable-gems ${./test/files.rb} hgb
            ruby --disable-gems ${./test/kernels.rb} hgb
            ruby --disable-gems ${./test/geometry.rb} hgb
            ruby --disable-gems ${./test/field_steps.rb} hgb
            ruby --disable-gems ${./test/hash_counts.rb} hgb
            ruby --disable-gems ${./test/csv.rb} hgb
            ruby --disable-gems ${./test/records.rb} hgb
            ruby --disable-gems ${./test/poly.rb} hgb
            ruby --disable-gems ${./test/visitors.rb} hgb
            ruby --disable-gems ${./test/threads.rb} hgb
            ruby --disable-gems ${./test/modules.rb} hgb
            ruby --disable-gems ${./test/sort.rb} hgb ${./bench/spinel.rb}
            ruby --disable-gems ${./test/render.rb} hgb
            ruby --disable-gems ${./test/objects.rb} hgb
            ruby --disable-gems ${./test/sparse.rb} hgb
            bash ${./test/profile.sh} "$(type -P hgb)"
            bash ${./test/blood_boot.sh} "$(type -P hgb)"
            bash ${./test/optimizations.sh} "$(type -P hgb)"
            hgb ${./examples/hello.rb} -o hello
            ./hello > actual
            printf 'Hello from hgb!\n42\n' | diff -u - actual

            hgb --diff
            hgb --diff ${./examples/fib.rb}
            hgb --diff ${./examples/arrays.rb}
            hgb --diff ${./examples/typed.rb}
            hgb --diff ${./bench/puts.rb}

            cat > loops.rb <<'RUBY'
            def record(values, n)
              values << n
              unless n == 0
                2
              else
                0
              end
            end
            seen = []
            record(seen,
                   9)
            puts Array.new(record(seen, 1), record(seen, 0)).size
            puts Array.new(record(seen, 0), record(seen, 3))
            puts Array.new(record(seen, 4), record(seen, 5))[record(seen, 0)]
            puts seen
            a = Array.new(3, 1)
            b = a
            i = 0
            while i < a.length do
              j = 0
              until j == i
                a[i] += 2
                j += 1
              end
              i += 1
            end
            b[b.size] = a[-1] + 1
            puts a
            puts -5 % 3
            divisor = -3
            puts 5 % divisor
            puts -5 % divisor
            puts []
            puts [-9223372036854775808, 0, 9223372036854775807]
            puts Array.new(4096, 0)
            puts Array.new(0, 7)
            puts Array.new(4097, 8)
            puts Array.new(2, -9223372036854775808)
            puts Array.new(3, 12)[-3]
            puts Array.new(3, 12)[2]
            puts Array.new(0, 12).length
            puts true
            puts false
            RUBY
            hgb --diff loops.rb

            cat > strings.rb <<'RUBY'
            # heading
            puts 'café # "hi"' # comment
            puts
            puts '$name'
            RUBY
            hgb --diff strings.rb

            hgb --check ${./examples/typed.rb}
            printf 'x = 1 #: String\n' > annotated.rb
            if hgb --check annotated.rb > unexpected 2> diagnostic; then exit 1; fi
            test ! -s unexpected
            grep -q '^annotated.rb:1:5: .*String.*Integer' diagnostic

            printf 'puts 1\nputs 2 +\n' > invalid.rb
            if hgb invalid.rb > invalid.blood 2> diagnostic; then exit 1; fi
            test ! -s invalid.blood
            grep -q '^invalid.rb:2:9:' diagnostic
            if hgb --inspect invalid.rb > stages 2> diagnostic; then exit 1; fi
            grep -q '^invalid.rb:2:9:' diagnostic
            grep -q '^2:8 .*+' stages
            hgb --inspect ${./examples/fib.rb} > stages
            grep -q '^fib(Integer) -> Integer' stages
            grep -q '^priv fn rb_fib(' stages
            grep -q '^Proved:' stages
            touch $out
          '';
        });
    in {
      packages = forEachSystem (system: projects.${system}.packages);
      devShells = forEachSystem (system: { default = projects.${system}.shell; });
      checks = forEachSystem (system: { default = projects.${system}.check; }
        // nixpkgs.lib.optionalAttrs (projects.${system}.packages ? viewer) {
          inherit (projects.${system}.packages) viewer;
        });
    };
}

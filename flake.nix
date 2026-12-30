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
          hash = "sha256-ZwN/SxPW6OrP2fMg2sKgL59v45MmO+0G0CuigdstnuE=";
        };
        aarch64-linux = {
          host = "linux-arm64";
          hash = "sha256-ZXYQ82osCwQUimUfLxMI9Y7zBOEfKZGkt+CtIgfbG84=";
        };
        x86_64-linux = {
          host = "linux-x86_64";
          hash = "sha256-ZyL0jsBAcBdZXAU5aCB3EyOFYHcQ8WV+N2aISmSDNls=";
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
            hash = "sha256-zrrGGLIhVESmj6Yd/4zyQJtJrrpoHn4gO2+DwNsaMEE=";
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
          workspace = lib.fileset.unions [
            ./VERSION ./package.blood ./workspace.blood ./src ./viewer ./tools/web
            ./tools/release/release.rb
          ];
          sourcesForBuild = lib.fileset.toSource { root = ./.; fileset = workspace; };
          project = pkgs.runCommand "hgb-sources" { } ''
            cp -R ${sourcesForBuild} "$out"
            cd "$out"
            chmod u+w src
            ${pkgs.ruby_4_0}/bin/ruby tools/release/release.rb prepare
          '';
          checkedProject = lib.fileset.toSource {
            root = ./.;
            fileset = lib.fileset.unions [
              workspace ./host ./lib ./test ./bench ./examples ./tools
            ];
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
                --unset BLOOD_TOOLCHAIN \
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
            version = lib.removeSuffix "\n" (builtins.readFile ./VERSION);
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
                --set HGB_RAILS_FRONTEND ${./host/rails}/extract.rb \
                --set HGB_RAILS_RUBY ${pkgs.ruby_4_0}/bin/ruby
              makeWrapper $out/bin/hgb $out/bin/hirb --add-flags hirb
            '';
            meta = {
              description = if name == "hgb"
                then "Ahead-of-time Ruby compiler written in Blood"
                else "Native compiler viewer for hgb";
              homepage = "https://github.com/elcuervo/hgb";
              license = lib.licenses.mit;
              mainProgram = name;
            };
          };
          hgb = buildProgram "hgb" "hgb.main";
          viewer = buildProgram "hgb-viewer" "viewer.main";
        in {
          packages = {
            inherit blood hgb;
            default = hgb;
            # The wrapped host compiler adds hardening flags unsupported by wasm32.
            web-demo = pkgs.runCommand "hgb-web-demo" {
              nativeBuildInputs = [ hgb blood pkgs.binaryen ];
              BLOOD_CC = "${clangStdenv.cc.cc}/bin/clang";
            } ''
              export HOME="$TMPDIR" HGB_CACHE=0
              mkdir "$out"
              hgb ${./bench/programs/loop.rb} --target wasm -o "$out/loop.wasm"
              hgb ${./bench/programs/loop.rb} --target wasi -o "$out/command.wasm"
              # Render the terminal views with the same compiler as the lab.
              hgb run ${./site/proofs} --proof > all.txt
              hgb run ${./site/proofs} --proof --excluded > excluded.txt
              hgb run ${./site/proofs} --proof --summary > summary.txt
              for mode in all excluded summary; do
                sed 's|${./site/proofs}/||g' "$mode.txt" > "$out/stock-$mode.txt"
              done
              mkdir web
              cd web
              cp -R ${project}/. .
              cp -R ${sdk} pkg
              blood build web.main --target wasm32-wasip1 -o browser.wasm
              # Stdin is a direct call. Instrumenting indirect calls too inflates
              # recursive interpreter frames beyond browser worker stack limits.
              wasm-opt browser.wasm --enable-simd --enable-bulk-memory \
                --asyncify --pass-arg=asyncify-imports@wasi_snapshot_preview1.fd_read \
                --pass-arg=asyncify-ignore-indirect -o suspended.wasm
              wasm-opt suspended.wasm --enable-simd --enable-bulk-memory \
                -Oz --coalesce-locals --merge-locals -o "$out/browser.wasm"
            '';
            # Keep the original upstream binary: the Linux Nix wrapper uses
            # a store-specific ELF interpreter that cannot ship in a tarball.
            release-inputs = pkgs.runCommand "hgb-release-inputs" { } ''
              mkdir "$out"
              ln -s ${blood.src} "$out/blood.tar.gz"
              ln -s ${sdk} "$out/pkg"
              echo ${host} > "$out/host"
            '';
          } // lib.optionalAttrs clangStdenv.hostPlatform.isDarwin { inherit viewer; };
          shell = (pkgs.mkShell.override { stdenv = clangStdenv; }) {
            packages = [ blood pkgs.ruby_4_0 ];
            buildInputs = desktopInputs;
            shellHook = ''
              if [ -f workspace.blood ]; then
                unset BLOOD_TOOLCHAIN
                ruby tools/release/release.rb prepare || return 1
                export HGB_RAILS_FRONTEND="$PWD/host/rails/extract.rb"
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
            mkdir checkout
            cd checkout
            cp -R ${checkedProject}/. .
            chmod u+w src
            cp -R ${sdk} pkg
            # Share compiler objects and identical native builds within this
            # sandbox only. Nix's default HOME is deliberately unwritable.
            export XDG_CACHE_HOME="$TMPDIR/cache"
            mkdir -m 700 "$XDG_CACHE_HOME"
            export HGB_PARALLEL=1
            HGB_VIEWER=${if clangStdenv.hostPlatform.isDarwin then "1" else "0"} bash tools/check.sh
            touch $out
          '';
        });
    in {
      packages = forEachSystem (system: projects.${system}.packages);
      apps = forEachSystem (system: {
        hirb = { type = "app"; program = "${projects.${system}.packages.hgb}/bin/hirb"; };
      });
      devShells = forEachSystem (system: { default = projects.${system}.shell; });
      checks = forEachSystem (system: { default = projects.${system}.check; }
        // nixpkgs.lib.optionalAttrs (projects.${system}.packages ? viewer) {
          inherit (projects.${system}.packages) viewer;
        });
    };
}

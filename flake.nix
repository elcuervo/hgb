{
  description = "hgb — a Ruby-to-Blood ahead-of-time compiler";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

  outputs = { nixpkgs, ... }:
    let
      version = "0.0.20";
      releases = {
        aarch64-darwin = {
          host = "macos-arm64";
          hash = "sha256-N9yIOi13pTMVJjMdo6/BDteW66rnOcXWduBWFPPNTZI=";
        };
        aarch64-linux = {
          host = "linux-arm64";
          hash = "sha256-CnQ6dSvJV3u4jztKc8oVkCX1OX2JN1TIaK2uwXmbKAw=";
        };
        x86_64-linux = {
          host = "linux-x86_64";
          hash = "sha256-hMVuuvkEPev7NG7LHhRjv+WPla1TOITysmuJDX19kcc=";
        };
      };
      forEachSystem = nixpkgs.lib.genAttrs (builtins.attrNames releases);
      projects = forEachSystem (system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (pkgs) lib clangStdenv;
          inherit (releases.${system}) host hash;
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
                --set-default BLOOD_CC ${clangStdenv.cc}/bin/clang
            '';
            meta.mainProgram = "blood";
          };
          hgb = clangStdenv.mkDerivation {
            pname = "hgb";
            version = "0.1.0";
            src = lib.fileset.toSource {
              root = ./.;
              fileset = lib.fileset.fileFilter (file: file.hasExt "blood") ./.;
            };
            nativeBuildInputs = [ blood pkgs.makeWrapper ];
            buildPhase = ''
              blood build -o hgb
            '';
            installPhase = ''
              install -Dm755 hgb $out/bin/hgb
              wrapProgram $out/bin/hgb --prefix PATH : ${lib.makeBinPath [ blood ]}
            '';
            meta.mainProgram = "hgb";
          };
        in {
          packages = { inherit blood hgb; default = hgb; };
          shell = (pkgs.mkShell.override { stdenv = clangStdenv; }) {
            packages = [ blood ];
          };
          check = pkgs.runCommand "hgb-check" { nativeBuildInputs = [ blood hgb ]; } ''
            cp -r ${hgb.src}/. .
            blood test
            blood check
            blood lint
            hgb ${./examples/hello.rb} -o hello
            ./hello > actual
            printf 'Hello from hgb!\n42\n' | diff -u - actual

            hgb ${./examples/fib.rb} -o fib
            ./fib > actual
            printf '0\n1\n55\n6765\n' | diff -u - actual

            cat > strings.rb <<'RUBY'
            # heading
            puts 'café # "hi"' # comment
            puts
            puts '$name'
            RUBY
            hgb strings.rb -o strings
            ./strings > actual
            printf 'café # "hi"\n\n$name\n' | diff -u - actual

            printf 'puts 1\nputs 2 +\n' > invalid.rb
            if hgb invalid.rb > invalid.blood 2> diagnostic; then exit 1; fi
            test ! -s invalid.blood
            grep -q '^invalid.rb:2:9:' diagnostic
            touch $out
          '';
        });
    in {
      packages = forEachSystem (system: projects.${system}.packages);
      devShells = forEachSystem (system: { default = projects.${system}.shell; });
      checks = forEachSystem (system: { default = projects.${system}.check; });
    };
}

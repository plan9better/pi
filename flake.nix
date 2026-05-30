{
  description = "pi coding agent — a terminal-based coding agent with multi-model support";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs = {
    self,
    nixpkgs,
    flake-utils,
  }:
    flake-utils.lib.eachDefaultSystem (
      system: let
        pkgs = nixpkgs.legacyPackages.${system};

        rootPkg = builtins.fromJSON (builtins.readFile ./package.json);
        version = rootPkg.version;

        pi = pkgs.buildNpmPackage {
          pname = "pi";
          inherit version;

          src = ./.;

          npmDepsHash = "sha256-X0qMLqAi5pgrtTw5+DfSPsgIEngUnHwGxqYE6PL8NJU=";

          # Skip the default npmBuildHook so we can run the full monorepo
          # build in preBuild (tui → ai → agent → coding-agent in order).
          dontNpmBuild = true;

          # Install only the coding-agent workspace so npmInstallHook creates
          # $out/bin/pi from its "bin": {"pi": "dist/cli.js"} field.
          npmWorkspace = "packages/coding-agent";

          nodejs = pkgs.nodejs_22;

          # canvas (devDep of packages/ai) needs Cairo + friends at compile time
          buildInputs = [
            pkgs.cairo
            pkgs.pango
            pkgs.libpng
            pkgs.libjpeg
            pkgs.giflib
            pkgs.pixman
          ];

          nativeBuildInputs = [
            pkgs.makeWrapper
            pkgs.pkg-config
            pkgs.python3
          ];

          # 1. Patch out the network-dependent model-generation steps
          #    (generated files are committed to the repo).
          # 2. Run the full monorepo build so all sibling packages are
          #    compiled before the install phase.
          preBuild = ''
            substituteInPlace packages/ai/package.json \
              --replace-fail \
                '"build": "npm run generate-models && npm run generate-image-models && tsgo -p tsconfig.build.json"' \
                '"build": "tsgo -p tsconfig.build.json"'
            npm run build
          '';

          # npm workspace installs create symlinks from
          # node_modules/@earendil-works/pi-* → packages/* (source dirs).
          # Those symlinks dangle at runtime because the source tree isn't
          # part of $out.  Replace them with copies of the compiled dist.
          postInstall = ''
            nm="$out/lib/node_modules/pi-monorepo/node_modules"

            replace_ws() {
              local name="$1" src="$2"
              rm -f "$nm/$name"
              mkdir -p "$nm/$name"
              cp -r "$src/dist" "$nm/$name/"
              cp "$src/package.json" "$nm/$name/"
            }

            replace_ws "@earendil-works/pi-tui"          packages/tui
            replace_ws "@earendil-works/pi-ai"           packages/ai
            replace_ws "@earendil-works/pi-agent-core"   packages/agent
            replace_ws "@earendil-works/pi-coding-agent" packages/coding-agent

            rm -f "$nm/pi-extension-sandbox" \
                  "$nm/pi-extension-with-deps" \
                  "$nm/pi-extension-custom-provider-gitlab-duo" \
                  "$nm/pi-extension-custom-provider-anthropic"

            rm -f "$nm/.bin/pi"
            ln -sf "../@earendil-works/pi-coding-agent/dist/cli.js" "$nm/.bin/pi"
            chmod +x "$nm/@earendil-works/pi-coding-agent/dist/cli.js"

            rm -f "$nm/.bin/pi-ai"
            ln -sf "../@earendil-works/pi-ai/dist/cli.js" "$nm/.bin/pi-ai"
            chmod +x "$nm/@earendil-works/pi-ai/dist/cli.js"

            wrapProgram $out/bin/pi \
              --prefix PATH : ${pkgs.lib.makeBinPath [pkgs.fd pkgs.ripgrep]} \
              --set PI_SKIP_VERSION_CHECK 1 \
              --set PI_TELEMETRY 0
          '';

          meta = {
            description = "A terminal-based coding agent with multi-model support";
            homepage = "https://github.com/earendil-works/pi";
            license = pkgs.lib.licenses.mit;
            maintainers = [];
            platforms = pkgs.lib.platforms.all;
            mainProgram = "pi";
          };
        };
      in {
        packages = {
          default = pi;
          inherit pi;
        };

        devShells.default = pkgs.mkShell {
          packages = [
            pkgs.nodejs_22
            pkgs.fd
            pkgs.ripgrep
          ];
        };
      }
    );
}

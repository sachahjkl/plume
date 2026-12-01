{
  description = "Plume: text editor.";

  # The binary cache that the CI fills: nix run and nix develop download what it already built.
  nixConfig = {
    extra-substituters = ["https://cache.froment.software"];
    extra-trusted-public-keys = ["homelab-cache-1:ZaUHSv8slKsAKc9kd0AGI8p1HUjUumfho7ShgUVlnUg="];
  };

  inputs = {
    # The toolkit, at the submodule's commit: a flake fetched from GitHub is a tarball without submodules
    # (gui_toolkit docs/toolbox.md, "The flake's toolkit"; plumetool check holds the two equal).
    gui_toolkit = {
      url = "github:sachahjkl/gui_toolkit/4dd8933775be18f9346cb8124e8686ad9b71bce1";
      flake = false;
    };
    nixpkgs.url = "https://flakehub.com/f/NixOS/nixpkgs/0.2605";
    git-hooks = {
      url = "https://flakehub.com/f/cachix/git-hooks.nix/0.1";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = {
    nixpkgs,
    git-hooks,
    gui_toolkit,
    ...
  }: let
    system = "x86_64-linux";
    pkgs = nixpkgs.legacyPackages.${system};
    inherit (pkgs) lib;

    wgpu = pkgs.fetchurl {
      url = "https://github.com/gfx-rs/wgpu-native/releases/download/v29.0.1.1/wgpu-linux-x86_64-release.zip";
      sha256 = "95a4d90c071005a98d03eab348beaa6b07e16eb00d1dcdb9f8348f75eb97ec5a";
    };

    odin = pkgs.stdenv.mkDerivation {
      pname = "odin";
      version = "dev-2026-11a";
      src = pkgs.fetchurl {
        url = "https://github.com/odin-lang/Odin/releases/download/dev-2026-11a/odin-linux-amd64-dev-2026-11a.tar.gz";
        sha256 = "65c9f6e97d6f8a30930e151f270ce5aeaa98fe8b2ba49fe067394e2af04f7618";
      };
      nativeBuildInputs = [pkgs.makeWrapper pkgs.unzip];
      dontBuild = true;
      dontPatchELF = true;
      installPhase = ''
        mkdir -p $out/lib/odin $out/bin
        cp -r . $out/lib/odin
        dest=$out/lib/odin/vendor/wgpu/lib/wgpu-linux-x86_64-release
        mkdir -p $dest
        unzip -qo ${wgpu} -d $dest
        echo 29.0.1.1 > $dest/VERSION
        makeWrapper $out/lib/odin/odin $out/bin/odin --set-default ODIN_ROOT $out/lib/odin/ --prefix PATH : ${lib.makeBinPath [pkgs.clang pkgs.lld]}
      '';
    };

    runtime = with pkgs; [
      vulkan-loader
      mesa
      libxkbcommon
      wayland
      libx11
      libxcb
      libxcb-cursor
      fontconfig
      freetype
      dbus
      curl # (gt:http opens libcurl at run time)
    ];

    # APP_VERSION of src/main.odin
    version = let
      line = lib.findFirst (lib.hasPrefix "APP_VERSION ::") "" (lib.splitString "\n" (builtins.readFile ./src/main.odin));
    in
      builtins.head (builtins.match ''APP_VERSION +:: "([^"]+)".*'' line);

    # plume, built from this tree as a release is: plumetool build release.
    plume = pkgs.stdenv.mkDerivation {
      pname = "plume";
      inherit version;
      src = lib.fileset.toSource {
        root = ./.;
        fileset = lib.fileset.difference ./. (lib.fileset.unions [(lib.fileset.maybeMissing ./build) (lib.fileset.maybeMissing ./ext/gui_toolkit)]);
      };
      # (the toolkit from its input, where the submodule goes; writable: its build writes the native library there)
      postUnpack = ''
        mkdir -p $sourceRoot/ext
        cp -r ${gui_toolkit} $sourceRoot/ext/gui_toolkit
        chmod -R u+w $sourceRoot/ext/gui_toolkit
      '';
      # the crates of the toolkit's native library (text), vendored: cargo makes no request
      cargoDeps = pkgs.rustPlatform.importCargoLock {lockFile = "${gui_toolkit}/native/gt/Cargo.lock";};

      nativeBuildInputs = [odin pkgs.cargo pkgs.rustc pkgs.clang pkgs.lld pkgs.autoPatchelfHook pkgs.copyDesktopItems];
      buildInputs = [pkgs.fontconfig pkgs.freetype pkgs.stdenv.cc.cc.lib];
      # what it opens with dlopen goes in its RUNPATH; the Vulkan driver is the system's
      runtimeDependencies = runtime;
      # Odin links a foreign library as -l:<absolute path> with -L/, which the purity check of the linker wrapper drops
      NIX_ENFORCE_PURITY = 0;

      configurePhase = ''
        runHook preConfigure
        export HOME="$TMPDIR"
        mkdir -p "$HOME/.cargo"
        cat > "$HOME/.cargo/config.toml" <<EOF
        [source.crates-io]
        replace-with = "vendored-sources"
        [source.vendored-sources]
        directory = "$cargoDeps"
        EOF
        export CARGO_NET_OFFLINE=true
        runHook postConfigure
      '';

      buildPhase = ''
        runHook preBuild
        mkdir -p build
        odin run tools/plumetool -collection:gt=ext/gui_toolkit/src -out:build/plumetool -- build release
        runHook postBuild
      '';

      desktopItems = [
        (pkgs.makeDesktopItem {
          name = "plume";
          desktopName = "Plume";
          genericName = "Text Editor";
          comment = "Text editor";
          exec = "plume %F";
          icon = "plume";
          categories = ["Utility" "TextEditor" "Development"];
          mimeTypes = ["text/plain" "text/markdown" "text/x-csrc" "text/x-chdr" "text/x-c++src" "text/x-python" "text/x-shellscript" "application/json" "application/xml" "application/x-yaml" "text/html" "text/css" "application/javascript" "application/toml"];
          keywords = ["text" "editor" "code" "notes" "write"];
          startupWMClass = "plume";
        })
      ];

      installPhase = ''
        runHook preInstall
        install -Dm755 build/plume $out/bin/plume
        for size in 16 32 64 128 256; do
          install -Dm644 assets/logo_$size.png "$out/share/icons/hicolor/''${size}x''${size}/apps/plume.png"
        done
        install -Dm644 -t $out/share/doc/plume LICENSE README.md CHANGELOG.md THIRD-PARTY-NOTICES
        install -Dm644 ext/gui_toolkit/src/lucide/LICENSE.txt $out/share/doc/plume/LUCIDE-LICENSE.txt
        runHook postInstall
      '';

      meta = {
        description = "Text editor";
        license = lib.licenses.mit;
        platforms = [system];
        mainProgram = "plume";
      };
    };

    preCommitCheck = git-hooks.lib.${system}.run {
      package = pkgs.prek;
      src = ./.;
      hooks = {
        alejandra.enable = true;
        deadnix.enable = true;
        statix.enable = true;
      };
    };
  in {
    packages.${system} = {
      inherit plume odin;
      default = plume;
    };
    apps.${system}.default = {
      type = "app";
      program = "${plume}/bin/plume";
    };
    checks.${system} = {
      pre-commit = preCommitCheck;
      inherit plume;
    };
    formatter.${system} = pkgs.alejandra;

    devShells.${system}.default = pkgs.mkShell {
      # (cargo and rustc: the toolkit's native library)
      packages = [odin] ++ (with pkgs; [cargo rustc]) ++ preCommitCheck.enabledPackages;
      buildInputs = [pkgs.fontconfig];
      shellHook =
        preCommitCheck.shellHook
        + ''
          export LD_LIBRARY_PATH=${lib.makeLibraryPath runtime}
          # the tests draw on lavapipe, which the toolkit looks for in XDG_DATA_DIRS: a machine with no system driver has it
          export XDG_DATA_DIRS=${pkgs.mesa}/share''${XDG_DATA_DIRS:+:$XDG_DATA_DIRS}
        '';
    };
  };
}

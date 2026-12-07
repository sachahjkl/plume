{
  description = "Plume: text editor.";

  # The binary cache that the CI fills: nix run and nix develop download what it already built.
  nixConfig = {
    extra-substituters = ["https://cache.froment.software"];
    extra-trusted-public-keys = ["homelab-cache-1:ZaUHSv8slKsAKc9kd0AGI8p1HUjUumfho7ShgUVlnUg="];
  };

  inputs = {
    # The toolkit, at the submodule's commit: a flake fetched from GitHub is a tarball without submodules
    # (trame docs/toolbox.md, "The flake's toolkit"; plumetool check holds the two equal). Keeping it
    # as a flake lets us reuse its prebuilt `formula` and `native` (libtrame_native.a, libghostty-vt.a)
    # derivations directly from https://cache.froment.software.
    trame = {
      url = "github:sachahjkl/trame/b06e13726c763ce8eaae77860f9c5da70b22350e";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    lpf = {
      url = "github:sachahjkl/lpf/f278df014ee33ae8ad4295a1353bd1ee3a812bff";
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
    trame,
    lpf,
    ...
  }: let
    system = "x86_64-linux";
    pkgs = nixpkgs.legacyPackages.${system};
    inherit (pkgs) lib;

    inherit (trame.packages.${system}) formula;
    trameNative = trame.packages.${system}.native;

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
      curl # (trame:http opens libcurl at run time)
    ];

    # APP_VERSION of src/main.fm
    version = let
      line = lib.findFirst (lib.hasPrefix "APP_VERSION ::") "" (lib.splitString "\n" (builtins.readFile ./src/main.fm));
    in
      builtins.head (builtins.match ''APP_VERSION +:: "([^"]+)".*'' line);

    # plume, built from this tree as a release is: plumetool build release.
    plume = pkgs.stdenv.mkDerivation {
      pname = "plume";
      inherit version;
      src = lib.fileset.toSource {
        root = ./.;
        fileset = lib.fileset.difference ./. (lib.fileset.unions [(lib.fileset.maybeMissing ./build) (lib.fileset.maybeMissing ./ext/trame) (lib.fileset.maybeMissing ./ext/lpf)]);
      };
      # (the toolkit from its input, where the submodule goes; trame build_native reuses TRAME_NATIVE_PREBUILT directly)
      postUnpack = ''
        mkdir -p $sourceRoot/ext
        cp -r ${trame} $sourceRoot/ext/trame
        chmod -R u+w $sourceRoot/ext/trame
        cp -r ${lpf} $sourceRoot/ext/lpf
        chmod -R u+w $sourceRoot/ext/lpf
      '';

      TRAME_NATIVE_PREBUILT = trameNative;

      nativeBuildInputs = [formula pkgs.clang pkgs.lld pkgs.autoPatchelfHook pkgs.copyDesktopItems];
      buildInputs = [pkgs.fontconfig pkgs.freetype pkgs.stdenv.cc.cc.lib];
      # what it opens with dlopen goes in its RUNPATH; the Vulkan driver is the system's
      runtimeDependencies = runtime;
      NIX_ENFORCE_PURITY = 0;

      buildPhase = ''
        runHook preBuild
        mkdir -p build
        formula build --emit-obj \
          --collection trame=ext/trame/src \
          --collection vendor=ext/trame/vendor \
          tools/plumetool -o build/plumetool.o
        cc -no-pie build/plumetool.o -lm -ldl -lpthread -o build/plumetool
        rm -f build/plumetool.o
        ./build/plumetool build release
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
        install -Dm644 ext/trame/src/lucide/LICENSE.txt $out/share/doc/plume/LUCIDE-LICENSE.txt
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
      inherit plume formula;
      trame-native = trameNative;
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
      packages = [formula] ++ (with pkgs; [clang lld libwebp]) ++ preCommitCheck.enabledPackages;
      buildInputs = [pkgs.fontconfig];
      shellHook =
        preCommitCheck.shellHook
        + ''
          export TRAME_NATIVE_PREBUILT=${trameNative}
          export LD_LIBRARY_PATH=${lib.makeLibraryPath runtime}
          export XDG_DATA_DIRS="${pkgs.mesa}/share''${XDG_DATA_DIRS:+:$XDG_DATA_DIRS}"
          export TRAME_TEST_LAVAPIPE=${pkgs.mesa}/share/vulkan/icd.d/lvp_icd.x86_64.json
        '';
    };
  };
}

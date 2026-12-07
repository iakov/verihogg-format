{
  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs?ref=nixos-unstable";
    flake-parts.url = "github:hercules-ci/flake-parts";
    systems.url = "github:nix-systems/default";
    flake-compat = {
      url = "github:NixOS/flake-compat";
      flake = false;
    };
    scr1 = {
      url = "github:syntacore/scr1";
      flake = false;
    };
  };

  outputs =
    inputs@{
      self,
      nixpkgs,
      flake-parts,
      systems,
      scr1,
      ...
    }:
    flake-parts.lib.mkFlake { inputs = inputs // { }; } {
      systems = import systems;
      perSystem =
        { self', pkgs, ... }:
        let
          inherit (pkgs) lib;
        in
        {
          packages.default = self'.packages.verihogg-format;
          packages.verihogg-format = pkgs.stdenv.mkDerivation {
            pname = "verihogg-format";
            version = "0.1.0";
            src = ./.;
            doCheck = true;

            meta = {
              description = "SystemVerilog formatter powered by Slang";
              license = lib.licenses.mit;
              platforms = lib.platforms.linux;
            };

            nativeBuildInputs = with pkgs; [
              gtest
              cmake
              ninja
              pkg-config
              microsoft-gsl
            ];

            buildInputs =
              with pkgs;
              [
                sv-lang
                microsoft-gsl
                cli11
                yaml-cpp
                valijson
              ]
              ++ sv-lang.buildInputs;

            preConfigure = ''
              export SCR1_ROOT=${scr1}
            '';

            cmakeFlags = [
              "-DVHG_VERSION_CLI11=${toString pkgs.cli11.version}"
              "-DVHG_VERSION_MICROSOFT_GSL=${toString pkgs.microsoft-gsl.version}"
              "-DVHG_VERSION_SLANG=${toString pkgs.sv-lang.version}"
              "-DVHG_VERSION_VALIJSON=${toString pkgs.valijson.version}"
              "-DVHG_VERSION_YAML_CPP=${toString pkgs.yaml-cpp.version}"
            ];
          };

          devShells.default = pkgs.mkShell {
            buildInputs =
              self'.packages.default.buildInputs
              ++ self'.packages.default.nativeBuildInputs
              ++ [ pkgs.llvmPackages_22.clang-tools ];

            shellHook = ''
              export SCR1_ROOT=${scr1}
            '';
          };
        };
    };
}

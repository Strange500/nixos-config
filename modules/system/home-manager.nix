{
  config,
  inputs,
  pkgs,
  hostname,
  lib,
  ...
}: let
  # Base Home Manager config for the primary user (applies on every host).
  primaryUser = {
    "${config.qgroget.user.username}" = import ../../home.nix;
  };

  # Server-only rootless users. Their config lives ONCE in home/<user>.nix and is
  # re-used by the `homeConfigurations` flake outputs (`home-manager switch
  # --flake .#hermes` / `.#misc`). Registering them here as well means a
  # `nixos-rebuild switch` deploys them automatically together with the system,
  # while the manual `home-manager switch` path keeps working — both from the
  # exact same file, so the two never drift.
  serverUsers = lib.optionalAttrs (hostname == "Server") {
    hermes = import ../../home/hermes.nix;
    misc = import ../../home/misc.nix;
  };
in {
  home-manager = {
    # Build every user env against the global system `pkgs`, matching what the
    # `homeConfigurations` outputs use (`nixpkgs.legacyPackages.${system}`) so
    # the `nixos-rebuild switch` and `home-manager switch` paths agree.
    useGlobalPkgs = true;

    extraSpecialArgs = {
      inherit inputs pkgs hostname;
      # Issue #64: expose the SYSTEM sops secret paths to user modules (home.nix:
      # GH_TOKEN session var, .ssh/config IdentityFile) so no home-manager sops and
      # no user-level access to the age master key is needed anymore.
      secretPaths = lib.mapAttrs (name: v: v.path) config.sops.secrets;
    };

    # Primary user (every host) + the server's rootless users (Server only).
    users = primaryUser // serverUsers;

    # home-manager currently tracks release 26.11 while the flake bump bot
    # floats nixpkgs to 27.05. The mismatched-version eval warning would keep
    # the 'Nix Eval Warnings' gate red every day until home-manager catches up;
    # the eval itself is healthy (full NixOS CI is green), so silence the check.
    sharedModules = [
      {
        home.enableNixpkgsReleaseCheck = false;
      }
    ];
  };

  home-manager.backupFileExtension = "backup";
}
# Central registry of container images, pinned content-addressed in the Nix
# store via dockerTools.pullImage (see ./container-images.nix for the mechanics).
#
# Modules reference them as:
#   image = "docker-archive:${images.<key>}";
#
# To UPDATE an image: bump `imageDigest` (and its resulting `sha256`) in a PR;
# on the next `nixos-rebuild` the store path changes and quadlet recreates the
# container on the new image. Digests are the manifest-list digest from
# `skopeo inspect docker://<img>:<tag>`; `sha256` is the flat hash of the
# skopeo docker-archive output (`nix hash file --type sha256 --sri`).
{ pkgs, lib }:
let
  pin = import ./container-images.nix { inherit pkgs lib; };
in {
  # --- arr stack (linuxserver / ghcr) ---
  sonarr = pin.mkPinnedImage {
    imageName = "ghcr.io/linuxserver/sonarr";
    imageDigest = "sha256:cc6192b35a9e29b784f7ea5f5d0aed048efbecc31289283c502814c51cb56ec7";
    sha256 = "sha256-rWLQC5wsUIG3Bi+lskbDTHrtcRYxL6rcDXTFty5SKXg=";
  };
  radarr = pin.mkPinnedImage {
    imageName = "ghcr.io/linuxserver/radarr";
    imageDigest = "sha256:07d984c203ea7f124d7382cf8155b3a84737f2d7877447259c9d20b69702d994";
    sha256 = "sha256-3nu+kktYuwscrMEGU54+VMoNJ3+nY9OKtz5VFYPG5jo=";
  };
  bazarr = pin.mkPinnedImage {
    imageName = "ghcr.io/linuxserver/bazarr";
    imageDigest = "sha256:eadd15749fabef3d6a8e4c65488bf71ee4df82e16c8bc7a030abedb0078d3fdb";
    sha256 = "sha256-aL95cMMw7BIOX1eeEpReKk+qj1dpcxHzcMBaOJ9YLP0=";
  };
  prowlarr = pin.mkPinnedImage {
    imageName = "ghcr.io/linuxserver/prowlarr";
    imageDigest = "sha256:1aa1afd6c10534389d0659d61108d9a5a983dff0e7e03e39c93b53a64c2df0e0";
    sha256 = "sha256-36Cvf3x/8fixt3kuvhUpjgU8RgdzPudi/IFg9+TkeI4=";
  };
  qui = pin.mkPinnedImage {
    imageName = "ghcr.io/autobrr/qui";
    imageDigest = "sha256:3ad3ceb59fafe6789d7081eb88790c8a9a33d49b7dc868103639bf5c9edf7064";
    sha256 = "sha256-GzNE1Oq+In0xXTNMj6iOGxlVsfkt71MID793YW8TLYw=";
  };
  questarr = pin.mkPinnedImage {
    imageName = "ghcr.io/doezer/questarr";
    imageDigest = "sha256:495a1648f1ad8dddd4c7f96b4bf817d9d061bfd5608ef520522f0d891415e972";
    sha256 = "sha256-6yorp9qwMqzc/YKifmC7gwiYgHSlM1DBM6SKUHJKgB8=";
  };

  # --- downloaders ---
  gluetun = pin.mkPinnedImage {
    imageName = "docker.io/qmcgaw/gluetun";
    imageDigest = "sha256:7dd4fecca80b6ca65b31503e1292126be23511a3044f3e712c1c007d58e891d9";
    sha256 = "sha256-1Td3rND9D8DkiWJRMMQ8vHY6fuadZmLodDdsgp2gwPI=";
  };
  qbittorrent = pin.mkPinnedImage {
    imageName = "ghcr.io/linuxserver/qbittorrent";
    imageDigest = "sha256:3d4c4545d51a690a0df15a2ff99038823a88a9822df8e794526447b9afbd7384";
    sha256 = "sha256-jBlHb95ksquCG6vYyP8ZPLSiNXE1WsZQjTdqxHx4thI=";
  };

  # --- hermes ---
  hermes = pin.mkPinnedImage {
    imageName = "docker.io/nousresearch/hermes-agent";
    # Follow NousResearch's rolling main channel while keeping each rebuild
    # reproducible through the pinned manifest digest and archive hash.
    imageDigest = "sha256:e39055b7c9c0a7655a84cdce601fe6bdcef2740e1b524744375424b66fed6495";
    sha256 = "sha256-KRZ+gV0RntLYUiG/hRxckoRtTLtovxa5cxvmywoxbHQ=";
    finalImageTag = "main";
  };

  # --- misc infra ---
  caddy = pin.mkPinnedImage {
    imageName = "docker.io/library/caddy";
    imageDigest = "sha256:d8542f48d34a9cf4e4c11a478865229840e87e4c96ea3f439101f31a5d35f75f";
    sha256 = "sha256-9s0U+Lt1dF5BIOxs8Z4uvwowHaJGO7xWBSSQOXm3pfw=";
    finalImageTag = "alpine";
  };
  pgvector = pin.mkPinnedImage {
    imageName = "docker.io/pgvector/pgvector";
    imageDigest = "sha256:47af0b65960b14f1c6945aa4ccae37836c632e9a6fe0eea9160936e616e5b2e9";
    sha256 = "sha256-8AvJMk0Pu2OmeQdsCx2CHQX7VsAkEhbbqYLPnc6SASM=";
    finalImageTag = "pg15";
  };
  redis = pin.mkPinnedImage {
    imageName = "docker.io/library/redis";
    imageDigest = "sha256:164c759a0c342ee69d08fc99219382b0fd682181465c0df2e0e6911f4c85d73c";
    sha256 = "sha256-J+GIN6XDyPqUUJzK9w3hFi8H+7nvQ3gsAXQaziL/RJs=";
    finalImageTag = "8.2";
  };
  honcho = pin.mkPinnedImage {
    imageName = "ghcr.io/plastic-labs/honcho";
    imageDigest = "sha256:64254cab11a0690ca18db3ea9ee9bfc4e0a36ba95469adbb59f618744e773af9";
    sha256 = "sha256-LOnEWaSRG8owO/tnYtiFTjfBxzsQqyExfAVYZ6w/Gyo=";
  };
  couchdb = pin.mkPinnedImage {
    imageName = "docker.io/library/couchdb";
    imageDigest = "sha256:8cf5f8442585c346d2717ff0ad95605731d2f19f67b8367840baa8d3b24ebc31";
    sha256 = "sha256-UwUSwVcyeTFwxGtnUQzH1pJ6dxmb5+68iTy20SFQ3qg=";
  };
  postgres = pin.mkPinnedImage {
    imageName = "docker.io/library/postgres";
    imageDigest = "sha256:f7d23353e1b15400d22ebe31189f4d314b87a4c129cc400c8c2d8d4ca127bf81";
    sha256 = "sha256-vPh9z0HJPSyXK1idaQmpJ09I2Iij6+aTBDf5D7x9vMU=";
    finalImageTag = "15-alpine";
  };
  dashy = pin.mkPinnedImage {
    imageName = "docker.io/lissy93/dashy";
    imageDigest = "sha256:2b9be857a826a4b3dfe95f55ce61a467e63efec1a12ba9e25529f50bf658cfba";
    sha256 = "sha256-IVzqAed1tZEe5AyFdJGmQLU31wUsUnoiSPvT9KK7nlY=";
  };

  # --- vaultwarden ---
  vaultwarden = pin.mkPinnedImage {
    imageName = "docker.io/vaultwarden/server";
    imageDigest = "sha256:1587c45feaa479f1f5e8af3b00eded36bff77bcf1880cf8dbf0541706dd470e0";
    sha256 = "sha256-qlbNqkheenu3s17hboUk+WOvswscsxmoGqUj5HTgHbs=";
  };

  # --- media / books ---
  calibre = pin.mkPinnedImage {
    imageName = "docker.io/crocodilestick/calibre-web-automated";
    imageDigest = "sha256:5e00373854247750cc3e4479b492ae09293ff5e06ed10177f226634d97888679";
    sha256 = "sha256-ImYH1oPyqCw8oVXwDcd3aJRFYUWNEMWtUj4vdBXTi/0=";
  };
  mariadb = pin.mkPinnedImage {
    imageName = "ghcr.io/linuxserver/mariadb";
    imageDigest = "sha256:91de7f701bc7fc3a424b81beafca7a7c6c4c5b7c8be6afd2ae148698695c0b0c";
    sha256 = "sha256-zDYyFpYG/2KjYQu/rCVOwJItiS6ohlJvRzHBF/b9mxw=";
    finalImageTag = "11.4.8";
  };
  grimmory = pin.mkPinnedImage {
    imageName = "docker.io/grimmory/grimmory";
    imageDigest = "sha256:bf6fe21c6e247597f7869664a440b5a34242e2d2940575cae39c17bfaa66dc0b";
    sha256 = "sha256-Ppr6AwikLpojrNhZEVwyk+0woro0mljAm/ej79Ejrzw=";
  };
}
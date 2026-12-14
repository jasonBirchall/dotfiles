{ lib, stdenvNoCC, fetchurl }:

# MozCloud platform CLI. Not in nixpkgs, and its source isn't publicly
# fetchable, so this repackages the GoReleaser binaries from the public bucket
# that Mozilla's Homebrew formula installs from. Hashes are copied from that
# formula.
#
# The Linux builds are statically linked, so no patchelf is needed.
#
# To bump: take version and hashes from the latest mzcld Homebrew formula.
let
  version = "0.3.1";
  sources = {
    aarch64-darwin = {
      arch = "darwin_arm64";
      sha256 = "8ea80b30fc52aaa3f29795c0dd16a6fd9b132ce6604d41068481b18882674775";
    };
    x86_64-linux = {
      arch = "linux_amd64";
      sha256 = "36b418fe31319a6090d00fd7b60cee63a1fcc105c75357b45091eee71209e12f";
    };
    aarch64-linux = {
      arch = "linux_arm64";
      sha256 = "2534db91990cc4b31120166ae7bd88478b67615ba78683f352a2eae3085ae88e";
    };
  };
  system = stdenvNoCC.hostPlatform.system;
  src = sources.${system} or (throw "mzcld: no release binary for ${system}");
in
stdenvNoCC.mkDerivation {
  pname = "mzcld";
  inherit version;

  src = fetchurl {
    url = "https://storage.googleapis.com/moz-fx-platform-shared-global-mozcloud-tools/mzcld/${version}/mzcld_${version}_${src.arch}.tar.gz";
    inherit (src) sha256;
  };

  # The tarball has no top-level directory.
  sourceRoot = ".";

  installPhase = ''
    runHook preInstall
    install -Dm755 mzcld $out/bin/mzcld
    runHook postInstall
  '';

  meta = {
    description = "Unified CLI for the MozCloud platform";
    license = lib.licenses.mpl20;
    platforms = builtins.attrNames sources;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    mainProgram = "mzcld";
  };
}

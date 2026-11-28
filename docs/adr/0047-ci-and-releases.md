# ADR 0047: CI and releases

Status: accepted (the maintainer, 20 November 2026).

## Context

Nothing ran the tests on a push, and nothing published the packages of ADR
0044, so a rescue had to build Rescord itself. The browser tests need the
Playwright of nixpkgs, and the toolchain is pinned by `devenv.lock`.

## Decision

- **`ci.yml` runs inside the devenv shell**, on each push to `main` and each
  pull request: the format, the locked dependencies, a compile of the test
  support with no warning, and `mix test` with PostgreSQL 18 from devenv.
  CI and a machine for development then have one toolchain.
  (Added later: a push to `main` cancels the run of the push before it,
  and ADR 0078 gives `main` a run that no push cancels when it has waited
  an hour for a result.)
- **Under `CI=true`, a missing Playwright driver stops the tests**, so a run
  cannot pass with the browser tests left out.
- **`nix.yml` runs `nix flake check`** with KVM, when a file that the
  package reads for its dependencies changes, and for each release.
- **`release.yml` releases the version of `platform/mix.exs`**, which must
  have a section in `CHANGELOG.md`: for a pushed tag `vX.Y.Z` that names
  it, or from the Actions page on `main`, which then makes the tag. A
  session of Claude Code can push a branch and not a tag, so it starts a
  release from the Actions page. After the flake
  check, it publishes the image to `ghcr.io` for amd64 and arm64, and a
  GitHub release with the two tarballs, `SHA256SUMS`, and the section of the
  changelog.
- **arm64 builds under QEMU** on a runner of amd64. A runner of arm64 is not
  in each plan of GitHub, and a job for a runner that the account does not
  have waits with no error. (Changed later, when the repository became
  public: each architecture builds on a runner of its own, arm64 on
  `ubuntu-24.04-arm`, and a job `manifest` joins the two images, which each
  push by their digest.)
- **A release is a tag on `main`**, after the version and the changelog
  change in one commit. A run from the Actions page refuses a tag that
  exists.
- **A dry run** from the Actions page builds the image and the tarball for
  both architectures, writes the notes, and pushes and publishes nothing. It checks the release workflow after a change.
- **Each release has an SBOM and an attestation** (changed later, issue
  52): BuildKit attaches an SBOM and the provenance (`mode=max`) to the
  image of each architecture, and the job `manifest` checks that the
  joined image keeps them and attests its digest. syft writes a CycloneDX
  SBOM of each tarball, and `actions/attest-build-provenance` attests each
  file of the release. Only the jobs that attest have `id-token: write`
  and `attestations: write`. A dry run writes the SBOMs and attests
  nothing.

## Consequences

- An image or a release of a private repository is private: a rescue needs
  access to the repository, or the maintainer makes the package public.
- The builds under QEMU were slow, and a release took most of an hour.
  With a runner for each architecture, they run side by side.
- The CI of a push costs the minutes of one runner of Linux. The flake
  check runs only for the files of its paths. (Changed later, ADR 0103: CI
  runs in jobs side by side, the tests in parts, and the flake check in each
  run.)

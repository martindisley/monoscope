# Releases

## CI

Every pull request and push to `main` runs `.github/workflows/ci.yml` on macOS:

1. Validate version consistency and shell scripts.
2. Run the unit and real WebKit/local OAuth integration tests (no service credentials).
3. Compile an optimized, universal macOS 13+ app for Apple Silicon and Intel.
4. Verify its ad-hoc signature and upload a ZIP plus SHA-256 checksum as workflow artifacts.

The Cocoa test host has an isolated preferences domain. Xcode UI automation tests remain
available separately; they are not part of this initial CI gate. Workflow artifacts expire
after 14 days. Published GitHub Release assets do not.

## Publish a version

1. Update `MARKETING_VERSION` in `project.yml` and both configurations in
   `Monoscope.xcodeproj/project.pbxproj` to the same stable `X.Y.Z` version.
   `bash scripts/version.sh` checks they agree. App metadata and the About window use it.
2. Commit, open a pull request, and wait for CI before merging to `main`.
3. Tag the merged commit and push the tag:

   ```sh
   git switch main
   git pull --ff-only
   git tag -a v1.1.0 -m "Release Monoscope 1.1.0"
   git push origin v1.1.0
   ```

The `Release` workflow checks the tag matches the version and belongs to `main`, then
reruns CI. Only after tests, build, packaging, and checksums succeed does it publish
`Monoscope-X.Y.Z-universal.zip` and its `.sha256` file with generated release notes.
Build numbers come from the workflow run number. No deployment secrets are required.

Failed publication leaves a draft that can be retried by rerunning the workflow.
Published releases are not overwritten; fixes should receive a new version and tag.
Prerelease tags are not supported by this initial workflow.

## Build and package locally

```sh
bash scripts/test-local.sh
bash rebuild.sh --universal
bash scripts/package-release.sh
```

The app is in `.build/Release/Monoscope.app`; the ZIP and checksum are in `.build/dist/`.
No installation occurs unless `--install` is explicitly passed to `rebuild.sh`.

## Download and install

Download the ZIP and matching checksum from [GitHub Releases](https://github.com/martindisley/monoscope/releases).
In the download directory, verify before extracting:

```sh
shasum -a 256 -c Monoscope-1.1.0-universal.zip.sha256
```

Quit Monoscope, extract the ZIP, and drag `Monoscope.app` to `/Applications`, replacing
the old app. Preferences are stored separately from the app bundle.

**Current signing limitation:** releases are ad-hoc signed for local integrity checks,
but are not Developer ID signed or notarized. Gatekeeper may refuse to open downloaded
builds. Only if you trust the source and have checked the download, use macOS's
**System Settings → Privacy & Security → Open Anyway** option, if offered. If macOS
will not offer an override, build from source locally instead. Do not disable Gatekeeper
globally or remove quarantine attributes automatically.

Developer ID signing and notarization require an Apple Developer account, signing
certificate/private key, and notarization credentials. These are not configured by
this pipeline; adding them later should be a separate, secrets-backed release step.

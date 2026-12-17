# Distribution

Tocaia ships as a Developer ID signed, notarized app for Apple Silicon
on macOS 26 or later. The download name stays the same across versions
so the README points directly to the latest DMG.

## GitHub Actions

CI runs on pull requests and pushes to `master`. It checks localization,
scene IDs and settings, tests both Swift packages and builds the app
from the workspace. Tag builds run the same checks and build the release
in a separate job with a fresh macOS runner.

The release job reads these repository secrets.

| Name | Value |
| --- | --- |
| `APPLE_CERTIFICATE_P12_BASE64` | Base64 of the encrypted Developer ID Application identity, including its private key |
| `APPLE_CERTIFICATE_PASSWORD` | Password for the PKCS#12 export |
| `APPLE_TEAM_ID` | Team ID on the signing certificate |
| `APPLE_API_KEY_ID` | App Store Connect team key ID |
| `APPLE_API_ISSUER_ID` | App Store Connect issuer UUID |
| `APPLE_API_PRIVATE_KEY_BASE64` | Base64 of the complete team key file |

Only the signing step imports the identity into a temporary keychain.
The publication step uses a separate temporary directory for the
notarization key. Both steps remove their temporary files on exit.
Keep keys outside the checkout and restrict tag creation to maintainers.

## Release a version

1. Add user-facing notes in `docs/releases/vX.Y.Z.md` and commit them
   on `master`. Check that CI passes.
2. Run `just release vX.Y.Z` from a clean checkout. The recipe updates
   `MARKETING_VERSION` when needed and pushes the branch and new tag
   together. The workflow checks the tag against the built app.
3. The release job signs the app with hardened runtime and a secure
   timestamp. It creates a compressed disk image with the app and
   an Applications shortcut, signs the image and submits it to Apple.
   A draft holds the image, commit, submission ID and SHA-256 digest.
4. After Apple accepts the image, the workflow staples the ticket to
   the DMG and mounts it read-only. It checks both signatures, the
   shortcut, app version, microphone entitlement and Gatekeeper results.
   The published checksum covers the stapled image.

If Apple takes longer than 45 minutes, rerun the failed job. It checks
the draft commit and matches the image to its original or stapled
digest before resuming. For a rejected submission, review the Apple
notary log, fix the cause and release a new version.

## Homebrew

The [Tocaia tap](https://github.com/c3-oss/homebrew-tocaia) checks for
stable releases hourly. It compares the downloaded image with the
published checksum and GitHub’s asset digest before updating the cask.
To sync immediately after a release, run

```sh
gh workflow run update.yml --repo c3-oss/homebrew-tocaia
```

## Verify a published DMG

Run these commands from the repository root on macOS with
`APPLE_TEAM_ID` set to the signing team ID.

```sh
version=$(gh release view --json tagName --jq .tagName)
mkdir -p build/dist
gh release download "$version" --pattern 'Tocaia-macOS-arm64.dmg*' --dir build/dist --clobber
(cd build/dist && shasum -a 256 -c Tocaia-macOS-arm64.dmg.sha256)
RELEASE_TAG="$version" scripts/verify-dmg.sh build/dist/Tocaia-macOS-arm64.dmg
```

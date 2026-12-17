# Distribution

Tocaia ships as a Developer ID signed, notarized app for Apple Silicon
on macOS 26 or later. The download name stays the same across versions
so the README points directly to the latest ZIP.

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
3. Watch the Release workflow. It signs with hardened runtime and a
   secure timestamp, submits the ZIP to Apple and keeps the submitted
   archive in a draft with its SHA-256 digest, commit and submission ID.
4. After Apple accepts the submission, the workflow staples the ticket
   to the app, creates a fresh ZIP and verifies the extracted app with
   codesign, stapler and Gatekeeper. It publishes the final ZIP, SHA-256
   file and release notes.

If Apple takes longer than 45 minutes, rerun the failed release job.
The job checks the draft digest, commit, signature and app version and
resumes the same submission. For a rejected submission, review the
Apple notary log, fix the cause and release a new version.

## Verify a published ZIP

Run these commands in an empty directory on macOS.

```sh
gh release download --repo c3-oss/tocaia --pattern 'Tocaia-macOS-arm64.zip*'
shasum -a 256 -c Tocaia-macOS-arm64.zip.sha256
ditto -x -k Tocaia-macOS-arm64.zip .
codesign --verify --deep --strict Tocaia.app
xcrun stapler validate Tocaia.app
spctl --assess --type execute --verbose=2 Tocaia.app
```

# Tocaia release check

Read the current scope in `INTENT.md` and the [distribution guide](../../docs/distribution.md).

1. Check the tag format `vMAJOR.MINOR.PATCH`, the target's
   `MARKETING_VERSION` and the corresponding entry in `docs/releases/`.
2. Run the local checks from the repository root.

   ```sh
   just lint
   scripts/test-lint-settings-contract.sh
   (cd TocaiaCore && swift test)
   (cd TocaiaUI && swift test)
   just build-release
   ```

3. Review the staged file list for local config, key material, logs
   and screenshots. Check README installation instructions and links.
4. Verify that Release uses a clean macOS runner, the locked workspace,
   the arm64 destination and the expected Developer ID team.
5. On publication, verify the DMG checksum, signatures, stapled ticket,
   Applications shortcut and Gatekeeper assessments as described in the
   distribution guide. Check that the Homebrew cask matches the release.

Report test results, tag and version, user-visible changes, scope
differences, verification results and blockers.

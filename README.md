# homebrew-colima-ui

A Homebrew tap for [ColimaUI](https://github.com/vnknowledge2014/colima-ui), the desktop GUI for Colima, built from upstream's releases and **signed with a Developer ID and notarized by Apple**.

Upstream's own release DMGs are ad-hoc signed. That means `homebrew/cask` can't carry them, and downloaded copies are blocked by Gatekeeper. This tap fills that gap until upstream ships signed builds of their own.

## Install

```sh
brew install --cask georgeharker/colima-ui/colima-ui
```

This installs `ColimaUI.app` and links the bundled `cui` CLI / MCP server onto your PATH. Apple silicon only.

Update with `brew upgrade --cask colima-ui`. The app's built-in updater is turned off in these builds, so Homebrew stays in charge of what's installed.

## What you're trusting

- **The code** is upstream's, unmodified, at the exact commit named in each release's notes. The only changes are build settings: the version stamp, and pointing the in-app updater away from upstream.
- **The build** runs in this repo's [workflow](.github/workflows/build.yml) on GitHub's runners, never on a personal machine.
- **The signature** is George Harker's Developer ID (team `B8V3694RNX`).

You can check the last two yourself:

```sh
# Was this DMG built by this repo's workflow? From which commit?
gh attestation verify ColimaUI_<version>_aarch64.dmg -R georgeharker/homebrew-colima-ui

# Who signed the app, and is it notarized?
codesign -dv --verbose=2 /Applications/ColimaUI.app 2>&1 | grep -E 'Authority|TeamIdentifier'
spctl -a -vv /Applications/ColimaUI.app   # expect: source=Notarized Developer ID
```

## How builds work

A daily scheduled run checks upstream's latest release. If it's newer than the cask, the workflow builds it in four jobs:

1. **plan**: resolves the upstream tag and pins its commit SHA.
2. **build**: runs upstream's build, unsigned, in a job with **no secrets**.
3. **sign**: signs every executable with the hardened runtime, notarizes and staples the app, then builds, signs, notarizes and staples the DMG. This job holds the secrets and **runs no upstream code**, so a compromised dependency can't reach the certificate or the notary key.
4. **publish**: attests build provenance, creates the release (with upstream's LICENSE and NOTICE attached), and bumps the cask.

To build by hand, run the workflow from the Actions tab. You can optionally pass a version and `force`.

## License

ColimaUI is MIT-licensed by vnknowledge2014; each release carries its LICENSE and NOTICE. The tap's own files (cask, workflow, README) are MIT-licensed; see [LICENSE](LICENSE).

## Maintainer setup

The workflow needs these repository secrets:

| Secret | What it is |
|---|---|
| `APPLE_CERTIFICATE` | Base64 of a `.p12` export of the *Developer ID Application* certificate **with its private key** |
| `APPLE_CERTIFICATE_PASSWORD` | The password chosen when exporting the `.p12` |
| `APPLE_API_KEY_P8` | Contents of an App Store Connect API key (`AuthKey_XXXX.p8`) |
| `APPLE_API_KEY_ID` | That key's ID |
| `APPLE_API_ISSUER` | The issuer ID shown on the App Store Connect *Integrations* page |

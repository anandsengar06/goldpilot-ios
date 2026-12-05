# GoldPilot iPhone app

A small full-screen web wrapper (WKWebView) for a self-hosted dashboard. On first launch it asks for the server
address and the access key; the key is stored in the iOS Keychain on the phone only. The repository holds no
addresses or keys.

Build an unsigned .ipa: run the "ios-unsigned-ipa" workflow in GitHub Actions (Actions tab, Run workflow), download
the artifact, install it with Sideloadly using your Apple ID.

# Signing and releasing

Overview: [README-full.md](README-full.md#releasing).

## Contents

- [Signing](#signing)
- [Releasing](#releasing)

## Signing

The release workflow signs with a key **you** make and keep.

- No script makes a key, and none belongs in the repository (`.gitignore`
  refuses the usual names).
- An app can only be updated by an APK signed with the same key.

```sh
keytool -genkeypair -v -keystore axross-amp-release.jks -storetype PKCS12 \
  -alias axross-amp -keyalg RSA -keysize 4096 -validity 10000
base64 -w0 axross-amp-release.jks        # the value of AMP_KEYSTORE_BASE64
keytool -list -v -keystore axross-amp-release.jks -alias axross-amp | grep SHA256
```

On GitHub, Settings → Environments → **release** (consider "Required reviewers"
so a release waits for your click), **environment secrets**:

| Secret | What it is |
|---|---|
| `AMP_KEYSTORE_BASE64` | the keystore (PKCS12 or JKS), base64 in one line |
| `AMP_KEYSTORE_PASSWORD` | the keystore's password |
| `AMP_KEY_ALIAS` | the key's alias (`axross-amp` above) |
| `AMP_KEY_PASSWORD` | the key's password (with PKCS12: the keystore's) |

Recommended **repository variable** (Settings → Secrets and variables → Actions
→ Variables):

| Variable | What it is |
|---|---|
| `AMP_CERT_SHA256` | the certificate's SHA-256 (colons or not): the release fails if the APK is signed by any other certificate |

- The workflow uses no other secret (the release is made with the run's own token).

## Releasing

1. Set the version in `Cargo.toml` (and `Cargo.lock`) and `amp.versionCode` in
   `android/gradle.properties` (the build checks that they agree).
2. Give `CHANGELOG.md` its `## X.Y.Z - date` section.
3. Add `fastlane/metadata/android/<locale>/changelogs/<versionCode>.txt`
   (en-US and de-DE; 500 characters at most).
4. Tag `vX.Y.Z` and push the tag.

What `release.yml` then does:

- checks that tag, `Cargo.toml` and `CHANGELOG.md` name one version;
- runs the whole CI;
- builds and signs the arm64-v8a APK, verifies the signature, attests the provenance;
- makes a **draft** release with both APKs and `SHA256SUMS`. You look at it and publish.

Notes:

- `versionCode` = major * 10000 + minor * 100 + patch (0.1.1 is 101).
- Store texts and pictures: `fastlane/metadata/android/` (English, German),
  read by F-Droid from the source. Other stores: [docs/stores/](stores/).

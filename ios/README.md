# iOS build contract

This directory is reserved for the chosen source-build client. There is no Xcode project, game source or buildable target here today.

The workflow checks packaging script syntax on pull requests and on manual dispatch. Dispatch with **Build unsigned IPA** enabled after providing:

- `ios/UnionX.xcodeproj` and a committed shared `UnionX` scheme whose Release archive installs the single iOS app.
- Native ARM64 iPhoneOS dependencies, a deployment target tested on the intended iOS versions, and locked or checked-in dependency metadata. Update the workflow alongside any project or scheme rename.
- A redistributable build configuration that excludes original archives, game assets and data, and private inputs. Resolve signing-dependent capabilities as part of the source target design.

The workflow uses `macos-15`, records the selected Xcode and SDK, archives for generic iOS with signing disabled, and packs `Payload/<product>.app`. Pin an exact installed Xcode version once the source target establishes its SDK requirements. The packager checks the app metadata, main executable ARM64 slice and Mach-O device platform, and rejects a signature or embedded profile on the main app. The first target should avoid app extensions or embedded code until their slice, signature and entitlement checks are added. Retention is seven days. The unsigned archive is for downstream signing and provisioning. Installation and play must be verified on a device.

Local Cloud check:

```sh
bash -n tools/ci/package-unsigned-ipa.sh
```

See [the original-client preflight](ORIGINAL-CLIENT.md) for the first Phase 2 compatibility check.

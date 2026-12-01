# Roadmap

The first release gate is an end-to-end story quest on a modern ARM64 iPhone using the Re-Union-X service. The final target is a sideloadable iOS build with on-device saves and offline quests. See [the upstream and compatibility audit](docs/UPSTREAM-AUDIT.md) for evidence and licensing.

## 0. Pin the baseline and qualify inputs

- Create the project fork from the audited Re-Union-X revision. Bring over this workspace's docs and iOS tooling while preserving the original server, resource tools and Android entry points. Compare with upstream using existing stage-data checks and an Android regression run when authorized inputs and its Windows bench are available.
- Inventory authorized client builds and resource inputs by version, region and hash. Identify who can provide the private pack tools, necessary master data and minimal first-quest resources, and agree on their permitted use. Use ignored local paths and keep them off public runners and artifacts.
- Define a first-quest manifest and a clean-account fixture with an actual stage, playable loadout, required assets and expected results. Use the earliest reachable story quest after the required tutorial.

## 1. Resolve the iOS client choice

- **Original-client gate.** On the target iPhone, use an authorized install of WW 4.3.1 if available. Record the hardware, iOS version, build, launch result, first connection, TLS trust, and whether bootstrap can reach a controlled Re-Union-X instance. Compare the iOS request and response sequence with the existing Android profile. Inspect public bundle metadata and authorized logs. Stop this track if authorized installation or endpoint configuration is unavailable.
- **Source-build gate.** If the original-client track fails, obtain explicit reuse terms for KHUx-Native and verify rights to any Recomp rewrite or engine changes. Pin the actual Recomp gitlink. Inventory guest pointers, addresses and vtable dependencies, missing imports, data/static initializers, renderer and SDK compatibility. Prove a dependency builds for iPhoneOS ARM64 and exercise a representative texture, animation, touch and audio path on a device. Specify who will supply v1.0.1-to-4.3.1 protocol and resource translation if that version gap remains.
- Record the path selected with evidence. A usable original-client test can establish service compatibility while source-build feasibility is still unresolved. A rights-cleared source build is the intended route for unsigned IPA production if no authorized original-client build path exists.

## 2. Complete one connected quest

1. Start the pinned Re-Union-X server from Cloud with a dedicated test profile. Supply a reachable HTTPS endpoint where the chosen client supports one. Use a separate disposable account and record redacted protocol and crash traces.
2. Validate bootstrap, login, master/resource versions, required tables and file integrity. Reach quest selection on the physical device.
3. Enter and play the chosen quest through actual touch input, rendering and combat, then submit completion, receive rewards, and return to quest selection.
4. Force quit and relaunch. Confirm server-backed progression and exercise a retry of completion to detect duplicate rewards. Preserve versioned evidence and distinguish any missing assets or workarounds from a full pass.

## 3. Stabilize the connected build and delivery

- Expand quest coverage after the first quest passes. Keep platform profiles versioned and run service/schema tests in Cloud against synthetic fixtures, then real regression play with authorized data.
- Add the real Xcode target, lock Xcode and dependencies, and run the [macOS workflow](ios/README.md) with redistributable inputs. Verify dependency linkage and review asset provenance before uploading packages.
- Test installation and launch on a physical ARM64 iPhone via an authorized signing and provisioning flow. Automate signing separately if the project obtains the credentials and authorization. A successful archive alone establishes packaging.

## 4. Move the proven quest path offline

- Map the state used by the connected quest into local storage and a service boundary. Start with the same validated request semantics, then choose an in-process implementation suitable for iOS app lifecycle and sandboxing.
- Use versioned saves, atomic updates and idempotent reward commits. Define migrations, recovery and user-controlled backup/restore. Keep the remote progression path available during validation.
- Stage the minimal authorized local resources before enabling offline play. In airplane mode, cold launch, load the save, finish a real quest, restart and verify progress. Test resource or save failure recovery on device. Expand to the supported campaign and defer Photon multiplayer until after the single-player loop is stable.

## Phase 2 implementation decision

Proceed with the independent SwiftUI client against the pinned Re-Union-X service. The original-client preflight remains open in parallel. The first implementation establishes the iOS build, wire protocol, player inspection, cached quest list, and asset import. The connected gameplay gate still requires resource loading, rendering, combat, reward application, and a cold-restart check on a physical iPhone.

## Phase 3 implementation decision

The user reported a signed Phase 2 launch on a physical iPhone 13 with all three tabs rendering and navigation working. The iOS version and connected quest behavior were not recorded. Phase 3 puts a standalone original offline quest first and retains the connected client in Settings. Upstream campaign data stays subject to provenance review and connected gameplay remains an open verification track.

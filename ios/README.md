# Native iOS client

The UnionX SwiftUI app targets iPhoneOS 17 or later. It connects to an existing Re-Union-X server, retrieves the player and story stage list, joins available stage master rows, and stores the last successful snapshot on device. The Files picker imports authorized files into app-local storage. Imported files are catalogued for future consumption.

Enter your server's HTTPS origin in Connection. Configure upstream `KHUX_SESSION_BASE` to the same origin, including the port, and use a certificate trusted by the iPhone. The pinned upstream serves one save per process. Use a dedicated server instance for each test player. A newcomer can inspect stage data without creating a player. An existing server save is needed to exercise the existing-player login flow. The app does not retain session keys or tokens across refreshes.

The macOS workflow compiles the protocol fixture harness and archives the app for generic ARM64 iPhoneOS. Pull requests touching the iOS files and manual dispatch with **Build unsigned IPA** enabled run the archive and upload. The unsigned IPA needs downstream signing and provisioning. It contains no game data or assets.

Fixtures use synthetic IDs and keys with request and response shapes from `server/server.js` at `febb056`, including its AES-CBC and MD5 stage file format. Test coverage includes bootstrap, login, newcomer behavior, origin checks, stage retrieval and a snapshot serialization round trip. Fixture success establishes protocol behavior against this contract. Live server behavior and physical-device launch and gameplay require separate verification.

The [original-client preflight](ORIGINAL-CLIENT.md) remains available as a separate compatibility investigation.

## Offline play

The native client opens to its portrait quest journal. The Lantern Marsh is an original, bundled quest that uses no remote files or accounts. Tap open tiles to walk, select medals during encounters, and reach the lantern after clearing every sentinel. The first completion awards stars and writes offline progress atomically. The quest can be replayed, and an interrupted attempt starts over. The Phase 2 connection and import tools are under **Settings**.

### Authorized quest packs

The file importer detects UTF-8 JSON with `format: "unionx-quest-v1"` by content. The package has a `quest` object with `id`, `title`, `rows` (equal-width strings using `#` and `.`), `start` and `exit` (zero-based `x` and `y`), `reward`, and `enemies` (each with `id`, `name`, `cell`, `health`, `power`, and `affinity` of `ember`, `tide`, or `thorn`). An optional `portraitPNG` holds base64 PNG bytes up to 2 MB and 1024 × 1024. The importer validates the map and encounters, decodes the image into a fixed local file, and lists the playable quest in the journal. Use unique quest IDs because rewards are tracked by ID. Other file formats, including the original encrypted BGAD packages, require a separate authorized format integration.

**Upstream data review.** In the pinned Re-Union-X revision `febb056`, the stage master is read from the operator's untracked `server/master_data` directory. The setup uses original and reconstructed content with different provenance. Its MIT grant covers original upstream code and documentation. Packaging the campaign requires file-level redistribution rights and a format adapter that maps stage, room, enemy, medal and reward records into the local engine. This build bundles the original Lantern Marsh quest. [Upstream license](https://github.com/Re-Union-X/Re-Union-X/blob/febb056eb8cbc1ad56a243648f58e5e96bc04fd4/LICENSE) · [Third-party notices](https://github.com/Re-Union-X/Re-Union-X/blob/febb056eb8cbc1ad56a243648f58e5e96bc04fd4/THIRD_PARTY_NOTICES.md)

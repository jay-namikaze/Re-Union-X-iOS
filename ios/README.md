# Native iOS client

The UnionX SwiftUI app targets iPhoneOS 17 or later. It connects to an existing Re-Union-X server, retrieves the player and story stage list, joins available stage master rows, and stores the last successful snapshot on device. The Files picker imports authorized files into app-local storage. Imported files are catalogued for future consumption.

Enter your server's HTTPS origin in Connection. Configure upstream `KHUX_SESSION_BASE` to the same origin, including the port, and use a certificate trusted by the iPhone. The pinned upstream serves one save per process. Use a dedicated server instance for each test player. A newcomer can inspect stage data without creating a player. An existing server save is needed to exercise the existing-player login flow. The app does not retain session keys or tokens across refreshes.

The macOS workflow compiles the protocol fixture harness and archives the app for generic ARM64 iPhoneOS. Pull requests touching the iOS files and manual dispatch with **Build unsigned IPA** enabled run the archive and upload. The unsigned IPA needs downstream signing and provisioning. It contains no game data or assets.

Fixtures use synthetic IDs and keys with request and response shapes from `server/server.js` at `febb056`, including its AES-CBC and MD5 stage file format. Test coverage includes bootstrap, login, newcomer behavior, origin checks, stage retrieval and a snapshot serialization round trip. Fixture success establishes protocol behavior against this contract. Live server behavior and physical-device launch and gameplay require separate verification.

The [original-client preflight](ORIGINAL-CLIENT.md) remains available as a separate compatibility investigation.

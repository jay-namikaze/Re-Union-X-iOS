# Original iOS client preflight

Phase 2 starts with the original-client gate in the roadmap. The Cloud-side inspector reads an authorized IPA in place using Python 3. It reports the bundle version and build, minimum OS, executable CPU and platform, linked libraries, and the value of each slice's encryption load command. It neither extracts files nor writes output unless redirected. Keep inputs and any private report under the ignored `private/` directory.

```sh
python3 ios/tools/inspect_ipa.py private/client.ipa
```

Look for the intended WW 4.3.1 release and confirm the region independently from the build's provenance. A device ARM64 slice is a prerequisite for the target iPhone. A positive `cryptid` reports that the archive marks the corresponding slice as encrypted. Bundle metadata alone cannot establish signature validity, required entitlements, supported installation, or compatibility with current iOS.

After an authorized installation, qualify launch and connection on the physical iPhone using an endpoint the client supports. Record client build and region, phone model, iOS version, upstream/server revision, launch result, first observed request and trust result, and resource/master manifest IDs if reached. Use an isolated test identity and redact secrets or personal identifiers before recording evidence. Do not advance to quest verification until login and the required resources load.

Current evidence is limited to synthetic executables in Cloud. No original client file or device observation was available.

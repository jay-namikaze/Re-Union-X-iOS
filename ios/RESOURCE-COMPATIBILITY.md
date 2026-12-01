# Resource compatibility

See [Preparing authorized WW 4.3.1 resources](RESOURCE-PREPARATION.md) for storage paths, extraction and LWF dependencies.

Open **Resources** and select an already-extracted directory in Files. The index preserves relative paths and resolves sibling textures and room dependencies, including a directory that wraps the `map/` root. Alternatively, select a standard stored/deflate ZIP (64 MiB archive limit) or a loose texture. Files stay with their provider and the directory remains open for the app session. Pinch and drag to inspect a preview. Select a texture or sprite frame as an overlay before opening a room to display it over the base layer.

| Format | Implemented | Remaining |
| --- | --- | --- |
| Resources | Recursive folder discovery; selective in-memory ZIP extraction with size and CRC checks | BGAD/BGI download packs use game-specific containers, revision-specific indexes and helpers kept outside the public tree. Use an authorized already-extracted directory. |
| Textures | ImageIO PNG and BTF 1/8/9 with premultiplied color, palette expansion and crop placement | BTF half-resolution variant and other texture types. |
| Maps | BMI base-layer alias, dimensions, row-major 256 px tile lookup and display | Verify real room coordinates on device. Additional tiled/image layers, LWF objects, collision, jumps and room transitions are unimplemented. |
| Sprites and animation | Cocos2d plist format 2 unrotated crops and manual or timed filename-order playback | Actual LWF timelines, sprite bindings, frame offsets, trim/origin, and animation events. |
| UI | Upstream layout tool identifies CocoStudio 1.x widget trees, coordinates and referenced textures | Layout parsing, animation, widget events and layout/font fidelity. |
| Quest and gameplay | Phase 2 still reads authentic server stage IDs, progression and stage master rows | Join stage IDs to matching STG/MAP room records. Movement and camera parity need collision, coordinate conventions and original runtime evidence. Enemy encounters need stage parts, enemy placements and rules. Keyblade, medal slots and battle need equipment state and verified client behavior. No gameplay scripts or complete runtime were validated for reuse. |

### Source inspection

The pinned Re-Union-X source documents the original Cocos2d-x client, its texture formats, room metadata, and separate stage and placement files. The viewer uses an independent Swift implementation based on the documented layouts. It ships no game resources. Use user-authorized PNG/BTF exports, BMI metadata and corresponding tiles, and supported atlas files. [Texture layout](https://github.com/Re-Union-X/Re-Union-X/blob/febb056eb8cbc1ad56a243648f58e5e96bc04fd4/recon/tools/btf.py) · [Room dependencies](https://github.com/Re-Union-X/Re-Union-X/blob/febb056eb8cbc1ad56a243648f58e5e96bc04fd4/recon/tools/check_rooms.py) · [STG/MAP formats](https://github.com/Re-Union-X/Re-Union-X/blob/febb056eb8cbc1ad56a243648f58e5e96bc04fd4/recon/tools/mapfile.py) · [CocoStudio widget inspection](https://github.com/Re-Union-X/Re-Union-X/blob/febb056eb8cbc1ad56a243648f58e5e96bc04fd4/recon/tools/layout_tree.py)

KHUx-Native documents its modified Cocos2d-x 3.2, CocoStudio and LWF dependencies. Its Windows i686 loader/ABI adapters depend on an Android ELF image and lack a verified reuse grant. KHUx-Recomp provides a behavioral reference for v1.0.1. Its MIT grant applies to original tools and docs and excludes game-derived code. The ARM32 guest layouts, lifted fallbacks and Windows host are separate engineering dependencies. No code from either was integrated. [Native build and dependencies](https://github.com/thethiny/KHUx-Native/blob/a0af10295021dfc395d3d08815b84afed8c2a09e/docs/LIBRARIES.md) · [Recomp license](https://github.com/thethiny/KHUx-Recomp/blob/7ff0d64f2d9b029cfff44fdb13ffd537f488a04a/LICENSE)

The automated fixtures generate a synthetic room and textures, test ZIP and directory lookup, validate palette and raw RGBA bytes, and check atlas crops. An authorized game resource set and a physical-device capture are still needed to verify real map and sprite compatibility.

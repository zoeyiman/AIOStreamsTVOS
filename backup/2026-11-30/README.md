# November 30, 2026 backup

The repository root holds the exact application source snapshot. Earlier checkpoints are in commits `6d70a9b` and `c2de0eb`. Patches 0110 through 0114 can be applied by the normal web build script.

- `aiostreams-black-white.css` is the standalone custom CSS file as found in the workspace.
- `previews/` is the set of design previews delivered that day.
- `xcode/` archives the generated project configuration, including local signing identifiers, and its resolved Swift package versions. These files are for reference and do not change the normal XcodeGen build.

Generated web bundles, package caches, and Xcode user state stay in the original checkout.

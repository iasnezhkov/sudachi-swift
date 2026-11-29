# Changelog

All notable changes to this project are documented here. The format is based on
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project aims
to follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.3.1] - 2026-11-29

Backwards-compatible update on `sudachi.rs 0.7.0` verified against `SudachiDict v20261015`. Adds Mac Catalyst and visionOS slices, additive `sudachi.rs` 0.7 dictionary and text-normalization APIs, embedded resource fallback, hot-path improvements, and dependency security fixes.

### Added
- **Mac Catalyst and visionOS slices:** `Sudachi.xcframework` now ships six Apple arm64 dynamic frameworks (iOS device, iOS simulator, Mac Catalyst 17+, macOS 14+, visionOS 1+ device, and visionOS 1+ simulator), each with a matching `.dSYM` and `LC_BUILD_VERSION` / `Info.plist` verification in `scripts/build-ios.sh`. Both `Package.swift` manifests declare `.visionOS(.v1)`.
- **Additive `sudachi.rs` / `SudachiPy` 0.7 APIs:**
  - `SudachiDictionary.openEmbedded(systemDictionary:userDictionaries:)` (and path-based `openEmbedded(systemDictPath:userDictPaths:)`) to load a dictionary using only the default resource files embedded in `sudachi.rs`.
  - `SudachiDictionary.tokenizer(mode:)` factory (defaults to `.c`), matching `SudachiTokenizer(dictionary:mode:)`.
  - `SudachiDictionary.lookup(surface:)` (indexed lookup with query normalization) and `lookupAllEntries(surface:)` (full public lexicon scan).
  - `SudachiDictionary.posOf(posId:)` to resolve a 6-component POS array from a `posId` (such as `MorphemeLite.posId`).
  - `SudachiDictionary.textNormalizer()` and standalone `SudachiTextNormalizer()` for pre-tokenization input normalization without running morphological analysis.
  - `SudachiDictionary.oovMorpheme(posId:surface:reading:normalizedForm:dictionaryForm:)` for constructing grammar-validated OOV morphemes.
  - `SudachiTokenizer.mode()` to inspect the tokenizer's configured default split mode.
- `cargo audit --deny unsound` check in CI.

### Changed
- **Embedded config and `.def` fallback:** the wrapper now uses `ConfigBuilder::from_embedded()` (removing the bundled `default_config.json`) and appends `PathResolver::push_embedded()` behind the caller's resource directory. Custom `char.def`, `unk.def`, and `rewrite.def` files next to the dictionary still take precedence when present; missing files fall back to the defaults embedded in `sudachi.rs`.
- **Tokenizer guards and hot-path efficiency:** `SudachiTokenizer` restores `Mode` and `InfoSubset` via an RAII guard so errors or panics cannot leak state across calls. `tokenizeLite*` and `tokenizeMany*` decode only the `InfoSubset` fields `MorphemeLite` consumes and reuse one `MorphemeList` across batches.
- **Dependencies and build toolchain:**
  - Switched `sudachi` in `crates/sudachi-swift-uniffi/Cargo.toml` to a direct Cargo `git` + `rev` pin on `v0.7.0` (`5de0410b`), removing `third_party/sudachi.rs.pin` and `scripts/fetch-sudachi-rs.sh`.
  - Upgraded `uniffi` to `0.33.0` and `parking_lot` to `0.13.0` (declaring `rust-version = "1.95"`), and regenerated `Sudachi.swift`.
  - Updated `Cargo.lock` to resolve `RUSTSEC-2026-0186` (`memmap2 0.9.12`), `RUSTSEC-2026-0190` (`anyhow 1.0.105`), and `RUSTSEC-2026-0486` (`rustix 1.1.6`).
  - Moved CI and release workflows to `macos-26` (keeping deployment floors at iOS 17 / macOS 14 / visionOS 1), pinned CI and docs to `SudachiDict v20261015`, and added a generated-bindings drift check (`git diff --exit-code`) to both workflows.
- Updated `NOTICE` to document `uniffi_core` (MPL-2.0, linked into the framework binary) and `rewrite.def`.

### Fixed
- `scripts/fetch-dictionary.sh` no longer trips over what an earlier run left in `dictionaries/`. It took the first `sudachi-dictionary-*` directory it found as the one it had just unpacked, so a leftover from an interrupted run could be installed as the dictionary and still exit 0. The next run then stopped at unzip's overwrite prompt. Downloads now unpack in a private directory that is removed on any exit, including Ctrl-C. A dictionary in the wrong format is replaced only once its successor is unpacked, so a failed download no longer deletes it.
- `scripts/fetch-dictionary.sh` now checks the v1 `.dic` header date when an explicit version argument is passed, replacing an older cached dictionary instead of skipping the download.
- `SudachiDictionary(systemDictionary:userDictionaries:)` now converts file URLs with `path(percentEncoded: false)` so paths containing spaces or non-ASCII characters load reliably, and `Morpheme.range(in:)` advances the upper scalar index from `lower` instead of re-walking from `startIndex`.
- `SudachiError::classify` now maps `NoOOVPluginProvided`, `PluginError`, `InvalidCharacterCategoryType`, `InvalidPartOfSpeech`, `InvalidUtf16FromNom`, and `NomParseError` to `.ConfigInvalid` or `.DictionaryInvalid` instead of falling back to `.Tokenization`.

## [0.3.0] - 2026-09-28

Moves to sudachi.rs 0.7.0 and the v1 dictionary format. Upstream calls 0.7.x an
intermediate series before its 1.0 and warns that even patch releases may change
behaviour, so each sudachi-swift release pins one exact sudachi.rs version.

Verified against SudachiDict v20260723.1, the first official v1 release.

**Upgrading from 0.2.x:** replace the system dictionary with a v1 build, replace
`char.def`, and add `rewrite.def` next to it (details below).
`scripts/fetch-dictionary.sh` produces exactly this layout.

### Changed
- **Breaking (Swift API):** `Morpheme.synonymGroupIds` is now `[Int32]`, was
  `[UInt32]`. Upstream changed the lexicon accessor to return signed ids
  (sudachi.rs #357, which also renamed the dictionary field to the plural
  `synonym-group-ids`).
- Pinned sudachi.rs to v0.7.0 (`1d86a05b`, 2026-09-18). The 0.7 config
  rework (upstream #346) removed `ConfigBuilder::resource_path`, so the wrapper
  now installs a `PathResolver` rooted at the caller's resource directory —
  same single-directory behaviour as before.
- **Analysis results change** for the same text and dictionary: sudachi.rs 0.7
  picks the lattice path with the lowest *total* cost (upstream #323) and
  measures character-category runs correctly (#326). Loading also refuses a
  user dictionary that was built for a different system dictionary (#335),
  throwing `SudachiError.DictionaryInvalid`.
- **The dictionary must now be in the "v1" binary format**: 0.7 rejects the v0
  format outright, and loading one throws `SudachiError.DictionaryInvalid`.
  `scripts/fetch-dictionary.sh` fetches v1 by default
  (`SUDACHI_DICT_FORMAT=v0` restores the legacy path) and replaces an existing
  `.dic` that is in the wrong format instead of skipping the download.
- **The resource files must come from 0.7 too.** 0.7 no longer accepts the
  `NOOOVBOW2` category that 0.6.x's `char.def` uses on its zero-width-joiner
  line (0.7's copy has `NOOOVBOW NOOOVEOW` there), and it needs `rewrite.def`
  next to `char.def` and `unk.def`: 0.7's `DefaultInputTextPlugin` resolves it
  through the config path resolver, and a resource directory without it fails
  the dictionary load. `scripts/fetch-dictionary.sh` now stages `rewrite.def`
  as well. An app moving from 0.2.x replaces its dictionary and `char.def` and
  adds `rewrite.def`; a leftover 0.6 `char.def` throws
  `SudachiError.DictionaryInvalid` ("Invalid type NOOOVBOW2").

### Fixed
- `scripts/fetch-dictionary.sh` refreshes the copied `.def` resources by
  comparing contents rather than modification times. A checkout can produce
  files older than the copies already in `dictionaries/`, in which case the
  stale copies survived every re-run.
- CI's dictionary cache key now includes the dictionary format and the
  sudachi.rs pin, so bumping the pin can no longer leave `.def` files from an
  older upstream commit behind a cache hit.

## [0.2.0] - 2026-09-19

### Changed
- **The xcframework now ships dynamic frameworks instead of static archives.**
  Xcode's previews JIT cannot materialise symbols out of static-archive members,
  so in a consuming app every `#Preview` whose object referenced the FFI symbols
  failed to link (`Symbols not found: _uniffi_sudachi_swift_…`). Each slice is
  now a `sudachi_swiftFFI.framework` wrapping the Rust cdylib, which Xcode
  embeds and signs automatically. The Swift API is unchanged; consumers only
  need to update.
- Running the Swift tests under Swift Build needs a symlink bridge: it copies
  the framework beside `Products/Debug/PackageFrameworks` but only rpaths *into*
  that directory, so `scripts/coverage.sh` links the two before testing.
- The wrapper crate no longer builds a `staticlib`; nothing consumed the 31 MB
  archive once the xcframework went dynamic.

### Added
- **Per-slice `.dSYM`s in the xcframework.** The release profile emits
  line-tables-only debug info, `scripts/build-ios.sh` lifts a `.dSYM` with
  `dsymutil` before stripping each framework binary, and `-create-xcframework`
  gets a `-debug-symbols` per slice. Previously there were no symbols to ship at
  all: consuming apps got `Upload Symbols Failed … did not include a dSYM` on
  every TestFlight upload, and Rust frames in crash reports resolved no further
  than the nearest exported `uniffi_*` symbol. The shipped binaries are as
  stripped as before (2.2 MB, 153 exported symbols per slice), and even with the
  `.dSYM`s the release archive drops from 29.5 MB to 10 MB — a linked dylib is a
  fraction of the static archive it replaces.
- `scripts/build-ios.sh` verifies every slice before packaging it: it must be a
  dylib, carry no embedded LLVM bitcode, export every FFI symbol the generated
  header declares, and ship a `.dSYM` whose UUID matches the binary.
- Frameworks carry an `Info.plist` with the deployment targets declared in
  `Package.swift`, and the Rust builds are pinned to those same targets.
- A `.spi.yml` manifest, so the [Swift Package Index](https://swiftpackageindex.com)
  builds and hosts the DocC documentation for the `Sudachi` module, and a DocC
  landing page for it (`Sudachi.docc`): an overview, a quick start, and the API
  grouped by task instead of by kind of symbol.

## [0.1.1] - 2026-07-27

### Changed
- **sudachi.rs is no longer a git submodule.** SwiftPM initialises submodules
  recursively on every fresh package checkout, so consumers of this package were
  cloning the entire `sudachi.rs` history — hundreds of megabytes of sources
  nothing in the Swift package graph reads — before compiling a single file, and
  on cold CI that could stall a build for tens of minutes. The Swift package is
  unaffected in every other way: same products, same API, same prebuilt
  `.xcframework`. Consumers only need to update to this version.
- Building from source now fetches the pinned upstream sources on demand:
  `third_party/sudachi.rs.pin` holds the commit SHA and
  `scripts/fetch-sudachi-rs.sh` checks it out (shallow) into the gitignored
  `third_party/sudachi.rs/`. `scripts/build-ios.sh` and
  `scripts/fetch-dictionary.sh` call it automatically; `git clone
  --recurse-submodules` is no longer needed.

## [0.1.0] - 2026-07-16

First public release.

### Added
- Swift bindings to [sudachi.rs](https://github.com/WorksApplications/sudachi.rs)
  (pinned to v0.6.11) via UniFFI: `SudachiDictionary`, `SudachiTokenizer`,
  `Morpheme`, `SplitMode` (A/B/C), and a `SudachiError` taxonomy conforming to
  `LocalizedError`.
- `tokenize` / `tokenizeWithMode` — full-fidelity tokenization, including
  re-tokenizing a substring at a different granularity.
- Lean API: `MorphemeLite` (compact morpheme with `partOfSpeech` pre-joined and
  an integer `posId`) via `tokenizeLite` / `tokenizeLiteWithMode` — roughly half
  the FFI marshalling of the full path.
- Batch API: `tokenizeMany` / `tokenizeManyWithMode` — many strings in a single
  FFI crossing under one lock, for document/catalog-scale workloads.
- Codepoint-based morpheme offsets (`begin`/`end`) safe for Swift `String`
  indexing, plus the `Morpheme.range(in:)` convenience.
- `SudachiDictionary(systemDictionary:userDictionaries:)` — URL-based
  convenience initializer matching the `fetch-dictionary.sh` directory layout.
- `katakanaToHiragana` helper for furigana display.
- Distribution: SPM package with a prebuilt binary `.xcframework`
  (arm64 iOS device / simulator / macOS); iOS 17+, macOS 14+.
- Tooling: build, dictionary-fetch, lint, and coverage scripts; CI with
  rustfmt + clippy + swift-format and 100% line-coverage gates on the
  hand-written layers; manual release workflow that rewrites the binary
  target URL/checksum atomically with the tag.

[Unreleased]: https://github.com/iasnezhkov/sudachi-swift/compare/v0.3.1...HEAD
[0.3.1]: https://github.com/iasnezhkov/sudachi-swift/releases/tag/v0.3.1
[0.3.0]: https://github.com/iasnezhkov/sudachi-swift/releases/tag/v0.3.0
[0.2.0]: https://github.com/iasnezhkov/sudachi-swift/releases/tag/v0.2.0
[0.1.1]: https://github.com/iasnezhkov/sudachi-swift/releases/tag/v0.1.1
[0.1.0]: https://github.com/iasnezhkov/sudachi-swift/releases/tag/v0.1.0

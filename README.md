<div align="center">

# sudachi-swift

**On-device Swift bindings for [Sudachi](https://github.com/WorksApplications/sudachi.rs) (`sudachi.rs`), the Japanese morphological analyzer, via Mozilla UniFFI.**

<p>
  <a href="https://github.com/iasnezhkov/sudachi-swift/actions/workflows/ci.yml"><img alt="CI" src="https://img.shields.io/github/actions/workflow/status/iasnezhkov/sudachi-swift/ci.yml?style=flat-square&label=CI&labelColor=18181b"></a>
  <a href="https://github.com/iasnezhkov/sudachi-swift/releases"><img alt="Release" src="https://img.shields.io/github/v/release/iasnezhkov/sudachi-swift?style=flat-square&label=release&color=2d4a6b&labelColor=18181b"></a>
  <a href="Package.swift"><img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-27272a?style=flat-square&labelColor=18181b"></a>
  <a href="Package.swift"><img alt="Platforms" src="https://img.shields.io/badge/platforms-iOS%2017%2B%20%7C%20macOS%2014%2B%20%7C%20visionOS%201%2B-27272a?style=flat-square&labelColor=18181b"></a>
  <a href="LICENSE"><img alt="License" src="https://img.shields.io/badge/license-Apache--2.0-27272a?style=flat-square&labelColor=18181b"></a>
</p>

<p>
  <a href="#installation">Installation</a>
  &nbsp;&middot;&nbsp;
  <a href="#quick-start">Quick Start</a>
  &nbsp;&middot;&nbsp;
  <a href="#the-dictionary">Dictionary</a>
  &nbsp;&middot;&nbsp;
  <a href="#api-surface">API</a>
  &nbsp;&middot;&nbsp;
  <a href="docs/ARCHITECTURE.md">Architecture</a>
  &nbsp;&middot;&nbsp;
  <a href="CHANGELOG.md">Changelog</a>
</p>

</div>

Tokenization runs **on-device** with no server round-trip and no fork of `sudachi.rs`. Just as
[SudachiPy](https://github.com/WorksApplications/sudachi.rs/tree/develop/python) brings Sudachi to
Python, this package brings it to Swift.

- **Targets:** iOS / iPadOS 17+, macOS 14+, Mac Catalyst 17+, visionOS 1+ (Apple Silicon prebuilt;
  see [Building from source](#building-from-source) for Intel).
- **Distribution:** Swift Package Manager, shipping the Rust core as a prebuilt `.xcframework`
  (dynamic framework per slice, each with `.dSYM` for crash symbolication).

## Installation

In Xcode: **File -> Add Package Dependencies...** and enter
`https://github.com/iasnezhkov/sudachi-swift`, or add it to `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/iasnezhkov/sudachi-swift", from: "0.3.1")
]
```

> [!NOTE]
> The package does not bundle a dictionary. Sudachi requires a `SudachiDict` file at runtime; see
> [The dictionary](#the-dictionary) for the one-time setup.

## Quick start

```swift
import Sudachi

let dict = try SudachiDictionary(
    systemDictionary: URL(fileURLWithPath: "/path/to/dictionaries/system_core.dic"))

let tokenizer = try SudachiTokenizer(dictionary: dict, mode: .c)

let morphemes = try tokenizer.tokenize(text: "毎日勉強しても上手にならない。")
for m in morphemes {
    let furigana = katakanaToHiragana(s: m.readingForm)
    print("\(m.surface) (\(furigana)) - \(m.partOfSpeech.joined(separator: "-"))")
}

let compoundParts = try tokenizer.tokenizeWithMode(text: "国家公務員", mode: .a)
```

Map morphemes back into the source string with `range(in:)` (handles Unicode scalar offset math):

```swift
for m in try tokenizer.tokenize(text: text) {
    if let r = m.range(in: text) { print(text[r]) }
}
```

## The dictionary

Sudachi analyzes text against a [SudachiDict](https://github.com/WorksApplications/SudachiDict)
system dictionary (`system_*.dic`). Default resource files (`char.def`, `unk.def`, `rewrite.def`)
are embedded in `sudachi.rs`, so shipping only the `.dic` file works via
`SudachiDictionary.openEmbedded(systemDictionary:)`; placing custom `.def` files next to the
dictionary overrides them when using `SudachiDictionary(systemDictionary:)`.

| Edition | Size on disk | Notes |
|---|---|---|
| `small` | ~40 MB | UniDic vocabulary only |
| `core` | ~207 MB | UniDic + common proper nouns (**recommended**) |
| `full` | ~700 MB | Core + NEologd long tail of named entities |

### Development &amp; test dictionaries

```bash
scripts/fetch-dictionary.sh                # core edition (~70 MB download)
scripts/fetch-dictionary.sh small          # or: small / full
scripts/fetch-dictionary.sh core 20261015  # pin a specific release
```

This downloads into `dictionaries/` (gitignored) with `char.def`, `unk.def`, `rewrite.def`, and
SudachiDict's `LEGAL` / license files. The binary format must match the pinned `sudachi.rs`
(`0.7` reads only **v1** and rejects v0; `0.6.x` reads only v0). The script fetches v1 by default;
pass `SUDACHI_DICT_FORMAT=v0` for the legacy format.

<details>
<summary><strong>Shipping a dictionary in your iOS / macOS app (bundle vs. first-launch download)</strong></summary>

The dictionary is loaded via `mmap`, so it must exist as a real file on disk.

**Option A: Bundle with the app.** Drag the `dictionaries/` folder into your target as a *folder
reference* named `SudachiDict` (~207 MB for `core`, ~40 MB for `small`):

```swift
guard let url = Bundle.main.url(
    forResource: "system_core", withExtension: "dic", subdirectory: "SudachiDict")
else { fatalError("SudachiDict missing from bundle") }

let dict = try SudachiDictionary(systemDictionary: url)
```

**Option B: Download on first launch.** Unpack into `Application Support` and exclude from iCloud
backup:

```swift
let dir = try FileManager.default
    .url(for: .applicationSupportDirectory, in: .userDomainMask,
         appropriateFor: nil, create: true)
    .appendingPathComponent("SudachiDict", isDirectory: true)
var values = URLResourceValues(); values.isExcludedFromBackup = true
var dirURL = dir; try dirURL.setResourceValues(values)

let dict = try SudachiDictionary(
    systemDictionary: dir.appendingPathComponent("system_core.dic"))
```

</details>

> [!IMPORTANT]
> **Dictionary license attribution:** SudachiDict is Apache-2.0 and incorporates third-party data
> (UniDic, NEologd). If you ship a `.dic` inside your app, preserve its `LEGAL` notice (placed next
> to the `.dic` by `fetch-dictionary.sh`; details in [`NOTICE`](NOTICE)).

## API surface

| Type / Method | Purpose |
|---|---|
| `SudachiDictionary` | `mmap`-backed dictionary handle. Init from directory `URL`, explicit paths, or `openEmbedded(systemDictionary:)`. Share one across tokenizers. |
| `SudachiDictionary.tokenizer(mode:)` | Factory returning a `SudachiTokenizer` (defaults to `.c`). |
| `lookup(surface:)` / `lookupAllEntries(surface:)` | Lexicon lookup without full analysis (`lookup` checks indexed entries; `lookupAllEntries` scans every public entry). |
| `posOf(posId:)` | Returns the 6-component POS tag array for a `posId` (e.g. from `MorphemeLite.posId`), or `nil` if out of range. |
| `textNormalizer()` / `SudachiTextNormalizer` | Runs input-text plugins (width, case, rewrite rules) without tokenizing; works standalone without a dictionary. |
| `oovMorpheme(posId:surface:...)` | Constructs an out-of-vocabulary `Morpheme` validated against the dictionary grammar. |
| `SudachiTokenizer` | Thread-safe tokenizer (internally locked) with a default split mode (`mode()`). |
| `Morpheme` | Full result: `surface`, `readingForm`, `dictionaryForm`, `normalizedForm`, `partOfSpeech`, `synonymGroupIds`, `isOov`, `wordId`, `begin`, `end`. |
| `MorphemeLite` | Compact hot-path result: `surface`, `dictionaryForm`, `readingForm`, `partOfSpeech` (pre-joined), `posId`. |
| `SplitMode` | `.a` (short units) / `.b` (medium) / `.c` (long, named-entity-like). |
| `SudachiError` | `.DictionaryNotFound` / `.DictionaryInvalid` / `.ConfigInvalid` / `.Tokenization` (UpperCamelCase per UniFFI convention; conforms to `LocalizedError`). |
| `tokenize` / `tokenizeWithMode` | Full-fidelity tokenization. |
| `tokenizeLite` / `tokenizeLiteWithMode` | Lean tokenization (~half the FFI marshalling cost). |
| `tokenizeMany` / `tokenizeManyWithMode` | Batch tokenization in one FFI call under one lock (returns `MorphemeLite`). |
| `katakanaToHiragana(s:)` / `Morpheme.range(in:)` | Furigana conversion and Unicode-scalar offset mapping to `Range<String.Index>`. |

**Offsets &amp; concurrency:** Offsets (`begin`, `end`) are Unicode scalar offsets (`begin_c` /
`end_c`), not UTF-8 byte offsets; `MorphemeLite` omits offsets intentionally. Each
`SudachiTokenizer` serializes calls internally, so for parallel CPU work share **one
`SudachiDictionary`** and create **one tokenizer per worker** (cheap because the dictionary is
immutable and `mmap`-shared).

## Performance (M-series macOS)

| Operation | Cold | Warm |
|---|---|---|
| `SudachiDictionary` init (207 MB `core`) | 9 ms | n/a |
| `SudachiTokenizer` init | < 1 ms | < 1 ms |
| `tokenize(text:)` short sentence | < 1 ms | < 0.1 ms |

Cold-start load stays under 10 ms because `.dic` is `mmap`-backed rather than parsed into memory.

<details id="building-from-source">
<summary><strong>Building from source, repository layout, and test suite</strong></summary>

Only needed for contributing or building architectures outside the arm64 `.xcframework` (Intel builds
cleanly from source):

```bash
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
source "$HOME/.cargo/env"
rustup target add aarch64-apple-ios aarch64-apple-ios-sim aarch64-apple-darwin \
  aarch64-apple-ios-macabi aarch64-apple-visionos aarch64-apple-visionos-sim

git clone https://github.com/iasnezhkov/sudachi-swift.git
cd sudachi-swift

scripts/fetch-dictionary.sh
scripts/build-ios.sh
```

```text
.
├── Cargo.toml                        Rust workspace
├── crates/sudachi-swift-uniffi/      UniFFI wrapper crate (pins sudachi.rs rev)
│   ├── src/lib.rs                    Tokenizer, Dictionary, Morpheme types
│   ├── src/sudachi_swift.udl         UniFFI interface definition
│   └── tests/                        Dictionary-gated integration tests
├── swift/Sudachi/                    SPM package (dev manifest + tests)
├── scripts/                          build-ios / fetch-dictionary / lint / coverage
└── docs/ARCHITECTURE.md              Design and wrapper additions over sudachi.rs
```

### Tests

```bash
scripts/coverage.sh                   # Rust + Swift tests with 100% coverage gates
cargo test -p sudachi-swift-uniffi    # Rust unit + integration tests only
```

`scripts/coverage.sh` also creates the `PackageFrameworks` symlink required by Swift Build when
running `swift test` against a local dynamic `.xcframework`. Dictionary-dependent tests skip cleanly
if `dictionaries/system_core.dic` is absent (override path via `SUDACHI_DICT_DIR`).

</details>

## License &amp; docs

**Apache-2.0** (see [`LICENSE`](LICENSE) and [`NOTICE`](NOTICE)). Independent, community-maintained
binding; not affiliated with or endorsed by Works Applications.

- [`sudachi.rs`](https://github.com/WorksApplications/sudachi.rs) (compiled into the framework): Apache-2.0.
- [`SudachiDict`](https://github.com/WorksApplications/SudachiDict) (runtime dictionary, not shipped):
  Apache-2.0 with third-party data (**UniDic** BSD-3-Clause, **NEologd**, and others; retain
  [`LEGAL`](https://github.com/WorksApplications/SudachiDict/blob/develop/LEGAL) if embedding a `.dic`).
- Project docs: [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) · [`CONTRIBUTING.md`](CONTRIBUTING.md)
  · [`CHANGELOG.md`](CHANGELOG.md) · [`SECURITY.md`](SECURITY.md) · [`CODE_OF_CONDUCT.md`](CODE_OF_CONDUCT.md).

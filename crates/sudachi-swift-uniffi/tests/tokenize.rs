//! Dictionary-backed integration tests for the Rust FFI wrapper.
//!
//! These exercise the tokenizer hot paths that the pure unit tests in `lib.rs`
//! cannot reach without a dictionary (`run_full`, `run_lite`, and every
//! `tokenize*` method, including their error paths). They are gated on the core
//! dictionary being present at `dictionaries/system_core.dic` — fetch it with
//! `scripts/fetch-dictionary.sh core`, or point `SUDACHI_DICT_DIR` elsewhere.
//! When the dictionary is absent each test is a no-op, mirroring the Swift
//! suite's `.enabled(if:)` skip so the run is honest rather than red.

use std::path::PathBuf;
use std::sync::Arc;

use sudachi_swift::{
    katakana_to_hiragana, SplitMode, SudachiDictionary, SudachiError, SudachiTextNormalizer,
    SudachiTokenizer,
};

fn resource_dir() -> String {
    if let Ok(dir) = std::env::var("SUDACHI_DICT_DIR") {
        return dir;
    }
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("../../dictionaries")
        .canonicalize()
        .map(|p| p.to_string_lossy().into_owned())
        .unwrap_or_else(|_| "../../dictionaries".to_string())
}

fn dict_available() -> bool {
    PathBuf::from(resource_dir())
        .join("system_core.dic")
        .is_file()
}

fn make_tokenizer(mode: SplitMode) -> SudachiTokenizer {
    let dir = resource_dir();
    let dict = SudachiDictionary::new(format!("{dir}/system_core.dic"), vec![], dir)
        .expect("core dictionary should load");
    SudachiTokenizer::new(Arc::new(dict), mode).expect("tokenizer should build")
}

/// Skip (no-op pass) when the core dictionary is not present.
macro_rules! require_dict {
    () => {
        if !dict_available() {
            eprintln!(
                "skipping: core dictionary not present at {}",
                resource_dir()
            );
            return;
        }
    };
}

#[test]
fn loads_and_tokenizes_full_morphemes() {
    require_dict!();
    let tok = make_tokenizer(SplitMode::C);
    let ms = tok.tokenize("今日は良い天気ですね。".to_string()).unwrap();
    assert!(!ms.is_empty());
    let joined: String = ms.iter().map(|m| m.surface.as_str()).collect();
    assert_eq!(joined, "今日は良い天気ですね。");

    // Touch every full-morpheme field so `run_full`'s mapping is fully exercised.
    let m = &ms[0];
    assert!(m.begin <= m.end);
    let _ = (
        &m.reading_form,
        &m.dictionary_form,
        &m.normalized_form,
        &m.part_of_speech,
        &m.synonym_group_ids,
        m.is_oov,
        m.word_id,
    );
    assert_eq!(katakana_to_hiragana("テンキ".to_string()), "てんき");
}

#[test]
fn tokenize_with_mode_restores_default() {
    require_dict!();
    let tok = make_tokenizer(SplitMode::C);
    let split = tok
        .tokenize_with_mode("国家公務員".to_string(), SplitMode::A)
        .unwrap();
    let whole = tok.tokenize("国家公務員".to_string()).unwrap();
    assert!(split.len() >= whole.len());
    // Default mode (C) must be intact after an explicit-mode call.
    let again = tok.tokenize("国家公務員".to_string()).unwrap();
    assert_eq!(
        again.iter().map(|m| &m.surface).collect::<Vec<_>>(),
        whole.iter().map(|m| &m.surface).collect::<Vec<_>>(),
    );
}

#[test]
fn lite_and_batch_paths() {
    require_dict!();
    let tok = make_tokenizer(SplitMode::C);

    let lite = tok.tokenize_lite("勉強する".to_string()).unwrap();
    assert!(!lite.is_empty());
    let l = &lite[0];
    let _ = (
        &l.dictionary_form,
        &l.reading_form,
        &l.part_of_speech,
        l.pos_id,
    );

    let lite_a = tok
        .tokenize_lite_with_mode("国家公務員".to_string(), SplitMode::A)
        .unwrap();
    let lite_c = tok
        .tokenize_lite_with_mode("国家公務員".to_string(), SplitMode::C)
        .unwrap();
    assert!(lite_a.len() >= lite_c.len());

    let many = tok
        .tokenize_many(vec!["今日は".to_string(), String::new()])
        .unwrap();
    assert_eq!(many.len(), 2);
    assert!(many[1].is_empty()); // empty input -> empty list, not an error

    let many_mode = tok
        .tokenize_many_with_mode(vec!["今日は".to_string(), "勉強".to_string()], SplitMode::A)
        .unwrap();
    assert_eq!(many_mode.len(), 2);
}

#[test]
fn overlong_input_errors_on_every_path() {
    require_dict!();
    let tok = make_tokenizer(SplitMode::C);
    // > MAX_LENGTH (u16::MAX / 4 * 3 = 49_149 bytes) -> InputTooLong, which
    // classifies as SudachiError::Tokenization.
    let huge = "a".repeat(60_000);

    assert!(matches!(
        tok.tokenize(huge.clone()),
        Err(SudachiError::Tokenization { .. })
    ));
    assert!(tok.tokenize_lite(huge.clone()).is_err());
    assert!(tok.tokenize_with_mode(huge.clone(), SplitMode::A).is_err());
    assert!(tok
        .tokenize_lite_with_mode(huge.clone(), SplitMode::A)
        .is_err());
    assert!(tok.tokenize_many(vec![huge.clone()]).is_err());

    // Batch-with-mode must propagate the first item's error (covers early
    // return through TokenizerGuard) and still restore the default mode.
    let batch = tok.tokenize_many_with_mode(vec!["ok".to_string(), huge], SplitMode::A);
    assert!(batch.is_err());
    assert!(tok.tokenize("今日".to_string()).is_ok());
}

#[test]
fn embedded_resources_fallback_when_dir_has_no_def_files() {
    require_dict!();
    let empty_res = std::env::temp_dir().join("sudachi_swift_empty_res_dir");
    let _ = std::fs::create_dir_all(&empty_res);

    let sys_dic = format!("{}/system_core.dic", resource_dir());
    let dict = SudachiDictionary::new(sys_dic, vec![], empty_res.to_string_lossy().into_owned())
        .expect("embedded char.def/unk.def/rewrite.def fallback should load");
    let tok = SudachiTokenizer::new(Arc::new(dict), SplitMode::C).unwrap();
    let ms = tok.tokenize("今日は良い天気ですね。".to_string()).unwrap();
    assert!(!ms.is_empty());

    let _ = std::fs::remove_dir(&empty_res);
}

#[test]
fn open_embedded_and_tokenizer_factory() {
    require_dict!();
    let sys_dic = format!("{}/system_core.dic", resource_dir());
    let dict = SudachiDictionary::open_embedded(sys_dic, vec![])
        .expect("embedded resources should load without a resource directory");

    let tok_a = dict.tokenizer(SplitMode::A).unwrap();
    assert_eq!(tok_a.mode(), SplitMode::A);
    let tok_c = dict.tokenizer(SplitMode::C).unwrap();
    assert_eq!(tok_c.mode(), SplitMode::C);

    let parts_a = tok_a.tokenize("国家公務員".to_string()).unwrap();
    let parts_c = tok_c.tokenize("国家公務員".to_string()).unwrap();
    assert!(parts_a.len() > parts_c.len());
}

#[test]
fn lookup_pos_of_normalizer_and_oov_morpheme() {
    require_dict!();
    let sys_dic = format!("{}/system_core.dic", resource_dir());
    let dict = SudachiDictionary::open_embedded(sys_dic, vec![]).unwrap();

    // Indexed lookup with normalized query.
    let hits = dict.lookup("友達".to_string()).unwrap();
    assert!(!hits.is_empty());
    assert!(hits.iter().any(|m| m.surface == "友達" && !m.is_oov));
    assert!(dict
        .lookup("qwertyxyznotaword".to_string())
        .unwrap()
        .is_empty());

    // Full scan lookup (single call to keep debug test runtime short).
    let all_hits = dict.lookup_all_entries("友達".to_string()).unwrap();
    assert!(!all_hits.is_empty());
    assert!(all_hits.iter().any(|m| m.surface == "友達" && !m.is_oov));

    // POS lookup matches MorphemeLite.pos_id and returns None out of range.
    let tok = dict.tokenizer(SplitMode::C).unwrap();
    let lite = tok.tokenize_lite("勉強".to_string()).unwrap();
    let pos = dict.pos_of(lite[0].pos_id).expect("valid pos_id");
    assert_eq!(pos.len(), 6);
    assert_eq!(pos.join(","), lite[0].part_of_speech);
    assert!(dict.pos_of(u16::MAX).is_none());

    // Both standalone and dictionary-backed text normalizers.
    let standalone = SudachiTextNormalizer::new().unwrap();
    assert_eq!(
        standalone.normalize("ＡＢＣ　１２３".to_string()).unwrap(),
        "abc 123"
    );
    let normalizer = dict.text_normalizer();
    let normalized = normalizer.normalize("ＡＢＣ　１２３".to_string()).unwrap();
    assert_eq!(normalized, "abc 123");

    // OOV morpheme construction: defaulted forms, explicit forms, invalid pos_id.
    let default_oov = dict
        .oov_morpheme(lite[0].pos_id, "未知語".to_string(), None, None, None)
        .unwrap();
    assert!(default_oov.is_oov);
    assert_eq!(default_oov.surface, "未知語");
    assert_eq!(default_oov.reading_form, "未知語");
    assert_eq!(default_oov.normalized_form, "未知語");
    assert_eq!(default_oov.dictionary_form, "未知語");
    assert_eq!(default_oov.part_of_speech, pos);

    let custom_oov = dict
        .oov_morpheme(
            lite[0].pos_id,
            "未知語".to_string(),
            Some("ミチゴ".to_string()),
            Some("未知語N".to_string()),
            Some("未知語D".to_string()),
        )
        .unwrap();
    assert_eq!(custom_oov.reading_form, "ミチゴ");
    assert_eq!(custom_oov.normalized_form, "未知語N");
    assert_eq!(custom_oov.dictionary_form, "未知語D");

    let bad_pos = dict.oov_morpheme(u16::MAX, "x".to_string(), None, None, None);
    assert!(matches!(
        bad_pos,
        Err(SudachiError::DictionaryInvalid { .. })
    ));
}

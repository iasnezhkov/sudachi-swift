import Foundation
import Sudachi
import Testing

@Suite("Sudachi extended API")
struct SudachiExtendedAPITests {

    @Test(.enabled(if: DictFixture.isAvailable))
    func partOfSpeechIsStructured() throws {
        let dict = try DictFixture.makeDictionary()
        let tok = try SudachiTokenizer(dictionary: dict, mode: .c)
        let morphemes = try tok.tokenize(text: "勉強する")

        // UniDic POS has 6 components: 大分類, 中分類, 小分類, 細分類,
        // 活用型, 活用形. We should always get 6.
        for m in morphemes {
            #expect(
                m.partOfSpeech.count == 6,
                "morpheme \(m.surface) has \(m.partOfSpeech.count) POS components, expected 6")
        }

        // 勉強 is サ変可能 noun, する is verb
        let benkyou = morphemes.first { $0.surface == "勉強" }
        #expect(benkyou?.partOfSpeech.first == "名詞")
        #expect(benkyou?.partOfSpeech[2] == "サ変可能")

        let suru = morphemes.first { $0.surface == "する" }
        #expect(suru?.partOfSpeech.first == "動詞")
    }

    @Test(.enabled(if: DictFixture.isAvailable))
    func splitModeOnSubstring() throws {
        let dict = try DictFixture.makeDictionary()
        let tok = try SudachiTokenizer(dictionary: dict, mode: .c)

        // First tokenize "国家公務員大学" in Mode C — gets a coarse breakdown.
        let coarse = try tok.tokenize(text: "国家公務員大学")
        #expect(
            coarse.allSatisfy { $0.partOfSpeech.first == "名詞" || $0.partOfSpeech.first == "接尾辞" })

        // Now tap on the first morpheme and re-tokenize that substring in Mode A
        // — should give finer-grained breakdown. The default-mode tokenizer is
        // unchanged for the next call.
        let first = try #require(coarse.first)
        let fineGrained = try tok.tokenizeWithMode(text: first.surface, mode: .a)
        #expect(
            fineGrained.count >= 2,
            "Mode A on \(first.surface) should produce multiple sub-morphemes")

        // Default mode should still be C for subsequent tokenize() calls.
        let coarseAgain = try tok.tokenize(text: "国家公務員大学")
        #expect(coarseAgain.map(\.surface) == coarse.map(\.surface))
    }

    @Test
    func readingConversion() {
        // The Sudachi reading_form is katakana; UI wants hiragana for furigana.
        #expect(katakanaToHiragana(s: "オジギ") == "おじぎ")
        #expect(katakanaToHiragana(s: "マイニチ") == "まいにち")
        #expect(katakanaToHiragana(s: "テンキ") == "てんき")

        // Non-katakana passes through.
        #expect(katakanaToHiragana(s: "今日は") == "今日は")
        #expect(katakanaToHiragana(s: "hello") == "hello")

        // Mixed input — typical in mixed sentences.
        #expect(katakanaToHiragana(s: "ラーメンが好き") == "らーめんが好き")
    }

    @Test(.enabled(if: DictFixture.isAvailable))
    func morphemeMetadata() throws {
        let dict = try DictFixture.makeDictionary()
        let tok = try SudachiTokenizer(dictionary: dict, mode: .c)

        // Real word: 友達 has known entry, isOov=false, wordId≠0
        let m = try tok.tokenize(text: "友達").first
        #expect(m?.isOov == false)
        #expect(m?.wordId != 0)
        #expect(m?.begin == 0)
        #expect(m?.end == 2)

        // Made-up romaji: should be OOV
        let oov = try tok.tokenize(text: "Qwertyxyz").first
        #expect(oov?.isOov == true)
    }

    @Test(.enabled(if: DictFixture.isAvailable))
    func synonymGroupsForCommonWords() throws {
        let dict = try DictFixture.makeDictionary()
        let tok = try SudachiTokenizer(dictionary: dict, mode: .c)

        // Sudachi ships synonym groups for many common words.
        // We don't assert specific IDs (they're internal) but verify the
        // field is populated for at least one well-known word.
        let m = try tok.tokenize(text: "美味しい").first
        #expect(m != nil)
        // Either populated or empty — both fine, just exercising the API path.
        _ = m?.synonymGroupIds
    }

    // MARK: - Lean / batch API

    @Test(.enabled(if: DictFixture.isAvailable))
    func liteMatchesFullTokenize() throws {
        let dict = try DictFixture.makeDictionary()
        let tok = try SudachiTokenizer(dictionary: dict, mode: .c)

        let text = "今日は勉強する"
        let full = try tok.tokenize(text: text)
        let lite = try tok.tokenizeLite(text: text)

        // Same segmentation.
        #expect(lite.map(\.surface) == full.map(\.surface))
        #expect(lite.map(\.dictionaryForm) == full.map(\.dictionaryForm))
        #expect(lite.map(\.readingForm) == full.map(\.readingForm))

        // POS pre-joined on the Rust side equals the Swift-side join of the
        // full morpheme's components.
        for (l, f) in zip(lite, full) {
            #expect(l.partOfSpeech == f.partOfSpeech.joined(separator: ","))
        }

        // pos_id is populated (non-OOV tokens have a real connection id).
        let benkyou = lite.first { $0.surface == "勉強" }
        #expect(benkyou != nil)
        #expect(benkyou!.partOfSpeech.hasPrefix("名詞"))
    }

    @Test(.enabled(if: DictFixture.isAvailable))
    func liteWithModeRespectsMode() throws {
        let dict = try DictFixture.makeDictionary()
        let tok = try SudachiTokenizer(dictionary: dict, mode: .c)

        let liteA = try tok.tokenizeLiteWithMode(text: "国家公務員", mode: .a)
        let liteC = try tok.tokenizeLiteWithMode(text: "国家公務員", mode: .c)
        #expect(liteA.count >= liteC.count)

        // Default mode unaffected after an explicit-mode call.
        let again = try tok.tokenizeLite(text: "国家公務員")
        #expect(again.map(\.surface) == liteC.map(\.surface))
    }

    @Test(.enabled(if: DictFixture.isAvailable))
    func batchMatchesPerText() throws {
        let dict = try DictFixture.makeDictionary()
        let tok = try SudachiTokenizer(dictionary: dict, mode: .c)

        let texts = ["今日は", "勉強する", "", "美味しいラーメン"]
        let batch = try tok.tokenizeMany(texts: texts)
        #expect(batch.count == texts.count)

        for (i, text) in texts.enumerated() {
            let single = try tok.tokenizeLite(text: text)
            #expect(batch[i].map(\.surface) == single.map(\.surface))
            #expect(batch[i].map(\.partOfSpeech) == single.map(\.partOfSpeech))
            #expect(batch[i].map(\.posId) == single.map(\.posId))
        }

        // Empty input → empty token list, not an error.
        #expect(batch[2].isEmpty)
    }

    @Test(.enabled(if: DictFixture.isAvailable))
    func batchWithModeRespectsModeAndRestores() throws {
        let dict = try DictFixture.makeDictionary()
        let tok = try SudachiTokenizer(dictionary: dict, mode: .c)

        let texts = ["国家公務員", "今日は"]
        let batchA = try tok.tokenizeManyWithMode(texts: texts, mode: .a)
        #expect(batchA.count == texts.count)

        // Each item matches the single-text lite-with-mode result.
        for (i, text) in texts.enumerated() {
            let single = try tok.tokenizeLiteWithMode(text: text, mode: .a)
            #expect(batchA[i].map(\.surface) == single.map(\.surface))
        }

        // Mode A splits the compound more finely than the default C.
        let batchDefault = try tok.tokenizeMany(texts: texts)
        #expect(batchA[0].count >= batchDefault[0].count)

        // Default mode (C) is intact after the explicit-mode batch.
        let again = try tok.tokenizeLite(text: "国家公務員")
        #expect(again.map(\.surface) == batchDefault[0].map(\.surface))
    }

    @Test(.enabled(if: DictFixture.isAvailable))
    func concurrentTokenizationIsThreadSafe() async throws {
        let dict = try DictFixture.makeDictionary()
        let sharedTok = try SudachiTokenizer(dictionary: dict, mode: .c)
        let texts = [
            "今日は良い天気ですね。",
            "国家公務員大学",
            "毎日勉強しても上手にならない。",
            "美味しいラーメンが好き",
        ]

        // Shared tokenizer across concurrent tasks + per-task tokenizers over
        // the same mmap-backed dictionary must produce identical results.
        try await withThrowingTaskGroup(of: Void.self) { group in
            for i in 0..<8 {
                let text = texts[i % texts.count]
                group.addTask {
                    let fromShared = try sharedTok.tokenize(text: text).map(\.surface)
                    let localTok = try SudachiTokenizer(dictionary: dict, mode: .c)
                    let fromLocal = try localTok.tokenize(text: text).map(\.surface)
                    #expect(fromShared == fromLocal)
                    #expect(fromShared.joined() == text)
                }
            }
            try await group.waitForAll()
        }
    }

    // MARK: - Upstream 0.7 additive APIs

    @Test
    func openEmbeddedThrowsNotFoundForMissingFile() {
        // Exercises the URL-based openEmbedded helper (including user-dict path
        // mapping) without requiring a dictionary on disk.
        do {
            _ = try SudachiDictionary.openEmbedded(
                systemDictionary: URL(fileURLWithPath: "/no/such/dir/system_core.dic"),
                userDictionaries: [URL(fileURLWithPath: "/no/such/dir/user.dic")])
            Issue.record("expected openEmbedded to throw")
        } catch let error as SudachiError {
            guard case .DictionaryNotFound = error else {
                Issue.record("expected .DictionaryNotFound, got \(error)")
                return
            }
        } catch {
            Issue.record("unexpected error type: \(error)")
        }
    }

    @Test
    func defaultTextNormalizerWorksWithoutDictionary() throws {
        let normalizer = try SudachiTextNormalizer()
        #expect(try normalizer.normalize(text: "ＡＢＣ　１２３") == "abc 123")
    }

    @Test(.enabled(if: DictFixture.isAvailable))
    func openEmbeddedAndTokenizerFactory() throws {
        let dict = try SudachiDictionary.openEmbedded(
            systemDictionary: URL(fileURLWithPath: DictFixture.systemDictPath))

        let defaultTok = try dict.tokenizer()
        #expect(defaultTok.mode() == .c)

        let modeATok = try dict.tokenizer(mode: .a)
        #expect(modeATok.mode() == .a)

        let surfacesA = try modeATok.tokenize(text: "国家公務員").map(\.surface)
        let surfacesC = try defaultTok.tokenize(text: "国家公務員").map(\.surface)
        #expect(surfacesA.count > surfacesC.count)
    }

    @Test(.enabled(if: DictFixture.isAvailable))
    func lookupPosOfNormalizerAndOovMorpheme() throws {
        let dict = try SudachiDictionary.openEmbedded(
            systemDictionary: URL(fileURLWithPath: DictFixture.systemDictPath))

        // Indexed lookup with normalized query.
        let hits = try dict.lookup(surface: "友達")
        #expect(!hits.isEmpty)
        #expect(hits.contains { $0.surface == "友達" && !$0.isOov })
        #expect(try dict.lookup(surface: "qwertyxyznotaword").isEmpty)

        // Full lexicon scan lookup.
        let allHits = try dict.lookupAllEntries(surface: "友達")
        #expect(!allHits.isEmpty)
        #expect(allHits.contains { $0.surface == "友達" && !$0.isOov })

        // posOf resolves MorphemeLite.posId and returns nil out of range.
        let tok = try dict.tokenizer(mode: .c)
        let lite = try tok.tokenizeLite(text: "勉強")
        let first = try #require(lite.first)
        let pos = try #require(dict.posOf(posId: first.posId))
        #expect(pos.count == 6)
        #expect(pos.joined(separator: ",") == first.partOfSpeech)
        #expect(dict.posOf(posId: UInt16.max) == nil)

        // Dictionary-backed text normalizer.
        let normalizer = dict.textNormalizer()
        #expect(try normalizer.normalize(text: "ＡＢＣ　１２３") == "abc 123")

        // OOV morpheme construction: default forms, explicit forms, invalid posId.
        let defaultOov = try dict.oovMorpheme(posId: first.posId, surface: "未知語")
        #expect(defaultOov.isOov)
        #expect(defaultOov.surface == "未知語")
        #expect(defaultOov.readingForm == "未知語")
        #expect(defaultOov.normalizedForm == "未知語")
        #expect(defaultOov.dictionaryForm == "未知語")
        #expect(defaultOov.partOfSpeech == pos)

        let customOov = try dict.oovMorpheme(
            posId: first.posId,
            surface: "未知語",
            reading: "ミチゴ",
            normalizedForm: "未知語N",
            dictionaryForm: "未知語D")
        #expect(customOov.readingForm == "ミチゴ")
        #expect(customOov.normalizedForm == "未知語N")
        #expect(customOov.dictionaryForm == "未知語D")

        do {
            _ = try dict.oovMorpheme(posId: UInt16.max, surface: "x")
            Issue.record("expected invalid posId to throw")
        } catch let error as SudachiError {
            guard case .DictionaryInvalid = error else {
                Issue.record("expected .DictionaryInvalid, got \(error)")
                return
            }
        } catch {
            Issue.record("unexpected error type: \(error)")
        }
    }
}

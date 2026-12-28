' subslogic.brs — the server-subtitle model, the subtitle
' search and the AI subtitle jobs, translated literally
' from the Android core player (ee39d5e6):
'   core/player/ServerSubtitles.kt — ServerSubtitle /
'     ServerSubtitleParser, SubtitleLanguages, WebVtt,
'     SubtitleDelay, SubtitleApiClient's paths and bodies
'   core/player/PlayerApiClient.kt — searchSubtitles /
'     downloadSubtitle and that client's error words
'   core/player/PlayerModels.kt — SubtitleCandidate
' Everything here is pure (no nodes, no clock): the
' screen (PlayerScreen.brs) owns the state Android keeps
' in ServerSubtitleState (ServerSubtitlesUi.kt) and the
' fetches themselves. ServerSubtitleState's part
' parameter is never passed by the state, so the paths
' below carry no part either — the same calls Android
' makes. DIVERGENCE (marked): the subtitle LIST itself
' reaches the state through the screen's one tracks
' fetch (pbTracksPath), which passes the item's part
' when it has one; Android's state calls allTracks with
' part null, so for multi-part items the port's server
' sub list is part-scoped where Android's is item-scoped.

' ------------------------------------------------------------ languages
' SubtitleLanguages: sidecars say "en", tracks inside a
' file say "eng" — matching and naming go through the
' two-letter form.

' a code as its two letter form when there is one
' ("eng" -> "en", "pt-BR" -> "pt"); "" when the code
' carries nothing usable (Android's null)
function pbSubLangNormalize(code as string) as string
    c = lcase(hmTrim(code))
    cut = 0
    for i = 1 to len(c)
        ch = mid(c, i, 1)
        if ch = "-" or ch = "_"
            cut = i - 1
            exit for
        end if
    end for
    if cut > 0 then c = left(c, cut)
    if c = "" then return ""
    if len(c) = 3
        mp = pbSsIso3Map()
        if mp.DoesExist(c) then return mp[c]
    end if
    return c
end function

function pbSubLangSame(a as string, b as string) as boolean
    x = pbSubLangNormalize(a)
    if x = "" then return false
    return x = pbSubLangNormalize(b)
end function

' "English", or the code itself (upper-cased) when the
' tables don't know it; "Unknown language" for no code
' and for "und" — Android's SubtitleLanguages.name over
' its locale tables. DIVERGENCE (marked): the table
' below is the common ISO set spelled out, not the
' device's full locale data; a code outside it falls
' back to the upper-cased code, which is also what
' Android does when its locale data has no name.
function pbSubLangName(code as string) as string
    n = pbSubLangNormalize(code)
    if n = "" or n = "und" then return "Unknown language"
    mp = pbSsLangNameMap()
    if mp.DoesExist(n) then return mp[n]
    return ucase(n)
end function

' the ISO 639-2/3 -> 639-1 table (Android builds its
' own from java.util.Locale at runtime), with the
' bibliographic codes some files use — the overrides
' SubtitleLanguages adds by hand (ger, fre, dut, ...)
' plus their terminology twins (deu, fra, nld, ...),
' which map to the same two letters.
function pbSsIso3Map() as object
    return {
        aar: "aa", abk: "ab", ave: "ae", afr: "af", aka: "ak", amh: "am",
        arg: "an", ara: "ar", asm: "as", ava: "av", aym: "ay", aze: "az",
        bak: "ba", bel: "be", bul: "bg", bis: "bi", bam: "bm", ben: "bn",
        bod: "bo", tib: "bo", bre: "br", bos: "bs", cat: "ca", che: "ce",
        cha: "ch", cos: "co", cre: "cr", ces: "cs", cze: "cs", chu: "cu",
        chv: "cv", cym: "cy", wel: "cy", dan: "da", deu: "de", ger: "de",
        div: "dv", dzo: "dz", ewe: "ee", ell: "el", gre: "el", eng: "en",
        epo: "eo", spa: "es", est: "et", eus: "eu", baq: "eu", fas: "fa",
        per: "fa", ful: "ff", fin: "fi", fij: "fj", fao: "fo", fra: "fr",
        fre: "fr", fry: "fy", gle: "ga", gla: "gd", glg: "gl", grn: "gn",
        guj: "gu", glv: "gv", hau: "ha", heb: "he", hin: "hi", hmo: "ho",
        hrv: "hr", hat: "ht", hun: "hu", hye: "hy", arm: "hy", her: "hz",
        ina: "ia", ind: "id", ile: "ie", ibo: "ig", iii: "ii", ipk: "ik",
        ido: "io", isl: "is", ice: "is", ita: "it", iku: "iu", jpn: "ja",
        jav: "jv", kat: "ka", geo: "ka", kon: "kg", kik: "ki", kua: "kj",
        kaz: "kk", kal: "kl", khm: "km", kan: "kn", kor: "ko", kau: "kr",
        kas: "ks", kur: "ku", kom: "kv", cor: "kw", kir: "ky", lat: "la",
        ltz: "lb", lug: "lg", lim: "li", lin: "ln", lao: "lo", lit: "lt",
        lub: "lu", lav: "lv", mlg: "mg", mah: "mh", mri: "mi", mao: "mi",
        mkd: "mk", mac: "mk", mal: "ml", mon: "mn", mar: "mr", msa: "ms",
        may: "ms", mlt: "mt", mya: "my", bur: "my", nau: "na", nob: "nb",
        nde: "nd", nep: "ne", ndo: "ng", nld: "nl", dut: "nl", nno: "nn",
        nor: "no", nbl: "nr", nav: "nv", nya: "ny", oci: "oc", oji: "oj",
        orm: "om", ori: "or", oss: "os", pan: "pa", pli: "pi", pol: "pl",
        pus: "ps", por: "pt", que: "qu", roh: "rm", run: "rn", ron: "ro",
        rum: "ro", rus: "ru", kin: "rw", san: "sa", srd: "sc", snd: "sd",
        sme: "se", sag: "sg", sin: "si", slk: "sk", slo: "sk", slv: "sl",
        smo: "sm", sna: "sn", som: "so", sqi: "sq", alb: "sq", srp: "sr",
        ssw: "ss", sot: "st", sun: "su", swe: "sv", swa: "sw", tam: "ta",
        tel: "te", tgk: "tg", tha: "th", tir: "ti", tuk: "tk", tgl: "tl",
        tsn: "tn", ton: "to", tur: "tr", tso: "ts", tat: "tt", tah: "ty",
        uig: "ug", ukr: "uk", urd: "ur", uzb: "uz", ven: "ve", vie: "vi",
        vol: "vo", wln: "wa", wol: "wo", xho: "xh", yid: "yi", yor: "yo",
        zha: "za", zho: "zh", chi: "zh", zul: "zu"
    }
end function

' the English display names (java.util.Locale's
' getDisplayLanguage in English), keyed by the
' normalized code; the legacy codes Java folds into
' modern ones (iw, in, ji) read through their modern
' names, the way Locale answers for them.
function pbSsLangNameMap() as object
    return {
        aa: "Afar", ab: "Abkhazian", ae: "Avestan", af: "Afrikaans",
        ak: "Akan", am: "Amharic", an: "Aragonese", ar: "Arabic",
        as: "Assamese", av: "Avaric", ay: "Aymara", az: "Azerbaijani",
        ba: "Bashkir", be: "Belarusian", bg: "Bulgarian", bh: "Bihari",
        bi: "Bislama", bm: "Bambara", bn: "Bengali", bo: "Tibetan",
        br: "Breton", bs: "Bosnian", ca: "Catalan", ce: "Chechen",
        ch: "Chamorro", co: "Corsican", cr: "Cree", cs: "Czech",
        cu: "Church Slavic", cv: "Chuvash", cy: "Welsh", da: "Danish",
        de: "German", dv: "Divehi", dz: "Dzongkha", ee: "Ewe",
        el: "Greek", en: "English", eo: "Esperanto", es: "Spanish",
        et: "Estonian", eu: "Basque", fa: "Persian", ff: "Fulah",
        fi: "Finnish", fj: "Fijian", fo: "Faroese", fr: "French",
        fy: "Western Frisian", ga: "Irish", gd: "Scottish Gaelic",
        gl: "Galician", gn: "Guarani", gu: "Gujarati", gv: "Manx",
        ha: "Hausa", he: "Hebrew", hi: "Hindi", ho: "Hiri Motu",
        hr: "Croatian", ht: "Haitian", hu: "Hungarian", hy: "Armenian",
        hz: "Herero", ia: "Interlingua", id: "Indonesian",
        ie: "Interlingue", ig: "Igbo", ii: "Sichuan Yi", ik: "Inupiaq",
        io: "Ido", is: "Icelandic", it: "Italian", iu: "Inuktitut",
        ja: "Japanese", jv: "Javanese", ka: "Georgian", kg: "Kongo",
        ki: "Kikuyu", kj: "Kuanyama", kk: "Kazakh", kl: "Kalaallisut",
        km: "Khmer", kn: "Kannada", ko: "Korean", kr: "Kanuri",
        ks: "Kashmiri", ku: "Kurdish", kv: "Komi", kw: "Cornish",
        ky: "Kyrgyz", la: "Latin", lb: "Luxembourgish", lg: "Ganda",
        li: "Limburgan", ln: "Lingala", lo: "Lao", lt: "Lithuanian",
        lu: "Luba-Katanga", lv: "Latvian", mg: "Malagasy",
        mh: "Marshallese", mi: "Maori", mk: "Macedonian",
        ml: "Malayalam", mn: "Mongolian", mr: "Marathi", ms: "Malay",
        mt: "Maltese", my: "Burmese", na: "Nauru",
        nb: "Norwegian Bokmål", nd: "North Ndebele", ne: "Nepali",
        ng: "Ndonga", nl: "Dutch", nn: "Norwegian Nynorsk",
        no: "Norwegian", nr: "South Ndebele", nv: "Navajo",
        ny: "Nyanja", oc: "Occitan", oj: "Ojibwa", om: "Oromo",
        or: "Oriya", os: "Ossetian", pa: "Punjabi", pi: "Pali",
        pl: "Polish", ps: "Pashto", pt: "Portuguese", qu: "Quechua",
        rm: "Romansh", rn: "Rundi", ro: "Romanian", ru: "Russian",
        rw: "Kinyarwanda", sa: "Sanskrit", sc: "Sardinian",
        sd: "Sindhi", se: "Northern Sami", sg: "Sango", si: "Sinhalese",
        sk: "Slovak", sl: "Slovenian", sm: "Samoan", sn: "Shona",
        so: "Somali", sq: "Albanian", sr: "Serbian", ss: "Swati",
        st: "Southern Sotho", su: "Sundanese", sv: "Swedish",
        sw: "Swahili", ta: "Tamil", te: "Telugu", tg: "Tajik",
        th: "Thai", ti: "Tigrinya", tk: "Turkmen", tl: "Tagalog",
        tn: "Tswana", to: "Tonga", tr: "Turkish", ts: "Tsonga",
        tt: "Tatar", ty: "Tahitian", ug: "Uighur", uk: "Ukrainian",
        ur: "Urdu", uz: "Uzbek", ve: "Venda", vi: "Vietnamese",
        vo: "Volapük", wa: "Walloon", wo: "Wolof", xh: "Xhosa",
        yi: "Yiddish", yo: "Yoruba", za: "Zhuang", zh: "Chinese",
        zu: "Zulu", fil: "Filipino",
        iw: "Hebrew", in: "Indonesian", ji: "Yiddish"
    }
end function

' ------------------------------------------------------------ the server's subtitle list
' ServerSubtitleParser.subtitle / tracks, with the
' label and detail SubtitleLanguages computes and the
' burn number the conversion sheet already uses
' (pbServerSubBurn, playerlogic.brs).

' Android's JsonObject.bool: a real boolean, or the
' primitive's text being exactly "1"
function pbSsBool(v as dynamic) as boolean
    if v = invalid then return false
    if rkType(v) = "Boolean" then return v
    return hmPrimStr(v) = "1"
end function

' the tracks answer's subtitles, whole: one AA per sub
' { id, language, title, codec, isDefault, forced, sdh,
' external, kind, ai, lowConfidence, delayMs, isText,
' label, detail, burn }. An entry with no id is dropped
' (Android's parser returns null for it). delay_ms is
' clamped as it lands (SubtitleDelay.clamp in the
' parser itself — the server clamps, and so does the
' app). has=false when the answer carries no subtitles
' list at all.
function pbParseServerSubs(data as dynamic) as object
    out = { has: false, subs: [] }
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    arr = data.subtitles
    if arr = invalid or rkType(arr) <> "roArray" then return out
    out.has = true
    for each t in arr
        if t <> invalid and rkType(t) = "roAssociativeArray"
            id = hmPrimStr(t.id)
            if id <> ""
                kind = hmPrimStr(t.kind)
                if kind = "" then kind = "unknown"
                s = {
                    id: id,
                    language: hmPrimStr(t.language),
                    title: hmPrimStr(t.title),
                    codec: hmPrimStr(t.codec),
                    isDefault: pbSsBool(t.default),
                    forced: pbSsBool(t.forced),
                    sdh: pbSsBool(t.sdh),
                    external: pbSsBool(t.external),
                    kind: kind,
                    ai: pbSsBool(t.ai),
                    lowConfidence: pbSsBool(t.low_confidence),
                    delayMs: pbSsDelayClamp(hmIntOrDef(t.delay_ms, 0)),
                    isText: (kind = "text")
                }
                s.label = pbSsSubLabel(s)
                s.detail = pbSsSubDetail(s)
                s.burn = pbServerSubBurn(t)
                out.subs.Push(s)
            end if
        end if
    end for
    return out
end function

' SubtitleLanguages.label: "English (AI)",
' "English · Commentary" — the title rides only on a
' non-AI sub that carries one
function pbSsSubLabel(s as object) as string
    lang = pbSubLangName(hmPrimStr(s.language))
    if hmBoolOrDef(s.ai, false) then return lang + " (AI)"
    title = hmPrimStr(s.title)
    if title <> "" then return lang + " · " + title
    return lang
end function

' SubtitleLanguages.detail: the small line — low
' confidence, forced, sdh, file — every one that
' applies, joined (unlike the conversion sheet's
' first-match detail, which is the older pbServerSubDetail)
function pbSsSubDetail(s as object) as string
    parts = []
    if hmBoolOrDef(s.ai, false) and hmBoolOrDef(s.lowConfidence, false) then parts.Push("low confidence")
    if hmBoolOrDef(s.forced, false) then parts.Push("Forced")
    if hmBoolOrDef(s.sdh, false) then parts.Push("SDH")
    if hmBoolOrDef(s.external, false) and not hmBoolOrDef(s.ai, false) then parts.Push("File")
    return hmJoinParts(parts, " · ")
end function

' ServerSubtitleState.textSubtitles
function pbSsTextSubs(subs as object) as object
    out = []
    for each s in subs
        if hmBoolOrDef(s.isText, false) then out.Push(s)
    end for
    return out
end function

' the player's own subtitle tracks the sheet still
' lists (AudioSubsSheet's ownGroups). Android's rule
' filters the player's text groups by track-format
' mime: all of them when the server has no text subs,
' only the image-kind ones (PGS / VobSub / DVB) once it
' does. Roku exposes no track mimes, so this is an
' APPROXIMATION of that rule, not the rule itself: the
' node's list and the server's embedded list are both
' in the file's stream order, so node track i is taken
' to be the server's embedded sub i, and only the ones
' the server calls image-kind are offered. When the
' counts disagree the correspondence can't be trusted
' and every node track lists (the pre-subsystem
' behaviour). Returns the node indices to offer.
function pbSsNodeSubRows(subs as object, nodeCount as integer) as object
    out = []
    if pbSsTextSubs(subs).Count() = 0
        for i = 0 to nodeCount - 1
            out.Push(i)
        end for
        return out
    end if
    embedded = []
    for each s in subs
        if not hmBoolOrDef(s.external, false) then embedded.Push(s)
    end for
    if embedded.Count() <> nodeCount
        for i = 0 to nodeCount - 1
            out.Push(i)
        end for
        return out
    end if
    for i = 0 to nodeCount - 1
        if hmPrimStr(embedded[i].kind) = "image" then out.Push(i)
    end for
    return out
end function

' ------------------------------------------------------------ the node's own tracks
' A file the node plays itself: it knows its tracks by the
' file's own numbers ("3", "mkv/6"), never by their place in
' the list, and a pick has to say that number. Asked for the
' third of three tracks as "2" a real Roku played the first
' (Dec 24 2026).

function pbNodeTrackId(t as dynamic) as string
    if rkType(t) <> "roAssociativeArray" then return ""
    return hmPrimStr(t.Track)
end function

function pbNodeSubId(t as dynamic) as string
    if rkType(t) <> "roAssociativeArray" then return ""
    return hmPrimStr(t.TrackName)
end function

' what the file calls a track. the firmware wraps a name:
' "#uniq:Commentary(2)", "#uniq:(1)" for none
function pbNodeTrackTitle(t as dynamic) as string
    if rkType(t) <> "roAssociativeArray" then return ""
    title = hmPrimStr(t.Name)
    if title = "" then title = hmPrimStr(t.Description)
    if left(title, 6) = "#uniq:"
        title = mid(title, 7)
        cut = 0
        for i = 1 to len(title)
            if mid(title, i, 1) = "(" then cut = i
        end for
        if cut > 0 and right(title, 1) = ")" then title = left(title, cut - 1)
    end if
    return title.Trim()
end function

' "English · Commentary": the language in words, then the title
function pbTrackWords(language as string, title as string, fallback as string) as string
    name = ""
    if language <> "" and lcase(language) <> "und" then name = pbSubLangName(language)
    if name = "" then name = title
    if name = "" then return fallback
    if title <> "" and lcase(title) <> lcase(name) then return name + " · " + title
    return name
end function

function pbNodeTrackLabel(t as dynamic, n as integer) as string
    language = ""
    if rkType(t) = "roAssociativeArray" then language = hmPrimStr(t.Language)
    return pbTrackWords(language, pbNodeTrackTitle(t), "Track " + iplIntStr(n + 1))
end function

function pbServerAudioWords(track as object) as string
    return pbTrackWords(hmPrimStr(track.language), hmPrimStr(track.title), "Audio " + iplIntStr(track.index + 1))
end function

' the audio rows of a file the node plays: the server knows
' the channels and the codec too, when both list as many
function pbNodeAudioRows(nodeTracks as object, serverAudio as object) as object
    out = []
    same = (nodeTracks.Count() = serverAudio.Count())
    for i = 0 to nodeTracks.Count() - 1
        if same
            out.Push({ label: pbServerAudioWords(serverAudio[i]), detail: serverAudio[i].detail })
        else
            out.Push({ label: pbNodeTrackLabel(nodeTracks[i], i), detail: "" })
        end if
    end for
    return out
end function

' ------------------------------------------------------------ the languages to start in (pbParsePick)

' the pick's subtitle, when it's one drawn here
function pbPickedTextSub(pick as object, subs as object) as dynamic
    if pick.subtitle = "" then return invalid
    for each s in pbSsTextSubs(subs)
        if s.id = pick.subtitle then return s
    end for
    return invalid
end function

' the subtitle the node's n-th one is, by its name on the
' server ("s2"), or "" when it can't be told
function pbSubIdOfNodeSub(subs as object, nodeCount as integer, n as integer) as string
    embedded = []
    for each s in subs
        if not hmBoolOrDef(s.external, false) then embedded.Push(s)
    end for
    if embedded.Count() <> nodeCount or n < 0 or n >= nodeCount then return ""
    return embedded[n].id
end function

function pbTrackPickPath(file as object) as string
    p = "/api/player/track-pick/" + file.itemType + "/" + file.itemId
    if file.part <> "" then p = p + "?part=" + hmUrlEncode(file.part)
    return p
end function

function pbAudioPickBody(index as integer) as string
    return "{""audio"":" + iplIntStr(index) + "}"
end function

function pbSubPickBody(id as string) as string
    if id = "" then return "{""subtitle"":null}"
    return "{""subtitle"":" + vxEscapeJsonString(id) + "}"
end function

' the language the subtitle search opens with
function pbSubLangStart(settings as dynamic) as string
    if rkType(settings) <> "roAssociativeArray" then return "en"
    lang = pbSubLangNormalize(hmPrimStr(settings.subtitle_language))
    for each l in pbSubLangs()
        if l = lang then return l
    end for
    return "en"
end function

' the same track on the other side: the node's n-th as the
' server counts them (the converter's &audio=), and back. -1
' when it can't be told, so the default plays and never a
' wrong language. a list that leaves some out (a sound this
' Roku can't play) is matched by language
function pbServerAudioOf(nodeTracks as object, n as integer, serverAudio as object) as integer
    if n < 0 or n >= nodeTracks.Count() then return -1
    if serverAudio.Count() = 0 then return n
    at = pbSameTrack(nodeTracks, n, serverAudio)
    if at < 0 then return -1
    return serverAudio[at].index
end function

function pbNodeAudioOf(nodeTracks as object, serverAudio as object, index as integer) as integer
    at = -1
    for i = 0 to serverAudio.Count() - 1
        if serverAudio[i].index = index then at = i
    end for
    if at < 0
        if serverAudio.Count() = 0 and index < nodeTracks.Count() then return index
        return -1
    end if
    return pbSameTrack(serverAudio, at, nodeTracks)
end function

' a picture subtitle the node shows, as the converter burns it
' in (&burn=), or -1
function pbBurnOfNodeSub(subs as object, nodeCount as integer, n as integer) as integer
    embedded = []
    for each s in subs
        if not hmBoolOrDef(s.external, false) then embedded.Push(s)
    end for
    if embedded.Count() <> nodeCount or n < 0 or n >= nodeCount then return -1
    return embedded[n].burn
end function

function pbSameTrack(here as object, n as integer, there as object) as integer
    if here.Count() = there.Count() then return n
    language = hmPrimStr(here[n].language)
    nth = 0
    for i = 0 to n - 1
        if pbSubLangSame(hmPrimStr(here[i].language), language) then nth = nth + 1
    end for
    for i = 0 to there.Count() - 1
        if pbSubLangSame(hmPrimStr(there[i].language), language)
            if nth = 0 then return i
            nth = nth - 1
        end if
    end for
    return -1
end function

' the sidecar a download just saved, picked the way
' SubtitleSearch picks it: the LAST text sub that is
' external, not AI, in the language asked for
function pbSsSavedDownload(subs as object, lang as string) as dynamic
    found = invalid
    for each s in pbSsTextSubs(subs)
        if hmBoolOrDef(s.external, false) and not hmBoolOrDef(s.ai, false) and pbSubLangSame(hmPrimStr(s.language), lang)
            found = s
        end if
    end for
    return found
end function

' ServerSubtitleState.aiSubtitleFor: the AI sub already
' made for a language — the last AI text sub in it
function pbAiSubtitleFor(subs as object, lang as string) as dynamic
    found = invalid
    for each s in subs
        if hmBoolOrDef(s.ai, false) and hmBoolOrDef(s.isText, false) and pbSubLangSame(hmPrimStr(s.language), lang)
            found = s
        end if
    end for
    return found
end function

' ------------------------------------------------------------ delay (SubtitleDelay)

function pbSsDelayClamp(ms as integer) as integer
    if ms > 30000 then return 30000
    if ms < -30000 then return -30000
    return ms
end function

' "In sync", "0.3 s later", "1.2 s earlier" — one
' decimal of seconds, Android's %.1f spelling of
' ms / 1000.0. %.1f rounds the DOUBLE's exact value,
' and away from a tie that is plain integer rounding
' ((a + 50) \ 100 — the double's error, ~1e-13, can
' never cross a boundary a full 0.01 of a tenth
' away). At a tie (a ending in 50) the double itself
' sits a hair above or below the decimal tie and
' %.1f follows it: 150 ms is 0.14999… s and reads
' "0.1 s later", not "0.2" — pbSsTieBelow tells
' which side. (Multiplying the double out,
' int(sec * 10 + 0.5), is NOT the same: 0.15 * 10
' rounds to exactly 1.5 in binary and the tie is
' lost.)
function pbSsDelayDescribe(ms as integer) as string
    if ms = 0 then return "In sync"
    a = ms
    if a < 0 then a = -a
    tenths = (a + 50) \ 100
    if a mod 100 = 50 and pbSsTieBelow(a) then tenths = tenths - 1
    txt = iplIntStr(tenths \ 10) + "." + iplIntStr(tenths mod 10)
    if ms > 0 then return txt + " s later"
    return txt + " s earlier"
end function

' true when the double nearest a / 1000 sits BELOW
' the exact decimal (a a tie value, ending in 50).
' a / 1000 = ((2q + 1) / 5) / 4 with q = a \ 100, and
' dividing by 4 is exact in binary, so the side is
' decided by (2q + 1) / 5: its fraction is r / 5, a
' period-4 binary pattern, and the first bit past
' the 53-bit mantissa is the tail's head — 0 means
' the tail is under half a ULP and the double sits
' below. An exact value (r = 0) is no tie at all in
' binary: %.1f's half-up stands.
function pbSsTieBelow(a as integer) as boolean
    n = 2 * (a \ 100) + 1
    s = n \ 5
    rmd = n mod 5
    if rmd = 0 then return false
    bits = 0
    t = s
    while t > 0
        bits = bits + 1
        t = t \ 2
    end while
    guard = -1
    while guard < 0
        rmd = rmd * 2
        bit = rmd \ 5
        rmd = rmd mod 5
        if bits > 0 or bit = 1
            bits = bits + 1
            if bits = 54 then guard = bit
        end if
    end while
    return guard = 0
end function

' the delay save's body (SubtitleApiClient.saveDelay:
' the value is clamped before it is written)
function pbSsDelayBody(ms as integer) as string
    return "{""delay_ms"":" + pbSsIntText(pbSsDelayClamp(ms)) + "}"
end function

' an integer in decimal, sign included (iplIntStr
' drops the sign; the delay is the one signed value
' these bodies write)
function pbSsIntText(v as integer) as string
    if v < 0 then return "-" + iplIntStr(-v)
    return iplIntStr(v)
end function

' SubtitleApiClient's routes for one subtitle of an
' item (the state passes no part — see the header)
function pbSubtitlePath(file as object, subId as string) as string
    return "/api/player/subtitle/" + pbSubtitleOf(file, subId)
end function

' the same subtitle ids mean something else in another copy
function pbSubtitleOf(file as object, subId as string) as string
    q = file.itemType + "/" + file.itemId + "?sub=" + hmUrlEncode(subId)
    if file.part <> "" then q = q + "&part=" + hmUrlEncode(file.part)
    return q
end function

function pbSubtitleDelayPath(file as object, subId as string) as string
    return "/api/player/subtitle-delay/" + pbSubtitleOf(file, subId)
end function

' ------------------------------------------------------------ WebVTT (WebVtt)
' a small WebVTT reader: timings and text only, tags
' stripped. Cues come back sorted by start.

' "01:02:03.456", "02:03.456" (a comma works too) in
' ms; -1 when the text isn't a time
function pbVttTime(s as string) as longinteger
    t = pbReplaceAll(hmTrim(s), ",", ".")
    main = t
    fracText = "0"
    dot = instr(1, t, ".")
    if dot > 0
        main = left(t, dot - 1)
        fracText = mid(t, dot + 1)
    end if
    digits = ""
    for i = 1 to len(fracText)
        c = mid(fracText, i, 1)
        if c < "0" or c > "9" then exit for
        digits = digits + c
    end for
    while len(digits) < 3
        digits = digits + "0"
    end while
    frac = val(left(digits, 3)) * 1&
    bits = pbSsSplit(main, ":")
    ' Android trims each bit before reading it, so a
    ' space-padded component ("00: 01.000") still reads
    for i = 0 to bits.Count() - 1
        bits[i] = hmTrim(bits[i])
    end for
    secs = -1&
    if bits.Count() = 3
        if not pbSsIsDigits(bits[0]) or not pbSsIsDigits(bits[1]) or not pbSsIsDigits(bits[2]) then return -1&
        secs = val(bits[0]) * 3600& + val(bits[1]) * 60& + val(bits[2]) * 1&
    else if bits.Count() = 2
        if not pbSsIsDigits(bits[0]) or not pbSsIsDigits(bits[1]) then return -1&
        secs = val(bits[0]) * 60& + val(bits[1]) * 1&
    end if
    if secs < 0& then return -1&
    return secs * 1000& + frac
end function

function pbSsIsDigits(s as string) as boolean
    if s = "" then return false
    for i = 1 to len(s)
        c = mid(s, i, 1)
        if c < "0" or c > "9" then return false
    end for
    return true
end function

function pbVttParse(body as string) as object
    cues = []
    if body = invalid then return cues
    text = body
    if left(text, 1) = chr(65279) then text = mid(text, 2)
    ' Android normalizes the endings first (\r\n, then
    ' any lone \r, both to \n) before it reads a line
    text = pbReplaceAll(text, chr(13) + chr(10), chr(10))
    text = pbReplaceAll(text, chr(13), chr(10))
    lines = pbSsSplit(text, chr(10))
    block = []
    for i = 0 to lines.Count()
        flush = false
        if i < lines.Count()
            line = lines[i]
            if right(line, 1) = chr(13) then line = left(line, len(line) - 1)
            if hmTrim(line) = "" then flush = true else block.Push(line)
        else
            flush = true
        end if
        if flush and block.Count() > 0
            cue = pbVttBlock(block)
            if cue <> invalid then cues.Push(cue)
            block = []
        end if
    end for
    return pbCueSort(cues)
end function

' one block: the timing line wherever it sits (a cue
' identifier or a NOTE may precede it), the text after
' it. Invalid for a block with no timing line, a bad
' time, an end at or before the start, or no text.
function pbVttBlock(block as object) as dynamic
    at = -1
    for i = 0 to block.Count() - 1
        if instr(1, block[i], "-->") > 0
            at = i
            exit for
        end if
    end for
    if at < 0 then return invalid
    head = block[at]
    arrow = instr(1, head, "-->")
    startMs = pbVttTime(left(head, arrow - 1))
    rest = hmTrim(mid(head, arrow + 3))
    endText = rest
    for j = 1 to len(rest)
        c = mid(rest, j, 1)
        if c = " " or c = chr(9)
            endText = left(rest, j - 1)
            exit for
        end if
    end for
    endMs = pbVttTime(endText)
    if startMs < 0& or endMs < 0& or endMs <= startMs then return invalid
    bodyText = ""
    for i = at + 1 to block.Count() - 1
        if i > at + 1 then bodyText = bodyText + chr(10)
        bodyText = bodyText + pbVttClean(block[i])
    end for
    bodyText = pbSsTrimChars(bodyText)
    if bodyText = "" then return invalid
    return { startMs: startMs, endMs: endMs, text: bodyText }
end function

' WebVtt.clean: tags out, the named entities in
' (ampersand last, as Android replaces them)
function pbVttClean(line as string) as string
    out = ""
    i = 1
    while i <= len(line)
        c = mid(line, i, 1)
        if c = "<"
            closeAt = instr(i, line, ">")
            if closeAt > 0
                i = closeAt + 1
            else
                out = out + c
                i = i + 1
            end if
        else
            out = out + c
            i = i + 1
        end if
    end while
    out = pbReplaceAll(out, "&lt;", "<")
    out = pbReplaceAll(out, "&gt;", ">")
    out = pbReplaceAll(out, "&nbsp;", " ")
    out = pbReplaceAll(out, "&lrm;", "")
    out = pbReplaceAll(out, "&rlm;", "")
    out = pbReplaceAll(out, "&quot;", chr(34))
    out = pbReplaceAll(out, "&#39;", "'")
    out = pbReplaceAll(out, "&amp;", "&")
    return hmTrim(out)
end function

' the cues on screen at [ms], oldest first (cues
' sorted by start): binary search to the last cue that
' has started, then a short walk back over the ones
' still open — Android's activeAt, its 24-cue window
' included
function pbVttActiveAt(cues as object, ms as longinteger) as object
    out = []
    if cues.Count() = 0 then return out
    lo = 0
    hi = cues.Count() - 1
    last = -1
    while lo <= hi
        midI = (lo + hi) \ 2
        if cues[midI].startMs <= ms
            last = midI
            lo = midI + 1
        else
            hi = midI - 1
        end if
    end while
    if last < 0 then return out
    i = last
    while i >= 0 and last - i < 24
        if cues[i].endMs > ms then out.Push(cues[i])
        i = i - 1
    end while
    rev = []
    for j = out.Count() - 1 to 0 step -1
        rev.Push(out[j])
    end for
    return rev
end function

' the lines to draw at a player position: the
' subtitle's own clock is the position minus the
' delay (SubtitleDelay.subtitleClock), the open cues
' joined — "" when nothing is on screen
function pbSsLinesAt(cues as object, posMs as longinteger, delayMs as integer) as string
    clock = posMs - delayMs * 1&
    on = pbVttActiveAt(cues, clock)
    if on.Count() = 0 then return ""
    txt = ""
    for i = 0 to on.Count() - 1
        if i > 0 then txt = txt + chr(10)
        txt = txt + on[i].text
    end for
    return txt
end function

' a merge sort by startMs (WebVtt.parse sorts)
function pbCueSort(cues as object) as object
    n = cues.Count()
    if n <= 1 then return cues
    midN = n \ 2
    leftArr = []
    rightArr = []
    for i = 0 to midN - 1
        leftArr.Push(cues[i])
    end for
    for i = midN to n - 1
        rightArr.Push(cues[i])
    end for
    a = pbCueSort(leftArr)
    b = pbCueSort(rightArr)
    out = []
    ia = 0
    ib = 0
    while ia < a.Count() and ib < b.Count()
        if a[ia].startMs <= b[ib].startMs
            out.Push(a[ia])
            ia = ia + 1
        else
            out.Push(b[ib])
            ib = ib + 1
        end if
    end while
    while ia < a.Count()
        out.Push(a[ia])
        ia = ia + 1
    end while
    while ib < b.Count()
        out.Push(b[ib])
        ib = ib + 1
    end while
    return out
end function

' ------------------------------------------------------------ Find Subtitles
' AudioSubsSheet's search tab: SUB_LANGS, the search
' route and the manual download (PlayerApiClient.
' searchSubtitles / downloadSubtitle over
' SubtitleSearchEnvelope / SubtitleDownloadRequest).

' the languages the tab offers, in Android's order
function pbSubLangs() as object
    return ["en", "es", "fr", "de", "it", "pt", "ja", "ko", "zh", "nl", "pl", "ru"]
end function

' the tab (and the AI rows) exist only for a movie or
' an episode with a numeric id — AudioSubsSheet's
' canSearchSubs and ServerSubtitleState.canAi are the
' same test
function pbCanSubsTab(itemType as string, itemId as string) as boolean
    if itemType <> "movie" and itemType <> "episode" then return false
    return hmIsIntText(itemId)
end function

function pbSubSearchPath(kind as string, itemId as string, lang as string) as string
    return "/api/video/subtitles/search/" + kind + "/" + itemId + "?lang=" + lang
end function

' the search answer's candidates, with the row's two
' lines computed the way CandidateRow computes them:
' head is the title, or "provider (language)" when the
' title is blank; meta is the provider, then HASH
' MATCH / HI / Forced marks, then the score as a
' rounded percent when it is above zero
function pbParseSubCandidates(data as dynamic) as object
    out = { has: false, candidates: [] }
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    arr = data.candidates
    if arr = invalid or rkType(arr) <> "roArray" then return out
    out.has = true
    for each c in arr
        if c <> invalid and rkType(c) = "roAssociativeArray"
            cand = {
                candidateId: hmPrimStr(c.candidate_id),
                provider: hmPrimStr(c.provider),
                title: hmPrimStr(c.title),
                score: pbSsDouble(c.score),
                hashMatch: pbSsBool(c.hash_match),
                downloadCount: hmIntOrDef(c.download_count, 0),
                language: hmPrimStr(c.language),
                hi: pbSsBool(c.hi),
                forced: pbSsBool(c.forced)
            }
            if cand.language = "" then cand.language = "en"
            cand.head = pbCandidateHead(cand)
            cand.meta = pbCandidateMeta(cand)
            out.candidates.Push(cand)
        end if
    end for
    return out
end function

function pbCandidateHead(cand as object) as string
    if hmPrimStr(cand.title) <> "" then return cand.title
    return hmPrimStr(cand.provider) + " (" + hmPrimStr(cand.language) + ")"
end function

function pbCandidateMeta(cand as object) as string
    meta = hmPrimStr(cand.provider)
    if hmBoolOrDef(cand.hashMatch, false) then meta = meta + " · HASH MATCH"
    if hmBoolOrDef(cand.hi, false) then meta = meta + " · HI"
    if hmBoolOrDef(cand.forced, false) then meta = meta + " · Forced"
    score = pbSsDouble(cand.score)
    if score > 0.0 then meta = meta + " · " + iplIntStr(int(score + 0.5)) + "%"
    return meta
end function

' SubtitleDownloadRequest as the client writes it:
' kind, item_id, lang, candidate_id
function pbSubDownloadBody(kind as string, itemId as integer, lang as string, candidateId as string) as string
    return "{""kind"":""" + pbJsonEsc(kind) + """,""item_id"":" + iplIntStr(itemId) + ",""lang"":""" + pbJsonEsc(lang) + """,""candidate_id"":""" + pbJsonEsc(candidateId) + """}"
end function

' ------------------------------------------------------------ AI subtitles
' AiSubtitleJob / AiSubtitleJobs and the jobs routes
' (SubtitleApiClient.startAiJob / aiJobs /
' cancelAiJob).

function pbAiJobsPath(kind as string, itemId as string) as string
    return "/api/video/subtitles/ai/jobs?kind=" + kind + "&item_id=" + itemId
end function

' the start body: kind, item_id, lang (letters, digits
' and dashes only — the client filters the language
' before it is written), origin "player"
function pbAiStartBody(kind as string, itemId as integer, lang as string) as string
    clean = ""
    for i = 1 to len(lang)
        c = mid(lang, i, 1)
        if (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or (c >= "0" and c <= "9") or c = "-"
            clean = clean + c
        end if
    end for
    return "{""kind"":""" + pbJsonEsc(kind) + """,""item_id"":" + iplIntStr(itemId) + ",""lang"":""" + clean + """,""origin"":""player""}"
end function

function pbAiCancelPath(jobIdText as string) as string
    return "/api/video/subtitles/ai/jobs/" + jobIdText + "/cancel"
end function

' ServerSubtitleParser.job: an entry with no id is
' dropped; the state defaults to "queued"
function pbParseAiJob(o as dynamic) as dynamic
    if o = invalid or rkType(o) <> "roAssociativeArray" then return invalid
    if o.id = invalid then return invalid
    t = rkType(o.id)
    idOk = (t = "Integer" or t = "LongInteger" or t = "Float" or t = "Double")
    if not idOk and (t = "String" or t = "roString") then idOk = hmIsIntText(hmPrimStr(o.id))
    if not idOk then return invalid
    state = hmPrimStr(o.state)
    if state = "" then state = "queued"
    eta = -1&
    if o.eta_seconds <> invalid then eta = pbLongOf(o.eta_seconds)
    qpos = -1
    if o.position <> invalid then qpos = hmIntOrDef(o.position, -1)
    return {
        idText: hmIdStr(o.id),
        state: state,
        language: hmPrimStr(o.language),
        progress: pbSsDouble(o.progress),
        stage: hmPrimStr(o.stage),
        etaSeconds: eta,
        position: qpos,
        confidence: pbSsDouble(o.confidence),
        verdict: hmPrimStr(o.verdict),
        error: hmPrimStr(o.error)
    }
end function

' endpoint 5's answer: { jobs, available, why,
' watching } — available defaults to true
function pbParseAiJobs(data as dynamic) as object
    out = { has: false, jobs: [], available: true, why: "", watching: false }
    if data = invalid or rkType(data) <> "roAssociativeArray" then return out
    out.has = true
    arr = data.jobs
    if arr <> invalid and rkType(arr) = "roArray"
        for each o in arr
            job = pbParseAiJob(o)
            if job <> invalid then out.jobs.Push(job)
        end for
    end if
    ' available reads as Android's booleanOrNull ?: true:
    ' only a real boolean counts — any other value (a
    ' string, a number) leaves the default true, unlike
    ' pbSsBool's "1" rule the other flags here follow
    if data.available <> invalid and rkType(data.available) = "Boolean" then out.available = data.available
    out.why = hmPrimStr(data.why)
    out.watching = pbSsBool(data.watching)
    return out
end function

' AiSubtitleJobs.forLanguage: the newest job for a
' language, in whichever code the server wrote it
function pbAiJobForLanguage(jobs as object, lang as string) as dynamic
    for each job in jobs
        if pbSubLangSame(hmPrimStr(job.language), lang) then return job
    end for
    return invalid
end function

' the poll's second look (pollAi): the job being
' watched, found by its id when the language match
' misses
function pbAiJobById(jobs as object, idText as string) as dynamic
    for each job in jobs
        if hmPrimStr(job.idText) = idText then return job
    end for
    return invalid
end function

function pbAiIsActive(job as object) as boolean
    if job = invalid then return false
    st = hmPrimStr(job.state)
    return st = "queued" or st = "running" or st = "paused"
end function

' the words for a job that ended without subtitles;
' "" when it didn't (AiSubtitleJob.problem)
function pbAiProblem(job as object) as string
    if job = invalid then return ""
    st = hmPrimStr(job.state)
    err = hmPrimStr(job.error)
    if st = "failed"
        if err <> "" then return err
        return "Making them didn't work."
    end if
    if st = "no_match"
        if err <> "" then return err
        return "The audio isn't in that language."
    end if
    if st = "discarded"
        if err <> "" then return err
        return "What came out looked made up, so it wasn't kept."
    end if
    return ""
end function

' a short line for the row: place in line, percent and
' time left (AiSubtitleJob.statusLine)
function pbAiStatusLine(job as object) as string
    st = hmPrimStr(job.state)
    if st = "queued"
        p = hmIntOrDef(job.position, -1)
        if p <= 0 then return "Waiting in line"
        if p = 1 then return "Next in line"
        return pbAiOrdinal(p) + " in line"
    end if
    if st = "paused" then return "Waiting while someone else watches"
    if st = "running"
        line = "Making subtitles · " + iplIntStr(pbAiPercent(pbSsDouble(job.progress))) + "%"
        eta = pbAiEtaText(pbLongOf(job.etaSeconds))
        if eta <> "" then line = line + " · " + eta
        return line
    end if
    if st = "done" then return "Ready"
    if st = "cancelled" then return "Stopped"
    prob = pbAiProblem(job)
    if prob <> "" then return prob
    return st
end function

' (progress clamped to 0..1 * 100), truncated —
' AiSubtitleJob.percent
function pbAiPercent(progress as double) as integer
    p = progress
    if p < 0.0 then p = 0.0
    if p > 1.0 then p = 1.0
    return int(p * 100.0)
end function

function pbAiOrdinal(n as integer) as string
    suffix = "th"
    r100 = n mod 100
    if r100 < 11 or r100 > 13
        r10 = n mod 10
        if r10 = 1 then suffix = "st"
        if r10 = 2 then suffix = "nd"
        if r10 = 3 then suffix = "rd"
    end if
    return iplIntStr(n) + suffix
end function

' "about 6 min left"; "" when the server can't say
' yet (AiSubtitleJob.etaText's null)
function pbAiEtaText(seconds as longinteger) as string
    if seconds <= 0& then return ""
    if seconds < 60& then return "less than a minute left"
    mins = (seconds + 30&) \ 60&
    if mins < 1& then mins = 1&
    if mins < 90& then return "about " + pbSsLongText(mins) + " min left"
    h = mins \ 60&
    remM = mins mod 60&
    if remM = 0& then return "about " + pbSsLongText(h) + " h left"
    return "about " + pbSsLongText(h) + " h " + pbSsLongText(remM) + " min left"
end function

' ------------------------------------------------------------ error words
' the two clients pick their error text differently.

' SubtitleApiClient's rule (HomeVideosApiClient.
' message with its FORBIDDEN): the body's message
' first, then the stock lines by code, then the
' body's error when it reads as a sentence, then the
' fallback. o is the parsed error body (invalid when
' there was none).
function pbSsErrorMessage(code as integer, o as dynamic) as string
    if o <> invalid and rkType(o) = "roAssociativeArray"
        msg = hmPrimStr(o.message)
        if msg <> "" then return msg
    end if
    if code = 401 then return "Not signed in. Pick your profile again."
    if code = 403 then return "This profile can't do that."
    if code = 404 then return "This isn't on the server any more."
    if o <> invalid and rkType(o) = "roAssociativeArray"
        e = hmPrimStr(o.error)
        if instr(1, e, " ") > 0 then return e
    end if
    return "The server couldn't do that. Try again."
end function

' PlayerApiClient's rule (readResponse / execute): a
' plain 401 reads as not signed in; every other HTTP
' failure is the code itself. (A transport failure
' never reaches here — the caller writes "Unable to
' reach SoulSync server", that client's own words.)
function pbPlayerApiErrorMessage(code as integer) as string
    if code = 401 then return "Not signed in to SoulSync. Pick your profile again."
    return "Server returned HTTP " + iplIntStr(code)
end function

' ------------------------------------------------------------ small helpers

' a JSON number as a double (0 when absent or not a
' number — the parsers' num()). The * 1# keeps the
' value a real Double: returning a Float where a
' Double is declared is a type error on the device.
function pbSsDouble(v as dynamic) as double
    if v = invalid then return 0#
    t = rkType(v)
    if t = "Integer" or t = "LongInteger" or t = "Float" or t = "Double" then return v * 1#
    return 0#
end function

' a string as a JSON string literal's contents:
' quotes, backslashes and control characters escaped
function pbJsonEsc(s as string) as string
    out = ""
    for i = 1 to len(s)
        c = mid(s, i, 1)
        if c = chr(34)
            out = out + "\" + chr(34)
        else if c = "\"
            out = out + "\\"
        else if c = chr(10)
            out = out + "\n"
        else if c = chr(13)
            out = out + "\r"
        else if c = chr(9)
            out = out + "\t"
        else if asc(c) < 32
            out = out + "\u" + pbSsHex4(asc(c))
        else
            out = out + c
        end if
    end for
    return out
end function

function pbSsHex4(n as integer) as string
    digits = "0123456789abcdef"
    out = ""
    v = n
    for i = 1 to 4
        out = mid(digits, (v mod 16) + 1, 1) + out
        v = v \ 16
    end for
    return out
end function

' split on a single-character separator, keeping
' empty parts (the house has no String.split)
function pbSsSplit(s as string, sep as string) as object
    out = []
    rest = s
    while true
        i = instr(1, rest, sep)
        if i = 0 then exit while
        out.Push(left(rest, i - 1))
        rest = mid(rest, i + 1)
    end while
    out.Push(rest)
    return out
end function

function pbReplaceAll(s as string, fromText as string, toText as string) as string
    if fromText = "" then return s
    out = ""
    rest = s
    while true
        i = instr(1, rest, fromText)
        if i = 0 then exit while
        out = out + left(rest, i - 1) + toText
        rest = mid(rest, i + len(fromText))
    end while
    return out + rest
end function

' trim newlines and spaces from both ends (WebVtt's
' body trim('\n', ' '))
function pbSsTrimChars(s as string) as string
    out = s
    trimming = true
    while trimming and len(out) > 0
        c = left(out, 1)
        if c = chr(10) or c = " "
            out = mid(out, 2)
        else
            trimming = false
        end if
    end while
    trimming = true
    while trimming and len(out) > 0
        c = right(out, 1)
        if c = chr(10) or c = " "
            out = left(out, len(out) - 1)
        else
            trimming = false
        end if
    end while
    return out
end function

' a LongInteger in decimal (str() prints big values
' lossily; job counts and ETAs are small, but the
' digits are cheap to get right)
function pbSsLongText(v as longinteger) as string
    if v = 0& then return "0"
    neg = v < 0&
    n = v
    if neg then n = -n
    out = ""
    while n > 0&
        d = n mod 10&
        out = chr(48 + int(d)) + out
        n = n \ 10&
    end while
    if neg then out = "-" + out
    return out
end function

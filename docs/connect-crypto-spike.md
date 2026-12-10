# SoulSync Connect crypto feasibility spike — Roku (BrightScript / SceneGraph)

**Date:** Dec 10, 2026
**Question:** Can a Roku channel implement the client side of SoulSync Connect pairing
(DESIGN-CONNECT v0) — HPKE open + Ed25519 envelope verification + SHA-256 `code_hash` —
and if so, which primitives are native and which must be written in pure BrightScript?
**Short answer:** Yes, the math is feasible. Two primitives are native (SHA-256/SHA-512,
HMAC-SHA256), three must be hand-written in pure BrightScript (X25519, ChaCha20-Poly1305,
Ed25519 verify), and there is exactly **one genuine security gap**: classic BrightScript
has no documented cryptographically secure random source for the ephemeral X25519 key.
That gap, not the HPKE math, is the decision Boulder has to make. Details and the one
hard constraint (Roku's native Ed25519 path is beta-only and unpublishable today) are in
§5.

Sources for the protocol side: `~/workspace/soulsync-mobile-app/spec/README.md`,
`~/workspace/soulsync-mobile-app/spec/conformance-vectors.json`, and the Android reference
implementation in `~/workspace/soulsync-mobile-app/android/core/connect/` (notably
`RawRfc9180Hpke.kt`, `RendezvousAnswerVerifier.kt`, `PairingCode.kt`, `RendezvousClient.kt`).
Roku claims are cited to Roku developer documentation inline; URLs are collected in §6.

---

## 1. What the Roku client actually has to compute

Decomposed from the Android reference implementation, in order. This is the *complete*
crypto workload of pairing — it happens once per pairing, over tiny inputs:

1. **Parse the pairing code** (16 chars, Crockford Base32 alphabet
   `0123456789ABCDEFGHJKMNPQRSTVWXYZ`) and compute
   `code_hash = lowercase hex SHA-256(code as UTF-8)`. (`PairingCode.kt`)
2. **Generate an ephemeral X25519 keypair**; send `POST /v1/lookup` with only
   `code_hash` + the ephemeral public key (base64url). The raw code never goes to
   `connect.ssync.net`. (`RendezvousClient.kt`)
3. **Build the HPKE `info`**: ASCII `"soulsync-connect-hpke-info-v1\n"` followed by the
   `code_hash` lowercase hex. (Option B: info is built from `code_hash` only.)
4. **HPKE Base Mode open** (RFC 9180; KEM `0x0020` DHKEM(X25519, HKDF-SHA256),
   KDF `0x0001` HKDF-SHA256, AEAD `0x0003` ChaCha20-Poly1305) of the raw wire format
   `enc (32 bytes) || ciphertext`, empty AAD:
   - derive the recipient public key from the ephemeral private key (X25519 scalar mult);
   - X25519 agreement(private, enc) → DH (must reject low-order points, as BouncyCastle's
     `X25519.calculateAgreement` returning false does in the Android code);
   - DHKEM `ExtractAndExpand`: HKDF-style labeled extract/expand using **HMAC-SHA256** only;
   - key schedule: more labeled extract/expand (HMAC-SHA256 only) → 32-byte AEAD key,
     12-byte base nonce (single-shot, sequence number 0, so nonce = base_nonce);
   - ChaCha20-Poly1305 open; plaintext is ~1.4 KB for the conformance sealed answer.
5. **Parse the inner envelope** `{"payload": {...}, "signature": "<unpadded base64url>"}`;
   re-serialize `payload` as compact canonical JSON (keys sorted alphabetically — the
   reference matches Python `json.dumps(..., separators=(',',':'), sort_keys=True)`);
   **verify the Ed25519 signature** over those canonical bytes using
   `payload.server_pubkey` (32 raw bytes, base64url in the payload).
6. **Recompute `lookup_id` = lowercase hex SHA-256(raw 32-byte Ed25519 pubkey)** and
   assert constant-time equality with `payload.lookup_id`; assert constant-time equality
   of `payload.code_hash` with the requested `code_hash`; fingerprint = first 12 chars
   of `lookup_id`; `dns_id` = first 32 chars.

Non-crypto support work the port also needs (not primitives, listed so they aren't
forgotten): hex and unpadded-base64url codecs (BrightScript `roByteArray` has
`FromHexString`/`ToHexString`/`FromBase64String`/`ToBase64String`, but base64**url**
without padding needs a small hand-rolled codec — Roku's base64 is the standard
alphabet with padding), JSON parse + canonical re-serialization (BrightScript has
`ParseJson`/`FormatJson`; canonical key ordering and number/string formatting must be
verified byte-for-byte against the reference, since the Ed25519 signature covers the
canonical bytes), and constant-time compare (trivial loop in BrightScript).

Note what is **not** needed client-side: HKDF with SHA-512, Ed25519 *signing* (the
`identity.signing_seed_hex` derivation and the `signing` presence-hello vector in the
conformance file are server-side), and the `lookup_key` HMAC (computed by the connect
service from its secret, never by the app).

---

## 2. Primitive-by-primitive table

| # | Primitive (where used) | Native Roku support? | Plan |
|---|---|---|---|
| 1 | **SHA-256** — `code_hash` (step 1), `lookup_id` derivation (step 6), inside Ed25519 via SHA-512 (see #2) | **Yes.** `roEVPDigest` supports `sha256` (also sha224/384/512, sha1, md5); `Setup("sha256")` + `Process(roByteArray)` returns the digest as a hex string; `Update`/`Final` for streaming. Source: Roku docs, *roEVPDigest* — https://developer.roku.com/dev/docs/roevpdigest and *ifEVPDigest* — https://developer.roku.com/dev/docs/ifevpdigest | Native. One quirk to handle: `Process`/`Final` return a **hex string**, not bytes — convert with `roByteArray.FromHexString` when raw bytes are needed. |
| 2 | **SHA-512** — internal hash of Ed25519 verify (`H(R‖A‖M)`) | **Yes.** Same `roEVPDigest` list includes `sha512`. Source: same roEVPDigest doc as above. | Native, used inside the pure-BrightScript Ed25519 verifier. |
| 3 | **HMAC-SHA256** — every HPKE labeled extract/expand (step 4), i.e. the whole HKDF-SHA256 construction | **Yes.** `roHMAC` / `ifHMAC`: `Setup(digestType, key as roByteArray)`, `Process(message)` returns the MAC as an `roByteArray`; digest types are those of `roEVPDigest`, so `"sha256"` is valid. Sources: archived Roku SDK doc *ifHMAC* — https://sdkdocs-archive.roku.com/ifHMAC_1611326.html ; current component catalogs likewise list `roHMAC` (ifHMAC: Setup, Update, Final, Process). | Native. **HKDF-SHA256 needs no separate implementation**: RFC 9180's `LabeledExtract`/`LabeledExpand` are exactly HMAC-SHA256 calls with prefixed inputs (see Android `RawRfc9180Hpke.kt`: `labeledExtract` is one `hmacSha256` call; `labeledExpand` is an HMAC counter loop), so HPKE's KDF layer is ~30 lines of BrightScript glue over native `roHMAC`. |
| 4 | **X25519** — ephemeral keypair generation, recipient pubkey derivation, DH agreement with `enc` (steps 2, 4) | **No.** No BrightScript component does ECDH/Curve25519: the classic crypto components are `roEVPDigest`, `roEVPCipher`, `roHMAC`, `roRSA` (RSA only), `roDeviceCrypto` (device-bound AES, see #8). The RSG 2.0 SubtleCrypto (see #6) supports only digest, HMAC, RSA, ECDSA, Ed25519 sign/verify, and DeviceCrypto encrypt/decrypt — "every other method, and any unsupported algorithm, returns a promise that rejects with a not-implemented error," so `deriveBits`/ECDH with X25519 is out there too. Sources: *Subtle* — https://developer.roku.com/dev/docs/rsg-sdk-subtle ; *roEVPCipher* cipher list — https://developer.roku.com/dev/docs/roevpcipher | **Pure BrightScript.** RFC 7748 Montgomery ladder over GF(2^255−19), 255 ladder steps. Field arithmetic on 10×26-bit limbs held in `LongInteger` (BrightScript has a 64-bit signed LongInteger — *Expressions, variables, and types*, https://developer.roku.com/dev/docs/expressions-variables-types ): a 26×26-bit limb product is < 2^52 and a full inner-product sum stays < 2^63, so no overflow if limbs are kept reduced — the standard ref10-style radix-2^26 design ports directly. Must include: scalar clamping, u-coordinate masking of the top bit, and the low-order-point rejection (check the DH output isn't all zero / is on the known small-order list), matching the Android behavior of failing the open when the agreement is rejected. |
| 5 | **ChaCha20-Poly1305 AEAD** — HPKE AEAD open, seq 0 (step 4) | **No.** `roEVPCipher`'s full supported-cipher list is AES (CBC/CFB/CFB1/CFB8/ECB/OFB), `aes-gcm-128` (Roku OS 15.2+), Blowfish, DES/3DES, DESX — **no ChaCha20, no Poly1305, in any mode**. The HPKE suite is fixed at AEAD `0x0003`, so the native AES-GCM cannot be substituted without changing the protocol (out of scope, and it would break conformance with the server and every other client). Source: *roEVPCipher* — https://developer.roku.com/dev/docs/roevpcipher (page updated 2026-10-12). | **Pure BrightScript.** ChaCha20 block function: 80 quarter-rounds of add/xor/rotate on 32-bit words. BrightScript `Integer` is 32-bit **signed** and there is no unsigned type, so adds must be done in `LongInteger` and masked to 32 bits, and rotates built from shifts — the standard workaround, correctness-critical and must be vector-tested (see §4). Poly1305: radix-2^26 limbs, `r` clamped, accumulator mod 2^130−5; LongInteger products as in #4. Workload is trivial: ~22 ChaCha blocks for the 1.4 KB sealed answer. |
| 6 | **Ed25519 verify** — inner envelope signature (step 5) | **Not in classic BrightScript.** No component verifies Ed25519: `roRSA` is RSA-only (and is historically unusable from Scene/Task threads, per Roku's own developer forum). **Partially, in the new RSG 2.0 SDK only:** its SubtleCrypto "supports … ECDSA and Ed25519 verification," and the firmware DSA host function offers `setSignAlgorithm` / `verify(data, signature)`. Sources: *Subtle* — https://developer.roku.com/dev/docs/rsg-sdk-subtle ; *createSubtleCrypto* — https://developer.roku.com/dev/docs/rsg-sdk-createsubtlecrypto ; *Runtime types* (DSA / CryptoKey / RokuKeyHandle) — https://developer.roku.com/dev/docs/rsg-sdk-runtime-types . **Why this cannot be the plan today:** (a) the RSG 2.0 SDK **requires Roku OS 16.0+ and is beta — "You cannot publish SDK apps on your own yet"** (sideload only; store publishing is a 2027 event per Roku's Q&A recaps). Source: *Getting started* — https://developer.roku.com/dev/docs/rsg-sdk-standing-docs-getting-started . (b) Even on OS 16, the docs don't establish that an *arbitrary runtime-received* public key can be verified: "Roku has no key generation or import, so the key data lives in RokuKeyHandle," and the DSA host loads a public key only via `setPublicKey(keyFileName)` — from a **file**, while `server_pubkey` arrives inside the sealed payload at runtime (writing it to `tmp:/` first is untested, and the expected key-file format is undocumented). (c) The DSA host is described as signing/verifying "a digest," which fits RSA/ECDSA usage; whether it performs PureEdDSA over a raw message is not documented. All three points need an on-device probe before anyone relies on this path. | **Pure BrightScript (primary plan).** RFC 8032 verification: SHA-512 via native `roEVPDigest` (#2), plus Edwards25519 point arithmetic in the same radix-2^26 limb style as #4 — point decompression (one field inversion + square root mod p), and the cofactorless check `[S]B = R + [H(R‖A‖M)]A` via a double-scalar multiplication (Shamir's trick). This is the largest and most error-prone of the three hand-written pieces; it is also the one with the best available test vectors (§4). The RSG 2.0 `subtle.verify` route is a possible future accelerator on OS 16+, behind a runtime capability probe, never a requirement. |
| 7 | **Secure random bytes** — the 32-byte ephemeral X25519 private key (step 2) | **No documented CSPRNG in classic BrightScript.** The only documented generator is `Rnd()` — a *pseudo*-random number generator whose "seed number" is generated internally and not accessible; nothing in Roku's docs claims cryptographic security for it. The RSG 2.0 runtime does expose a real one — `crypto.getRandomBytes(length)` / `getRandomValues`, "cryptographically secure random bytes" — but under the same OS 16.0+ / beta / unpublishable constraints as #6. Sources: *Crypto* (RSG runtime) — https://developer.roku.com/dev/docs/rsg-sdk-crypto ; *Runtime* index (getRandomBytes) — https://developer.roku.com/dev/docs/rsg-sdk-runtime ; BrightScript `Rnd` semantics per the BrightScript reference (built-in functions). | **Gap — see §5.** No pure-BrightScript code can manufacture entropy. Mitigations (hashing `Rnd()` output together with high-resolution timers, device-unique values, network/user-input timing via SHA-256) produce a key whose unpredictability **cannot be verified** and is not equivalent to a CSPRNG. This needs Boulder's explicit call, or a platform decision (wait for / target RSG 2.0), before pairing ships. |
| 8 | AES-GCM / device-bound encryption (considered and rejected as substitutes) | `roEVPCipher` gained `aes-gcm-128` in Roku OS 15.2 (with `setTag`/`getTag`), and `roDeviceCrypto` encrypts/decrypts with a per-app/device/model key. Sources: *roEVPCipher* (above); *Release notes* — https://developer.roku.com/dev/docs/release-notes ; *roDeviceCrypto* — https://developer.roku.com/dev/docs/rodevicecrypto | Not usable here. HPKE's AEAD is negotiated by suite ID in the protocol (`0x0003` ChaCha20-Poly1305); the server seals with it, so the client must open with it. `roDeviceCrypto` is for local storage encryption, not a general AEAD with caller-supplied key/nonce. Neither changes row #5. (DeviceCrypto *is* a reasonable future option for encrypting the stored device token at rest — outside this spike's scope.) |

---

## 3. Feasibility verdict, per primitive

| Primitive | Verdict |
|---|---|
| SHA-256 (`code_hash`, `lookup_id`) | ✅ **Feasible, native.** `roEVPDigest` — an afternoon's plumbing (hex-string return quirk). No risk. |
| SHA-512 (inside Ed25519) | ✅ **Feasible, native.** Same component. |
| HMAC-SHA256 / HKDF-SHA256 (all of HPKE's KDF layer) | ✅ **Feasible, native + trivial glue.** `roHMAC` does the heavy lifting; labeled extract/expand is a loop around it, copied structurally from the Android code. Low risk. |
| X25519 (keypair + agreement) | ✅ **Feasible, pure BrightScript.** Well-understood algorithm, one scalar multiplication design reused three times (pubkey derivation is the same ladder). Radix-2^26 limbs fit `LongInteger` with headroom. Main risks are implementation bugs (limb carry/reduction, low-order rejection) — both fully covered by vectors in §4. Performance: 255 ladder steps × ~10 field multiplications of 10 limbs ≈ a few hundred thousand LongInteger ops — expected to land in the sub-second-to-few-seconds range on low-end Roku hardware; acceptable for a one-time pairing, but **must be benchmarked on the weakest target device** before committing to it (BrightScript is interpreted; treat any estimate as unproven until measured). |
| ChaCha20-Poly1305 (HPKE AEAD open) | ✅ **Feasible, pure BrightScript.** Small, self-contained, tiny workload (~1.4 KB). The signed-32-bit-integer workaround (LongInteger adds + masking, shift-built rotates) is the fiddly part; RFC 8439 vectors catch every mistake class it can make. Low risk. |
| Ed25519 verify | ⚠️ **Feasible, pure BrightScript — the biggest piece.** Needs SHA-512 (native), field arithmetic shared with X25519, point decompression, and a double-scalar multiplication. Roughly 2–3× the work of X25519 and the easiest place to ship a subtle bug (canonical `S` check, small-order handling, cofactored vs cofactorless equation — the port must match BouncyCastle's `Ed25519Signer.verifySignature` semantics, which is what the server ecosystem and the Android client use). Feasible, but it is the long pole: budget accordingly and gate it on the §4 vectors, including negative cases. The documented native alternative (RSG 2.0 SubtleCrypto) is **not available to a publishable channel today** (OS 16.0+, beta, sideload-only) and its arbitrary-key plumbing is undocumented — probe it, don't plan on it. |
| Ephemeral key entropy | ❌ **Not feasible to full security parity in classic BrightScript.** No documented CSPRNG; `Rnd()` is a PRNG with an inaccessible internal seed and no cryptographic guarantee. Everything else in this report can be made byte-for-byte conformant; the ephemeral key's unpredictability cannot be proven from anything Roku documents for classic BrightScript. See §5 — this is a decision, not a coding task. |

**Overall verdict: the Connect pairing protocol can be ported to Roku.** No primitive is
mathematically out of reach, the two hardest pieces share one limb-arithmetic core, and
the workload is one small message per pairing. The port should be planned as:
native SHA-256/SHA-512/HMAC + a pure-BrightScript Curve25519/Ed25519/ChaCha20-Poly1305
library, validated against the existing conformance vectors — with the entropy question
in §5 answered first, because it determines whether the channel targets classic
BrightScript at all.

---

## 4. Test plan (built on the existing conformance vectors)

The harness should mirror the Android `ConformanceVectorsTest.kt`: load
`spec/conformance-vectors.json` (ship a copy in the Roku repo's test fixtures, sourced
from `soulsync-mobile-app/spec/`), run each stage in dependency order, and require
**byte-for-byte equality on positives and rejection on every negative**. Run in a Task
node / debug channel build that prints per-stage PASS/FAIL to the BrightScript console.
No stage may be skipped: later stages passing while an early stage fails is impossible
by construction, which is what makes the staging useful for debugging limb arithmetic.

**Stage 0 — codecs and hashes (native plumbing).**
- `code` vector: parse `K7M9P2X4Q8RTW3ZA`, assert `code_hash` =
  `f6bae887…b610586`. Also PairingCode negatives from `PairingCodeTest`: reject
  `I`/`L`/`O`/`U`, reject wrong length.
- `identity` vector: SHA-256 of `public_key_hex` bytes = `lookup_id`
  (`ee767f6e…c5234bd`); fingerprint = first 12 chars; base64url of the pubkey =
  `public_key_b64url` (exercises the hand-rolled base64url codec both ways).
- SHA-512 sanity: empty-string and `abc` digests against FIPS 180-4 known answers
  (needed before trusting `roEVPDigest` inside Ed25519).

**Stage 1 — HMAC/HKDF glue (native `roHMAC`).**
- RFC 4231 HMAC-SHA256 test cases 1–3 (known answers; not in the conformance file —
  add them as fixtures) to prove the `roHMAC` wrapper before HPKE depends on it.
- HPKE labeled extract/expand is then proven transitively by Stage 3.

**Stage 2 — X25519 (pure BrightScript).**
- RFC 7748 §5.2 vectors (single ladder iterations + the 1,000-iteration value) and
  the §6.1 Diffie–Hellman example (add as fixtures).
- From the conformance file: `EphemeralX25519KeyPair.fromPrivateKey` equivalents —
  `sealed_answer.app_private_hex` → `app_public_hex`, and in `hpke_rfc9180_a21`,
  `sk_rm_hex` → implied recipient pubkey, `sk_em_hex` → `enc_hex`.
- Negatives: all-zero DH output (low-order `enc`, e.g. u = 0 and the RFC 7748
  small-order list) must make the agreement fail, matching the Android open() behavior.

**Stage 3 — ChaCha20-Poly1305 + full HPKE open.**
- RFC 8439 AEAD test vector (§A.5) for the AEAD in isolation (add as fixture), plus
  the Poly1305 one-time-auth vector (§2.5.2).
- `hpke_rfc9180_a21` (RFC 9180 Appendix A.2.1, the suite Connect uses): open
  `enc_hex ‖ ciphertext_hex` with `sk_rm_hex`, `info_hex`, AAD `Count-0` → plaintext
  `Beauty is truth, truth beauty`, byte-for-byte. (Sealing is not needed by the client;
  the Android test's seal half is optional — implement `open` only, but note the A.2.1
  vector's non-empty AAD also covers the AAD path that production leaves empty.)
- Negative: same vector with AAD `Count-1` must fail (Poly1305 tag mismatch), exactly
  as the Android test asserts.

**Stage 4 — Ed25519 verify (pure BrightScript).**
- RFC 8032 §7.1 test vectors 1–3 (add as fixtures), including the empty-message case.
- Real-path positive: the signature inside the Stage 5 sealed answer (verified there).
- Negatives: bit-flipped signature, bit-flipped message, wrong public key, `S ≥ L`
  (non-canonical S), and a small-order `A` — all must return false, never throw.
  Mirror `RendezvousAnswerVerifierTest`'s "rejects invalid Ed25519 signature" case.

**Stage 5 — full Option B pipeline (`sealed_answer` vector, end-to-end).**
- Build `info` from `code_hash` and assert it equals `hpke_info_hex` byte-for-byte.
- Open `sealed_hex` with `app_private_hex`; canonicalize the payload JSON; verify the
  Ed25519 signature; assert the decoded payload equals `expected_payload` field by
  field (lookup_id, fingerprint, cert_fingerprint, all three addresses in order).
- Negatives, mirroring the Android tests exactly: (a) wrong requested `code_hash`
  (all-zero) → reject; (b) last ciphertext byte XOR `0x80` → reject; (c) cross-server
  replay (payload `lookup_id` ≠ SHA-256 of `server_pubkey`) → reject; (d) cross-code
  replay (payload `code_hash` ≠ requested) → reject.

**Stage 6 — DNS labels (non-crypto, cheap, do it anyway).**
- `dns_labels` vector: all IPv4/IPv6 encodings, and all 8 `malformed_labels` rejected.

**Stage 7 — on-device gates (not vectors, but release blockers for the spike's claims).**
- **Timing benchmark** on the weakest supported Roku device: time Stage 5 end-to-end
  (X25519 + Ed25519 verify dominate). Pairing is one-shot and user-initiated, so a few
  seconds is acceptable; if it lands in the tens of seconds, optimize the limb code
  (e.g. precomputed multiples for the fixed-base half of Ed25519) before shipping.
- **RSG 2.0 probe (optional, OS 16 device only):** attempt `subtle.verify` with an
  Ed25519 key constructed from raw bytes for the Stage 4 vectors. Record whether key
  construction from runtime bytes works at all. Result informs a future accelerator
  only; the pure-BrightScript path ships regardless.
- **Entropy decision record:** whichever §5 option Boulder picks, write it into the
  repo README with its rationale — this must not be an invisible default.

---

## 5. Hard blockers, stated plainly

1. **There is no hard blocker for the HPKE/Ed25519 mathematics.** Every required
   primitive is either native (SHA-256, SHA-512, HMAC-SHA256) or implementable in pure
   BrightScript with test vectors strong enough to prove correctness (X25519,
   ChaCha20-Poly1305, Ed25519 verify). Anyone who says "Roku can't do HPKE" is wrong.

2. **The one real blocker-shaped problem is ephemeral-key entropy on classic
   BrightScript.** Pairing's security rests on the app generating an unpredictable
   32-byte X25519 private key. Classic BrightScript documents no CSPRNG — only `Rnd()`,
   a pseudo-random generator with an internally managed, inaccessible seed and no
   stated cryptographic guarantee. The only documented CSPRNG (`crypto.getRandomBytes`)
   and the only documented native Ed25519 verifier both live in the **RSG 2.0 SDK,
   which requires Roku OS 16.0+, is in beta, and cannot be published to the Channel
   Store yet**. So today the options are exactly:
   - **(a)** Ship classic BrightScript with the pure-BrightScript crypto in this report
     and an entropy-gathering key generator (SHA-256 over `Rnd()` output, high-resolution
     timers, device-unique identifiers, and any available timing jitter), **knowing and
     documenting that its unpredictability is unverifiable** and weaker than every other
     Connect client's. Note the blast radius is limited — a predicted ephemeral key
     compromises that pairing's sealed answer (server addresses + cert fingerprint),
     not the pairing code itself or the post-pairing device token — but it is a real
     weakening of the protocol's Option B privacy guarantee (the relay is supposed to
     learn nothing; a predictable reply key erodes exactly that).
   - **(b)** Hold the Roku channel's pairing for RSG 2.0 general availability
     (Roku's own timeline points at 2027 for store publishing), getting native
     `getRandomBytes` and possibly native Ed25519 verify — at the cost of shipping
     nothing publishable until then, on a beta SDK whose crypto key plumbing is still
     undocumented (§2, row 6).
   - **(c)** Change the protocol server-side for Roku (e.g. a different reply-key
     arrangement) — **not recommended and not costed here**: it breaks the "same spec,
     same vectors, every client" property that DESIGN-CONNECT v0 is built on.
   This is Boulder's call. The spike's recommendation is (a) only with the limitation
   written into the repo README and the pairing UI's security claims adjusted to match,
   or (b) if the sealed answer's confidentiality against a motivated attacker is
   treated as non-negotiable.

3. **Not blockers, but named so they don't become surprises:** BrightScript's signed
   32-bit `Integer` makes ChaCha/Poly1305/Curve25519 code easy to get subtly wrong
   (mitigated by LongInteger limb designs + §4 vectors); pure-BrightScript Ed25519 is
   the largest single work item; and nothing in this spike covers the *rest* of the
   Roku port's crypto-adjacent needs — TLS certificate pinning against the payload's
   `cert_fingerprint` via `roUrlTransfer` (`SetCertificatesFile` pins a CA file, which
   is not the same as leaf-fingerprint pinning) is a **separate spike** and may have
   its own gaps.

---

## 6. Sources

Protocol (local):
- `~/workspace/soulsync-mobile-app/spec/README.md` — DESIGN-CONNECT v0 spec & Option B pipeline
- `~/workspace/soulsync-mobile-app/spec/conformance-vectors.json` — conformance vectors
- `~/workspace/soulsync-mobile-app/android/core/connect/src/main/kotlin/net/ssync/connect/` — `RawRfc9180Hpke.kt`, `RendezvousAnswerVerifier.kt`, `RendezvousClient.kt`, `PairingCode.kt`, `CryptoUtils.kt`; tests in the matching `src/test/` tree (`ConformanceVectorsTest.kt`, `RendezvousAnswerVerifierTest.kt`)

Roku developer documentation (checked Dec 10, 2026):
- roEVPCipher (supported cipher list) — https://developer.roku.com/dev/docs/roevpcipher
- roEVPDigest (supported digest list) — https://developer.roku.com/dev/docs/roevpdigest
- ifEVPDigest (Setup/Process/Update/Final semantics, hex-string return) — https://developer.roku.com/dev/docs/ifevpdigest
- ifHMAC (archived SDK doc; Setup/Process semantics) — https://sdkdocs-archive.roku.com/ifHMAC_1611326.html
- RSG 2.0 SubtleCrypto (supported operations; everything else rejects) — https://developer.roku.com/dev/docs/rsg-sdk-subtle
- createSubtleCrypto — https://developer.roku.com/dev/docs/rsg-sdk-createsubtlecrypto
- RSG runtime types (CryptoKey/RokuKeyHandle "no key generation or import", DSA host functions) — https://developer.roku.com/dev/docs/rsg-sdk-runtime-types
- RSG runtime Crypto (getRandomBytes / getRandomValues / subtle) — https://developer.roku.com/dev/docs/rsg-sdk-crypto
- RSG 2.0 Getting started (OS 16.0+ requirement; SDK apps cannot yet be published) — https://developer.roku.com/dev/docs/rsg-sdk-standing-docs-getting-started
- BrightScript types (Integer 32-bit signed, LongInteger 64-bit signed) — https://developer.roku.com/dev/docs/expressions-variables-types
- roDeviceCrypto — https://developer.roku.com/dev/docs/rodevicecrypto
- Roku OS release notes (roEVPCipher AES-GCM in 15.2) — https://developer.roku.com/dev/docs/release-notes

Standards the pure-BrightScript pieces must follow: RFC 9180 (HPKE), RFC 7748 (X25519),
RFC 8439 (ChaCha20-Poly1305), RFC 8032 (Ed25519), RFC 5869 (HKDF), RFC 4231 (HMAC vectors).

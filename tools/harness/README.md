# SoulSync Roku — desktop BrightScript test harness

Run the Roku port's BrightScript (starting with the SoulSync Connect crypto)
on a desktop, against the shared conformance vectors, with no Roku device.

**Status: working.** Interpreter: [`brs`](https://github.com/sjbarag/brs)
0.45.0 (the sjbarag off-Roku BrightScript interpreter) on Node v24.22.1 /
npm 10.9.4, plus BrightScript shims for the Roku crypto components `brs`
doesn't implement.

## Layout

```
harness/
  run.sh               the runner (use this, not the brs CLI directly)
  package.json         depends on brs ^0.45.0; `npm test` = shim proof
  .pkgroot/manifest    clean package root handed to brs (see "Gotchas")
  shims/
    ByteArray.brs      roByteArray substitute (factory: NewRoByteArray())
    Sha256.brs         pure-BrightScript SHA-256 (harness only - see below)
    Sha512.brs         pure-BrightScript SHA-512 (harness only - see below)
    EvpDigest.brs      roEVPDigest substitute (factory: NewRoEVPDigest())
    Hmac.brs           roHMAC substitute (factory: NewRoHMAC())
  samples/
    hello.brs          smoke test, no shims needed
    shim_proof.brs     26 checks proving the shims return real values
```

## Install

Already done in this directory (`node_modules/` is present). To redo it:

```bash
cd ~/workspace/soulsync-roku-work/harness
npm install        # installs brs 0.45.0 from package.json / package-lock.json
```

## Run commands

```bash
cd ~/workspace/soulsync-roku-work/harness

./run.sh --no-shims samples/hello.brs     # plain BrightScript smoke test
./run.sh samples/shim_proof.brs           # shim proof (shims auto-included)
npm test                                  # same as the shim proof

# A future conformance-vector test, once tests/ exists in the channel repo:
./run.sh ~/workspace/soulsync-roku/tests/test_hpke.brs

# Channel source files can be mixed in; all files share one scope and the
# entry file must define main():
./run.sh ~/workspace/soulsync-roku/source/connect/Hpke.brs ~/workspace/soulsync-roku/tests/test_hpke.brs

# If a test needs pkg:/ to resolve against the real channel root:
BRS_ROOT=~/workspace/soulsync-roku ./run.sh <file.brs>
```

`run.sh` passes every file to `brs` in one execution; print output lands on
stdout, parse/runtime errors on stderr with a non-zero exit code.

## Proof it works (actual output, Dec 10, 2026)

`./run.sh --no-shims samples/hello.brs` → exit 0:

```
hello from BrightScript on desktop
1 + 2 = 3
destinations: movies, tv, music, guide
server: soulsync port 8008
local year is 4 digits: true
regex matches a sha256 hex string: true
```

`./run.sh samples/shim_proof.brs` → exit 0, all 26 checks pass, including
the FIPS 180-4 SHA-256 and SHA-512 examples and RFC 4231 HMAC cases 1–2:

```
PASS bytearray FromHexString ok
PASS bytearray Count
PASS bytearray GetEntry(0)
PASS bytearray GetEntry(3)
PASS bytearray ToHexString roundtrip
PASS bytearray Push + hex
PASS bytearray Pop
PASS bytearray SetEntry auto-extends
PASS bytearray ascii roundtrip
PASS bytearray base64 encode
PASS bytearray FromBase64String ok
PASS bytearray base64 decode
PASS bytearray bad hex rejected
PASS sha256 empty
PASS sha256 abc
PASS sha256 56-byte (2 blocks)
PASS sha512 empty
PASS sha512 abc
PASS sha512 112-byte (2 blocks)
PASS digest SetAlgorithm sha256
PASS digest SetAlgorithm md5 rejected
PASS digest Final = sha256(abc)
PASS digest SetAlgorithm sha512
PASS digest Final = sha512(abc) via 2 Updates
PASS hmac RFC4231 case 1
PASS hmac RFC4231 case 2

SHIM PROOF: ALL CHECKS PASSED
```

## What brs supports vs what needs shims

Probed with `CreateObject(...)` under brs 0.45.0 (Dec 10, 2026):

**Native in brs** (no shim needed): roArray, roAssociativeArray, roString,
roInt, roLongInteger, roFloat, roDouble, roBoolean, roDateTime, roTimespan,
roDeviceInfo, roAppInfo, roXMLElement, roRegex (constructor needs its args),
partial SceneGraph nodes (Scene, Group, Label, Poster, ContentNode, …),
and the stdlib functions the API code needs — `ParseJSON` / `FormatJSON`
verified working, which is what the conformance-vector loader will use.

**Missing in brs — shimmed in `shims/`** (all return `invalid` natively):

| Roku component | Harness substitute | Fidelity |
|---|---|---|
| `roByteArray` | `NewRoByteArray()` in `ByteArray.brs` — AA of function fields over an roArray of ints; Count/Push/Pop/Shift/Unshift/GetEntry/SetEntry (auto-extends)/Delete/Clear/IsEmpty + hex, ASCII and Base64 codecs | Full for the crypto subset; no ifEnum, no GetSignedByte |
| `roEVPDigest` | `NewRoEVPDigest()` in `EvpDigest.brs` — same SetAlgorithm/Init/Update/Final call pattern, `"sha256"` and `"sha512"` | Real values, via `Sha256.brs` / `Sha512.brs`; `Final()` returns a byte-array shim for both |
| `roHMAC` | `NewRoHMAC()` in `Hmac.brs` — same SetAlgorithm/SetKey/Init/Update/Final pattern, `"sha256"` only | Real HMAC (RFC 2104), passes RFC 4231 cases 1–2 |
| SHA-256 itself | `Sha256.brs` — pure BrightScript FIPS 180-4 (`Sha256Bytes(roArrayOfInts)`, `Sha256Hex(...)`) | Real values; harness-only, on device roEVPDigest does this natively |
| SHA-512 itself | `Sha512.brs` — pure BrightScript FIPS 180-4 (`Sha512Bytes(roArrayOfInts)`, `Sha512Hex(...)`) | Real values; harness-only, on device roEVPDigest does this natively |

Because the digest/HMAC shims compute real values, HKDF (RFC 5869) and the
HPKE open path built on top of them can be validated end to end on desktop
against `spec/conformance-vectors.json`, and the Ed25519 verifier's
SHA-512 (`source/connect/ed25519.brs`, via `NewRoEVPDigest()` with
`SetAlgorithm("sha512")`) runs for real — see the Ed25519 suite:
`./run.sh ~/workspace/soulsync-roku/source/connect/codecs.brs ~/workspace/soulsync-roku/source/connect/x25519.brs ~/workspace/soulsync-roku/source/connect/ed25519.brs ~/workspace/soulsync-roku/tests/test_ed25519.brs`
(slow under the interpreter — minutes, dominated by the field arithmetic).

**Missing in brs — not shimmed** (not needed for crypto tests; shim later
if screen/network tests ever run here): `roEVPCipher`, `roUrlTransfer`,
`roRegistrySection`, `roMessagePort`, `roSGScreen`, `roList`, and the A/V
objects (`roAudioPlayer`, `roVideoPlayer`, `roCompositor`, `roImageCanvas`).
Stdlib gap found: `StrSubstitute` does not exist in brs 0.45.0 (runtime
error if called).

### How test code should use the shims

On device the crypto code will call `CreateObject("roByteArray")` etc. In
the harness those return `invalid`, so desktop tests obtain the objects
from the shim factories instead (`NewRoByteArray()`, `NewRoEVPDigest()`,
`NewRoHMAC()`), which mirror the components' method names and call order.
The clean way to keep one source for both worlds is for the Connect code
to take its byte arrays / digest / HMAC objects as parameters (or behind a
tiny factory of its own) rather than calling `CreateObject` deep inside
the math — then the same `.brs` files run in both places. The shims are
auto-included by `run.sh` (skip with `--no-shims`).

## Gotchas found while building this (all verified live)

1. **Never run the `brs` CLI with its default root in a directory that
   contains `node_modules`.** brs scans its root for SceneGraph XML;
   pointing it at this harness dir crashes every run with
   `Cannot read properties of undefined (reading 'toLowerCase')`, even for
   `print "hi"`. `run.sh` always passes `-r` with a clean root
   (`.pkgroot/`), which fixes it.
2. **BrightScript has no `xor` operator and no shift operators** (true on
   Roku too). In 32-bit word math: `xor(a,b) = (a or b) - (a and b)`,
   `not(a) = 4294967295 - a`, `shr(a,n) = a \ 2^n`,
   `rotr(a,n) = shr + (a mod 2^n) * 2^(32-n)`. All in `Sha256.brs`.
3. **Use `\` (integer division), never `/`, on LongInteger.** In brs, `/`
   on a LongInteger goes through float and silently loses low bits:
   `305419896& / 16` → `19088740` (wrong), `305419896& \ 16` → `19088743`
   (right). Multiplication and `mod` on LongInteger are exact.
4. **LongInteger literals take a trailing `&`** (`4294967295&`), but don't
   put the `&` suffix on *variable names* in bitwise expressions —
   `a& and b&` is a parse error in brs; plain names holding LongInteger
   values work. Hex literals (`&h…`) are signed 32-bit, so the SHA-256
   constants in `Sha256.brs` are written as decimal LongIntegers.
5. **`CreateObject("roRegex")` with no args crashes brs** (`Cannot read
   properties of undefined (reading 'length')`). Pass pattern + flags.
6. AA "method" calls work as expected: a function stored in an
   roAssociativeArray field sees `m` bound to the AA when called as
   `obj.method()` — that's what makes the shims possible.
7. Performance: the full shim proof (7 SHA-256 compressions of 1–2 blocks
   each, plus interpreter startup) takes ~4 s wall. Fine for pairing-size
   payloads; don't bulk-hash megabytes through the pure-BrightScript
   SHA-256 in tests.
8. **`rem` is a reserved word in BrightScript** — it is the comment
   keyword, so using `rem` as a variable name silently eats the rest of
   the line (everything after it is treated as a comment) instead of
   raising an error. Name remainder variables `remdr`, `remnant`, etc.
   (Same trap family: `pos` is also reserved — brs rejects it as an
   identifier at parse time, which at least fails loudly.)

## Dead ends

- **`brs-engine` 2.7.3** (lvcabral's BrightScript Simulation Engine):
  attractive on paper — its worker bundle *does* implement `roByteArray`,
  `roEVPDigest`, `roHMAC` and `roEVPCipher` (AES modes incl. GCM; no
  ChaCha20-Poly1305) — but it is a browser/Electron engine: the npm package
  has **no CLI bin**, and `require('brs-engine')` in Node dies immediately
  with `window is not defined`. No maintained headless CLI wraps it (checked
  npm for `brs-engine-cli`, `@brs-engine/cli`, `brs-cli`, `robrs`,
  `brs-fiddle` — all 404). Revisit only if a browser-based harness is ever
  acceptable; for headless vector tests, `brs` + shims is the working path.
  (Its test install was removed to keep this directory lean.)
- **Driving brs's JS API to override `CreateObject`**: the public
  `brs.execute()` doesn't expose the interpreter, and `_brs_.mockComponent`
  only substitutes SceneGraph-style MockNodes, not arbitrary components.
  The BrightScript-level factories above are simpler and proven.
- **pip**: no BrightScript interpreter of any maturity exists on PyPI;
  not pursued once the npm route worked.

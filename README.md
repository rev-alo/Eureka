# Eureka

Invention Disclosure Protocol — timestamped prior art establishment for patent dispute resolution.

Eureka allows inventors to register a cryptographic hash of their invention disclosure document on the Stacks blockchain, creating an immutable, Bitcoin-anchored timestamp that serves as legally admissible evidence of prior art in patent litigation. The plaintext document stays off-chain; only the hash is committed on-chain, preserving confidentiality until the moment proof is required.

---

## Table of Contents

- [How It Works](#how-it-works)
- [Features](#features)
- [Contract Architecture](#contract-architecture)
  - [Constants](#constants)
  - [Data Structures](#data-structures)
  - [Read-Only Functions](#read-only-functions)
  - [Public Functions](#public-functions)
  - [Admin Functions](#admin-functions)
  - [Error Codes](#error-codes)
- [Installation](#installation)
- [Running Tests](#running-tests)
- [Deployment](#deployment)
- [Prior Art Workflow](#prior-art-workflow)
- [Fee Model](#fee-model)
- [Security Considerations](#security-considerations)

---

## How It Works

1. An inventor computes a SHA-256 (or SHA3-256) hash of their full disclosure document.
2. They call `register-disclosure` with that hash, a title, a category, and an optional memo, paying a small registration fee.
3. The contract records the Stacks block height and the Bitcoin burn block height at the time of registration, creating a dual-chain timestamp.
4. The inventor optionally seals the record and invites witnesses to attest on-chain.
5. If a patent dispute arises, the inventor reveals the plaintext document. Anyone can recompute the hash, match it against the on-chain record, and verify the timestamp predates any competing claim.

---

## Features

- **Dual-chain timestamping.** Every disclosure records both the Stacks block height and the Bitcoin burn block height, tying the timestamp to Bitcoin's proof-of-work for court-grade credibility.
- **Hash-only commitment.** The full disclosure document never touches the blockchain. Only the hash is stored, protecting trade secrets until litigation demands disclosure.
- **Witness attestation.** Up to five independent witnesses can cryptographically attest that they reviewed the disclosure. Each attestation is recorded with its own block-height timestamp and a witness-written memo.
- **Sealing.** Inventors can permanently freeze the core disclosure record. Sealed disclosures cannot be modified, adding an additional layer of evidentiary integrity.
- **Dispute filing.** Any party can file an on-chain dispute against a disclosure, referencing a competing patent number, docket ID, or URL. This creates a permanent record of the challenge.
- **Inventor index.** Each inventor's full portfolio of disclosures is indexed on-chain for easy retrieval.
- **Fee incentives.** A registration fee funds a pool that automatically rewards witnesses, encouraging timely third-party attestation.
- **Emergency pause.** The contract owner can halt all state-changing operations without destroying data.

---

## Contract Architecture

### Constants

| Name | Value | Description |
|---|---|---|
| `REGISTRATION-FEE` | 500,000 micro-STX | Fee paid by inventor at registration (0.5 STX) |
| `WITNESS-REWARD` | 100,000 micro-STX | Reward paid to each witness from the fee pool (0.1 STX) |
| `MAX-WITNESSES` | 5 | Maximum number of witnesses per disclosure |
| `MAX-TITLE-LEN` | 128 | Maximum character length for a disclosure title |
| `MAX-CATEGORY-LEN` | 64 | Maximum character length for a category string |
| `MAX-MEMO-LEN` | 256 | Maximum character length for memo and claim-reference fields |

### Data Structures

**`disclosures`** — The primary record, keyed by the 32-byte disclosure hash.

| Field | Type | Description |
|---|---|---|
| `inventor` | principal | Address of the registering inventor |
| `title` | string-ascii 128 | Human-readable title of the invention |
| `category` | string-ascii 64 | Technology category |
| `block-height` | uint | Stacks block height at registration |
| `burn-block` | uint | Bitcoin burn block height at registration |
| `timestamp-hint` | uint | Unix timestamp provided by the inventor (advisory only) |
| `witness-count` | uint | Number of witnesses who have attested |
| `sealed` | bool | Whether the record has been permanently frozen |
| `seal-block` | uint | Stacks block height at which the record was sealed |
| `memo` | string-ascii 256 | Optional public description |

**`witnesses`** — Attestation records, keyed by `(disclosure-hash, witness principal)`.

| Field | Type | Description |
|---|---|---|
| `attested-at-block` | uint | Stacks block height of the attestation |
| `attested-at-burn` | uint | Bitcoin burn block height of the attestation |
| `witness-memo` | string-ascii 256 | Statement written by the witness |

**`disclosure-witnesses`** — Ordered index mapping `(disclosure-hash, index)` to a witness principal, enabling iteration over witnesses without knowing their addresses in advance.

**`inventor-disclosures`** — Index mapping `(inventor, index)` to a disclosure hash, enabling enumeration of all disclosures by a given inventor.

**`inventor-disclosure-count`** — Per-inventor count of registered disclosures.

**`disputes`** — Dispute records keyed by `(disclosure-hash, disputant principal)`.

| Field | Type | Description |
|---|---|---|
| `filed-at-block` | uint | Stacks block height when the dispute was filed |
| `claim-reference` | string-ascii 256 | Patent number, docket ID, URL, or other competing claim reference |

---

### Read-Only Functions

#### `get-disclosure`

```clarity
(get-disclosure (disclosure-hash (buff 32)))
```

Returns the full disclosure record for a given hash, or `none` if it does not exist.

---

#### `disclosure-exists`

```clarity
(disclosure-exists (disclosure-hash (buff 32)))
```

Returns `true` if a disclosure has been registered for the given hash. Useful for quick prior art searches without retrieving the full record.

---

#### `get-registration-block`

```clarity
(get-registration-block (disclosure-hash (buff 32)))
```

Returns `(some block-height)` of the Stacks block at which the disclosure was registered, or `none`.

---

#### `get-burn-block-anchor`

```clarity
(get-burn-block-anchor (disclosure-hash (buff 32)))
```

Returns `(some burn-block-height)` of the Bitcoin burn block at registration. This is the primary timestamp anchor for court proceedings.

---

#### `get-witness-attestation`

```clarity
(get-witness-attestation (disclosure-hash (buff 32)) (witness principal))
```

Returns the full attestation record for a specific witness on a specific disclosure, or `none`.

---

#### `get-witness-at-index`

```clarity
(get-witness-at-index (disclosure-hash (buff 32)) (index uint))
```

Returns the witness principal stored at position `index` in the ordered witness list for a disclosure. Index is zero-based.

---

#### `has-witnessed`

```clarity
(has-witnessed (disclosure-hash (buff 32)) (witness principal))
```

Returns `true` if the given principal has already attested to the disclosure.

---

#### `get-inventor-disclosure-at`

```clarity
(get-inventor-disclosure-at (inventor principal) (index uint))
```

Returns the disclosure hash at position `index` in the given inventor's portfolio. Index is zero-based.

---

#### `get-inventor-disclosure-count`

```clarity
(get-inventor-disclosure-count (inventor principal))
```

Returns the total number of disclosures registered by the given inventor.

---

#### `get-total-disclosures`

```clarity
(get-total-disclosures)
```

Returns the global count of all disclosures ever registered.

---

#### `get-fee-pool`

```clarity
(get-fee-pool)
```

Returns the current balance of the witness reward pool in micro-STX.

---

#### `get-registration-fee`

```clarity
(get-registration-fee)
```

Returns the current registration fee constant in micro-STX.

---

#### `get-dispute`

```clarity
(get-dispute (disclosure-hash (buff 32)) (disputant principal))
```

Returns the dispute record filed by a specific disputant against a specific disclosure, or `none`.

---

#### `is-paused`

```clarity
(is-paused)
```

Returns `true` if the contract is currently paused.

---

### Public Functions

#### `register-disclosure`

```clarity
(register-disclosure
  (disclosure-hash    (buff 32))
  (title              (string-ascii 128))
  (category           (string-ascii 64))
  (timestamp-hint     uint)
  (memo               (string-ascii 256))
)
```

Registers a new invention disclosure. The caller must transfer exactly `REGISTRATION-FEE` (0.5 STX) to the contract as part of the call.

**Parameters**

| Parameter | Type | Description |
|---|---|---|
| `disclosure-hash` | buff 32 | SHA-256 or SHA3-256 hash of the full off-chain disclosure document |
| `title` | string-ascii 128 | Short human-readable title of the invention (1–128 characters, required) |
| `category` | string-ascii 64 | Technology category, e.g. `"biotechnology"` (1–64 characters, required) |
| `timestamp-hint` | uint | Unix timestamp in seconds provided by the inventor; advisory only, not authoritative |
| `memo` | string-ascii 256 | Optional public description or abstract (0–256 characters) |

**Returns** `(ok disclosure-hash)` on success.

**Guards**
- Contract must not be paused.
- Hash must be non-zero.
- Title and category must be non-empty and within length limits.
- Memo must be within length limit.
- The hash must not already be registered.
- Fee transfer must succeed.

---

#### `seal-disclosure`

```clarity
(seal-disclosure (disclosure-hash (buff 32)))
```

Permanently freezes the core disclosure record. Only the inventor who registered the disclosure may call this function. After sealing, the `sealed` flag is set to `true` and the `seal-block` is recorded. Witnesses may still attest to a sealed disclosure; only the core fields are frozen.

**Parameters**

| Parameter | Type | Description |
|---|---|---|
| `disclosure-hash` | buff 32 | Hash of the disclosure to seal |

**Returns** `(ok true)` on success.

**Guards**
- Contract must not be paused.
- Disclosure must exist.
- Caller must be the inventor.
- Disclosure must not already be sealed.

---

#### `attest-witness`

```clarity
(attest-witness
  (disclosure-hash (buff 32))
  (witness-memo    (string-ascii 256))
)
```

Registers the caller as a witness to a disclosure. The witness is attesting that they have personally reviewed the disclosure and can testify to when the inventor presented it to them. If the fee pool has sufficient balance, the witness automatically receives `WITNESS-REWARD` (0.1 STX).

**Parameters**

| Parameter | Type | Description |
|---|---|---|
| `disclosure-hash` | buff 32 | Hash of the disclosure being witnessed |
| `witness-memo` | string-ascii 256 | Brief statement from the witness (0–256 characters) |

**Returns** `(ok true)` on success.

**Guards**
- Contract must not be paused.
- Disclosure must exist.
- Caller must not be the inventor of the disclosure.
- Caller must not have already witnessed this disclosure.
- The disclosure must not already have `MAX-WITNESSES` (5) witnesses.
- Witness memo must be within length limit.

---

#### `file-dispute`

```clarity
(file-dispute
  (disclosure-hash (buff 32))
  (claim-reference (string-ascii 256))
)
```

Files an on-chain dispute against a registered disclosure. Any principal may call this function. The dispute record is keyed by both the disclosure hash and the disputant's address, so multiple parties may each file separate disputes against the same disclosure. This function creates a permanent, timestamped record of the challenge for use in legal proceedings.

**Parameters**

| Parameter | Type | Description |
|---|---|---|
| `disclosure-hash` | buff 32 | Hash of the disclosure being contested |
| `claim-reference` | string-ascii 256 | Reference to the competing claim (patent number, application number, URL, court docket ID, etc.) |

**Returns** `(ok true)` on success.

**Guards**
- Contract must not be paused.
- Disclosure must exist.
- Claim reference must be within length limit.

---

### Admin Functions

#### `set-paused`

```clarity
(set-paused (paused bool))
```

Pauses or unpauses the contract. When paused, all state-changing public functions revert with `ERR-PAUSED`. Read-only queries are unaffected. Only callable by `CONTRACT-OWNER`.

**Parameters**

| Parameter | Type | Description |
|---|---|---|
| `paused` | bool | `true` to pause, `false` to unpause |

**Returns** `(ok paused)` on success.

---

#### `withdraw-fees`

```clarity
(withdraw-fees (amount uint) (recipient principal))
```

Withdraws accumulated registration fees from the contract. A reserve equal to `MAX-WITNESSES * WITNESS-REWARD` (0.5 STX) is always kept in the pool to ensure pending witness rewards can be paid. Only callable by `CONTRACT-OWNER`.

**Parameters**

| Parameter | Type | Description |
|---|---|---|
| `amount` | uint | Amount in micro-STX to withdraw; must not exceed the withdrawable balance |
| `recipient` | principal | Address to receive the withdrawn funds |

**Returns** `(ok amount)` on success.

---

### Error Codes

| Constant | Code | Trigger Condition |
|---|---|---|
| `ERR-NOT-FOUND` | u100 | Disclosure hash does not exist in the registry |
| `ERR-ALREADY-REGISTERED` | u101 | Disclosure hash has already been registered |
| `ERR-UNAUTHORIZED` | u102 | Caller is not authorized for the requested operation |
| `ERR-INVALID-HASH` | u103 | Hash is the zero buffer (invalid) |
| `ERR-INVALID-TITLE` | u104 | Title is empty or exceeds 128 characters |
| `ERR-INVALID-CATEGORY` | u105 | Category is empty or exceeds 64 characters |
| `ERR-DISCLOSURE-SEALED` | u106 | Attempted to seal an already-sealed disclosure |
| `ERR-NOT-SEALED` | u107 | Operation requires the disclosure to be sealed |
| `ERR-INVALID-WITNESS` | u108 | Witness address is invalid |
| `ERR-ALREADY-WITNESSED` | u109 | Caller has already attested to this disclosure |
| `ERR-SELF-WITNESS` | u110 | Inventor attempted to witness their own disclosure |
| `ERR-MAX-WITNESSES` | u111 | Disclosure already has the maximum number of witnesses |
| `ERR-PAUSED` | u112 | Contract is currently paused |
| `ERR-FEE-REQUIRED` | u113 | Fee transfer failed or withdrawal amount is invalid |
| `ERR-INVALID-MEMO` | u114 | Memo or claim reference exceeds 256 characters |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.0 or later
- [Node.js](https://nodejs.org) v18 or later (optional, for test scripts)
- A Stacks wallet with STX for deployment (mainnet/testnet)

### Clone and Initialize

```bash
git clone https://github.com/your-org/eureka.git
cd eureka
clarinet check
```

`clarinet check` parses and type-checks all contracts in the project. A clean run with no errors confirms the contract is syntactically valid.

### Project Structure

```
eureka/
├── contracts/
│   └── eureka.clar          # Main contract
├── tests/
│   └── eureka_test.ts       # Clarinet test suite
├── Clarinet.toml            # Project configuration
└── README.md
```

---

## Running Tests

```bash
clarinet test
```

To run tests with verbose output:

```bash
clarinet test --reporter verbose
```

To open an interactive Clarinet console for manual testing:

```bash
clarinet console
```

Example console session:

```clarity
;; Register a disclosure (replace with a real sha256 hash)
(contract-call? .eureka register-disclosure
  0xabcdef1234567890abcdef1234567890abcdef1234567890abcdef1234567890
  "Quantum Resonance Amplifier"
  "telecommunications"
  u1740000000
  "Amplification via entangled phonon arrays"
)

;; Confirm it exists
(contract-call? .eureka disclosure-exists
  0xabcdef1234567890abcdef1234567890abcdef1234567890abcdef1234567890
)

;; Retrieve registration block
(contract-call? .eureka get-registration-block
  0xabcdef1234567890abcdef1234567890abcdef1234567890abcdef1234567890
)
```

---

## Deployment

### Testnet

1. Configure your testnet deployer account in `Clarinet.toml`:

```toml
[accounts.deployer]
mnemonic = "your twenty four word mnemonic phrase goes here ..."
```

2. Deploy using the Clarinet CLI:

```bash
clarinet deployments apply --testnet
```

3. Verify the deployment on the [Hiro Explorer (testnet)](https://explorer.hiro.so/?chain=testnet) by searching for your deployer address.

### Mainnet

1. Generate a deployment plan:

```bash
clarinet deployments generate --mainnet
```

2. Review the generated plan in `deployments/default.mainnet-plan.yaml`. Confirm the contract name, deployer address, and estimated cost.

3. Apply the deployment:

```bash
clarinet deployments apply --mainnet
```

4. After deployment, the `CONTRACT-OWNER` is permanently set to the deployer's `tx-sender` address. Verify on the [Hiro Explorer (mainnet)](https://explorer.hiro.so/).

### Post-Deployment Checklist

- [ ] Confirm `(contract-call? .eureka is-paused)` returns `false`.
- [ ] Confirm `(contract-call? .eureka get-registration-fee)` returns `u500000`.
- [ ] Confirm `(contract-call? .eureka get-total-disclosures)` returns `u0`.
- [ ] Register a test disclosure on testnet and verify the burn block anchor is recorded correctly.
- [ ] Document the deployed contract address for all downstream integrations.

---

## Prior Art Workflow

The following end-to-end workflow describes how Eureka is used from invention to litigation.

**Step 1 — Prepare the disclosure document.**
Write a detailed description of your invention: technical diagrams, specifications, and any enabling examples. Save it as a PDF or plaintext file. Keep multiple off-chain backups.

**Step 2 — Compute the hash.**
```bash
sha256sum invention-disclosure-v1.pdf
# Output: abcdef1234... invention-disclosure-v1.pdf
```

**Step 3 — Register on-chain.**
Call `register-disclosure` with the 32-byte hash, title, category, optional Unix timestamp, and memo. Attach 0.5 STX.

**Step 4 — Invite witnesses.**
Share the disclosure document with trusted colleagues, attorneys, or notaries. Ask each to call `attest-witness` with a memo describing when and how they reviewed the document. Up to five witnesses can attest. Each receives 0.1 STX from the fee pool.

**Step 5 — Seal the record.**
Once you are satisfied with the attestations, call `seal-disclosure` to freeze the core record. This is optional but recommended before any public announcement.

**Step 6 — Preserve evidence.**
Store the following together in a secure location:
- The original disclosure document.
- The computed hash.
- The deployed contract address.
- The Stacks transaction ID from `register-disclosure`.
- The Bitcoin burn block height returned by `get-burn-block-anchor`.

**Step 7 — Assert prior art in litigation.**
When a dispute arises, produce the plaintext document in discovery. Opposing counsel or the court can independently compute the hash, query the contract, and confirm the Bitcoin-anchored timestamp predates any competing patent filing date. Call `file-dispute` to create an on-chain record of the contested claim.

---

## Fee Model

| Event | Amount | Direction |
|---|---|---|
| Disclosure registration | 0.5 STX | Inventor -> contract fee pool |
| Witness attestation reward | 0.1 STX | Contract fee pool -> witness |
| Fee withdrawal | Variable | Contract fee pool -> owner |

The contract always retains a reserve of `MAX-WITNESSES * WITNESS-REWARD` = 0.5 STX in the fee pool to guarantee that witness rewards can be paid for in-flight disclosures. The contract owner may withdraw any balance above this reserve at any time via `withdraw-fees`.

---

## Security Considerations

**Hash collisions.** The security of a disclosure depends on the collision resistance of the chosen hash function. SHA-256 is recommended. Do not use MD5 or SHA-1.

**Document custody.** The on-chain record is only as valuable as the off-chain document. Store the original disclosure in multiple secure, dated locations (cloud storage with version history, notarized physical copies, legal counsel).

**Timestamp-hint is advisory.** The `timestamp-hint` field is supplied by the inventor and is not validated or trusted by the contract. The authoritative timestamp is always derived from `block-height` and `burn-block`. Do not rely on `timestamp-hint` in legal arguments.

**Witness independence.** Witnesses carry the most evidentiary weight when they are independent of the inventor. Colleagues within the same company are weaker witnesses than external attorneys, professors, or notaries.

**Contract owner key.** The deployer address permanently controls pause and fee-withdrawal functions. Secure this key with hardware wallet storage. Consider a multisig deployment for production use.

**Re-registration attacks.** Because the contract only stores a hash and not the document, anyone who obtains a draft hash before registration could theoretically register it first. Keep the hash confidential until the moment of registration, and register promptly after finalizing the disclosure document.
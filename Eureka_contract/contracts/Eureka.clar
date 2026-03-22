;; Eureka - Invention Disclosure Protocol
;; Timestamped prior art establishment for patent dispute resolution.
;; Inventors register a cryptographic hash of their invention disclosure,
;; creating an immutable, blockchain-anchored timestamp that can be used
;; as evidence of prior art in patent litigation.

;; ============================================================
;; CONSTANTS
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

;; Error codes
(define-constant ERR-NOT-FOUND             (err u100))
(define-constant ERR-ALREADY-REGISTERED   (err u101))
(define-constant ERR-UNAUTHORIZED         (err u102))
(define-constant ERR-INVALID-HASH         (err u103))
(define-constant ERR-INVALID-TITLE        (err u104))
(define-constant ERR-INVALID-CATEGORY     (err u105))
(define-constant ERR-DISCLOSURE-SEALED    (err u106))
(define-constant ERR-NOT-SEALED           (err u107))
(define-constant ERR-INVALID-WITNESS      (err u108))
(define-constant ERR-ALREADY-WITNESSED    (err u109))
(define-constant ERR-SELF-WITNESS         (err u110))
(define-constant ERR-MAX-WITNESSES        (err u111))
(define-constant ERR-PAUSED               (err u112))
(define-constant ERR-FEE-REQUIRED         (err u113))
(define-constant ERR-INVALID-MEMO         (err u114))

;; Limits
(define-constant MAX-WITNESSES            u5)
(define-constant MAX-TITLE-LEN            u128)
(define-constant MAX-CATEGORY-LEN        u64)
(define-constant MAX-MEMO-LEN             u256)

;; Registration fee in micro-STX (0.5 STX)
(define-constant REGISTRATION-FEE         u500000)

;; Witness incentive in micro-STX (0.1 STX) paid from fee pool
(define-constant WITNESS-REWARD           u100000)

;; ============================================================
;; DATA VARS
;; ============================================================

(define-data-var contract-paused bool false)
(define-data-var total-disclosures uint u0)
(define-data-var fee-pool uint u0)

;; ============================================================
;; DATA MAPS
;; ============================================================

;; Primary disclosure record keyed by the sha256 hash of the disclosure document.
;; The hash serves as both the unique identifier and the cryptographic proof.
(define-map disclosures
  { disclosure-hash: (buff 32) }
  {
    inventor:        principal,
    title:           (string-ascii 128),
    category:        (string-ascii 64),
    block-height:    uint,
    burn-block:      uint,
    timestamp-hint:  uint,
    witness-count:   uint,
    sealed:          bool,
    seal-block:      uint,
    memo:            (string-ascii 256)
  }
)

;; Tracks whether a specific principal has witnessed a specific disclosure.
(define-map witnesses
  { disclosure-hash: (buff 32), witness: principal }
  {
    attested-at-block: uint,
    attested-at-burn:  uint,
    witness-memo:      (string-ascii 256)
  }
)

;; Ordered list of witnesses per disclosure (up to MAX-WITNESSES).
(define-map disclosure-witnesses
  { disclosure-hash: (buff 32), index: uint }
  { witness: principal }
)

;; Allows an inventor to look up all hashes they have registered.
(define-map inventor-disclosures
  { inventor: principal, index: uint }
  { disclosure-hash: (buff 32) }
)

;; Per-inventor disclosure count.
(define-map inventor-disclosure-count
  { inventor: principal }
  { count: uint }
)

;; Dispute records: any party can flag a disclosure hash as disputed.
(define-map disputes
  { disclosure-hash: (buff 32), disputant: principal }
  {
    filed-at-block:  uint,
    claim-reference: (string-ascii 256)
  }
)

;; ============================================================
;; PRIVATE HELPERS
;; ============================================================

(define-private (is-valid-hash (h (buff 32)))
  ;; A valid hash is exactly 32 bytes (enforced by the type) and non-zero.
  (not (is-eq h 0x0000000000000000000000000000000000000000000000000000000000000000))
)

(define-private (is-valid-title (t (string-ascii 128)))
  (let ((len (len t)))
    (and (> len u0) (<= len MAX-TITLE-LEN))
  )
)

(define-private (is-valid-category (c (string-ascii 64)))
  (let ((len (len c)))
    (and (> len u0) (<= len MAX-CATEGORY-LEN))
  )
)

(define-private (is-valid-memo (m (string-ascii 256)))
  (<= (len m) MAX-MEMO-LEN)
)

(define-private (get-inventor-count (inventor principal))
  (default-to u0
    (get count (map-get? inventor-disclosure-count { inventor: inventor }))
  )
)

(define-private (increment-inventor-count (inventor principal))
  (let ((current (get-inventor-count inventor)))
    (map-set inventor-disclosure-count
      { inventor: inventor }
      { count: (+ current u1) }
    )
    (+ current u1)
  )
)

;; ============================================================
;; READ-ONLY FUNCTIONS
;; ============================================================

;; Retrieve the full disclosure record for a given hash.
(define-read-only (get-disclosure (disclosure-hash (buff 32)))
  (map-get? disclosures { disclosure-hash: disclosure-hash })
)

;; Check whether a disclosure exists (useful for prior art searches).
(define-read-only (disclosure-exists (disclosure-hash (buff 32)))
  (is-some (map-get? disclosures { disclosure-hash: disclosure-hash }))
)

;; Return the registration block height for a given hash, or none.
(define-read-only (get-registration-block (disclosure-hash (buff 32)))
  (match (map-get? disclosures { disclosure-hash: disclosure-hash })
    record (some (get block-height record))
    none
  )
)

;; Return the Bitcoin burn block height at registration, for court-grade anchoring.
(define-read-only (get-burn-block-anchor (disclosure-hash (buff 32)))
  (match (map-get? disclosures { disclosure-hash: disclosure-hash })
    record (some (get burn-block record))
    none
  )
)

;; Retrieve witness attestation details.
(define-read-only (get-witness-attestation (disclosure-hash (buff 32)) (witness principal))
  (map-get? witnesses { disclosure-hash: disclosure-hash, witness: witness })
)

;; Retrieve the Nth witness for a disclosure.
(define-read-only (get-witness-at-index (disclosure-hash (buff 32)) (index uint))
  (map-get? disclosure-witnesses { disclosure-hash: disclosure-hash, index: index })
)

;; Check if a specific principal has witnessed a disclosure.
(define-read-only (has-witnessed (disclosure-hash (buff 32)) (witness principal))
  (is-some (map-get? witnesses { disclosure-hash: disclosure-hash, witness: witness }))
)

;; Return a disclosure at a given index for a specific inventor.
(define-read-only (get-inventor-disclosure-at (inventor principal) (index uint))
  (map-get? inventor-disclosures { inventor: inventor, index: index })
)

;; Return total number of disclosures registered by an inventor.
(define-read-only (get-inventor-disclosure-count (inventor principal))
  (get-inventor-count inventor)
)

;; Return global disclosure count.
(define-read-only (get-total-disclosures)
  (var-get total-disclosures)
)

;; Return current fee pool balance.
(define-read-only (get-fee-pool)
  (var-get fee-pool)
)

;; Return the registration fee constant.
(define-read-only (get-registration-fee)
  REGISTRATION-FEE
)

;; Return dispute record for a given hash and disputant.
(define-read-only (get-dispute (disclosure-hash (buff 32)) (disputant principal))
  (map-get? disputes { disclosure-hash: disclosure-hash, disputant: disputant })
)

;; Return whether the contract is paused.
(define-read-only (is-paused)
  (var-get contract-paused)
)

;; ============================================================
;; PUBLIC FUNCTIONS
;; ============================================================

;; Register a new invention disclosure.
;;
;; Parameters:
;;   disclosure-hash  - sha256 (or sha3-256) hash of the full disclosure document.
;;                      The inventor keeps the plaintext document off-chain and
;;                      reveals it only when needed to prove prior art.
;;   title            - Short human-readable title (max 128 chars).
;;   category         - Technology category string (max 64 chars).
;;   timestamp-hint   - Unix timestamp (seconds) as a hint; NOT authoritative.
;;                      The authoritative timestamp is derived from block-height.
;;   memo             - Optional public description (max 256 chars).
;;
;; The caller must attach exactly REGISTRATION-FEE micro-STX.
(define-public (register-disclosure
    (disclosure-hash    (buff 32))
    (title              (string-ascii 128))
    (category           (string-ascii 64))
    (timestamp-hint     uint)
    (memo               (string-ascii 256))
  )
  (let (
    (caller        tx-sender)
    (current-block stacks-block-height)
    (current-burn  burn-block-height)
    (inventor-idx  (get-inventor-count caller))
  )
    ;; Guards
    (asserts! (not (var-get contract-paused))  ERR-PAUSED)
    (asserts! (is-valid-hash disclosure-hash)  ERR-INVALID-HASH)
    (asserts! (is-valid-title title)           ERR-INVALID-TITLE)
    (asserts! (is-valid-category category)     ERR-INVALID-CATEGORY)
    (asserts! (is-valid-memo memo)             ERR-INVALID-MEMO)
    (asserts! (is-none (map-get? disclosures { disclosure-hash: disclosure-hash }))
              ERR-ALREADY-REGISTERED)

    ;; Collect registration fee
    (try! (stx-transfer? REGISTRATION-FEE caller (as-contract tx-sender)))
    (var-set fee-pool (+ (var-get fee-pool) REGISTRATION-FEE))

    ;; Write the disclosure record
    (map-set disclosures
      { disclosure-hash: disclosure-hash }
      {
        inventor:        caller,
        title:           title,
        category:        category,
        block-height:    current-block,
        burn-block:      current-burn,
        timestamp-hint:  timestamp-hint,
        witness-count:   u0,
        sealed:          false,
        seal-block:      u0,
        memo:            memo
      }
    )

    ;; Index the disclosure under the inventor
    (map-set inventor-disclosures
      { inventor: caller, index: inventor-idx }
      { disclosure-hash: disclosure-hash }
    )
    (increment-inventor-count caller)

    ;; Increment global counter
    (var-set total-disclosures (+ (var-get total-disclosures) u1))

    (ok disclosure-hash)
  )
)

;; Seal a disclosure to prevent any further modification.
;; Only the inventor can seal their own disclosure.
;; Once sealed, witnesses can still attest but the core record is frozen.
(define-public (seal-disclosure (disclosure-hash (buff 32)))
  (let (
    (caller tx-sender)
    (record (unwrap! (map-get? disclosures { disclosure-hash: disclosure-hash }) ERR-NOT-FOUND))
  )
    (asserts! (not (var-get contract-paused)) ERR-PAUSED)
    (asserts! (is-eq caller (get inventor record)) ERR-UNAUTHORIZED)
    (asserts! (not (get sealed record))            ERR-DISCLOSURE-SEALED)

    (map-set disclosures
      { disclosure-hash: disclosure-hash }
      (merge record {
        sealed:     true,
        seal-block: stacks-block-height
      })
    )
    (ok true)
  )
)

;; Attest as a witness to a disclosure.
;; Witnesses independently confirm they have reviewed the disclosure and
;; can testify that the inventor presented it to them before a given date.
;; Witnesses receive a small reward from the fee pool.
;;
;; Parameters:
;;   disclosure-hash - hash of the disclosure being witnessed.
;;   witness-memo    - brief statement from the witness (max 256 chars).
(define-public (attest-witness
    (disclosure-hash (buff 32))
    (witness-memo    (string-ascii 256))
  )
  (let (
    (caller        tx-sender)
    (current-block stacks-block-height)
    (current-burn  burn-block-height)
    (record        (unwrap! (map-get? disclosures { disclosure-hash: disclosure-hash }) ERR-NOT-FOUND))
    (witness-count (get witness-count record))
  )
    (asserts! (not (var-get contract-paused))            ERR-PAUSED)
    (asserts! (is-valid-memo witness-memo)               ERR-INVALID-MEMO)
    ;; Witnesses cannot be the inventor themselves
    (asserts! (not (is-eq caller (get inventor record))) ERR-SELF-WITNESS)
    ;; Cannot witness twice
    (asserts! (is-none (map-get? witnesses { disclosure-hash: disclosure-hash, witness: caller }))
              ERR-ALREADY-WITNESSED)
    ;; Cap total witnesses
    (asserts! (< witness-count MAX-WITNESSES)            ERR-MAX-WITNESSES)

    ;; Record the attestation
    (map-set witnesses
      { disclosure-hash: disclosure-hash, witness: caller }
      {
        attested-at-block: current-block,
        attested-at-burn:  current-burn,
        witness-memo:      witness-memo
      }
    )

    ;; Add to ordered witness list
    (map-set disclosure-witnesses
      { disclosure-hash: disclosure-hash, index: witness-count }
      { witness: caller }
    )

    ;; Update witness count on the disclosure
    (map-set disclosures
      { disclosure-hash: disclosure-hash }
      (merge record { witness-count: (+ witness-count u1) })
    )

    ;; Pay witness reward if the fee pool has sufficient balance
    (let ((pool (var-get fee-pool)))
      (if (>= pool WITNESS-REWARD)
        (begin
          (try! (as-contract (stx-transfer? WITNESS-REWARD tx-sender caller)))
          (var-set fee-pool (- pool WITNESS-REWARD))
        )
        true
      )
    )

    (ok true)
  )
)

;; File a dispute against a disclosure.
;; Any party can file a dispute, citing a competing patent or prior art claim.
;; This creates an on-chain record of the challenge for court reference.
;;
;; Parameters:
;;   disclosure-hash - hash of the contested disclosure.
;;   claim-reference - reference string (patent number, URL, docket ID, etc.).
(define-public (file-dispute
    (disclosure-hash (buff 32))
    (claim-reference (string-ascii 256))
  )
  (let (
    (caller tx-sender)
  )
    (asserts! (not (var-get contract-paused))    ERR-PAUSED)
    (asserts! (disclosure-exists disclosure-hash) ERR-NOT-FOUND)
    (asserts! (is-valid-memo claim-reference)    ERR-INVALID-MEMO)

    (map-set disputes
      { disclosure-hash: disclosure-hash, disputant: caller }
      {
        filed-at-block:  stacks-block-height,
        claim-reference: claim-reference
      }
    )
    (ok true)
  )
)

;; ============================================================
;; ADMIN FUNCTIONS
;; ============================================================

;; Pause or unpause the contract (owner only).
(define-public (set-paused (paused bool))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (var-set contract-paused paused)
    (ok paused)
  )
)

;; Withdraw accumulated fees that exceed the witness reward reserve.
;; Leaves enough in the pool to cover MAX-WITNESSES rewards as a buffer.
(define-public (withdraw-fees (amount uint) (recipient principal))
  (let (
    (pool         (var-get fee-pool))
    (reserve      (* MAX-WITNESSES WITNESS-REWARD))
    (withdrawable (if (> pool reserve) (- pool reserve) u0))
  )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
    (asserts! (<= amount withdrawable)         ERR-FEE-REQUIRED)
    (asserts! (> amount u0)                    ERR-FEE-REQUIRED)

    (try! (as-contract (stx-transfer? amount tx-sender recipient)))
    (var-set fee-pool (- pool amount))
    (ok amount)
  )
)

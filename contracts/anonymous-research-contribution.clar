;; Anonymous Research Contribution Contract
;; Enables privacy-preserving medical research while rewarding data contributors

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-unauthorized (err u202))
(define-constant err-invalid-input (err u203))
(define-constant err-already-exists (err u204))
(define-constant err-insufficient-funds (err u205))
(define-constant err-study-inactive (err u206))

;; Token reward per contribution (in microSTX)
(define-constant base-reward-amount u1000000)

;; Data structures
(define-map research-studies
  { study-id: uint }
  {
    name: (string-ascii 100),
    description: (string-ascii 300),
    researcher: principal,
    active: bool,
    created-at: uint,
    end-date: uint,
    total-contributions: uint,
    reward-per-contribution: uint,
    required-data-types: (list 10 (string-ascii 50))
  }
)

(define-map data-contributions
  { contribution-id: uint }
  {
    contributor: principal,
    study-id: uint,
    data-hash: (string-ascii 64),
    data-types: (list 10 (string-ascii 50)),
    contributed-at: uint,
    reward-claimed: bool,
    verified: bool
  }
)

(define-map researcher-profiles
  { researcher: principal }
  {
    name: (string-ascii 100),
    institution: (string-ascii 100),
    verified: bool,
    reputation-score: uint,
    total-studies: uint,
    created-at: uint
  }
)

(define-map contributor-stats
  { contributor: principal }
  {
    total-contributions: uint,
    total-rewards-earned: uint,
    reputation-score: uint,
    joined-at: uint,
    active-studies: uint
  }
)

(define-map study-participants
  { study-id: uint, participant: principal }
  {
    enrolled: bool,
    enrollment-date: uint,
    contributions-count: uint,
    total-rewards: uint
  }
)

;; Data variables
(define-data-var study-counter uint u0)
(define-data-var contribution-counter uint u0)
(define-data-var total-reward-pool uint u0)
(define-data-var contract-active bool true)

;; Research study management
(define-public (create-research-study
  (name (string-ascii 100))
  (description (string-ascii 300))
  (end-date uint)
  (reward-per-contribution uint)
  (required-data-types (list 10 (string-ascii 50))))
  (let (
    (study-id (+ (var-get study-counter) u1))
    (researcher tx-sender)
    (current-block stacks-block-height)
  )
    (asserts! (var-get contract-active) err-unauthorized)
    (asserts! (is-some (map-get? researcher-profiles {researcher: researcher})) err-unauthorized)
    (asserts! (> end-date current-block) err-invalid-input)
    (asserts! (> reward-per-contribution u0) err-invalid-input)
    (asserts! (> (len required-data-types) u0) err-invalid-input)
    
    (var-set study-counter study-id)
    (ok (map-set research-studies
      {study-id: study-id}
      {
        name: name,
        description: description,
        researcher: researcher,
        active: true,
        created-at: current-block,
        end-date: end-date,
        total-contributions: u0,
        reward-per-contribution: reward-per-contribution,
        required-data-types: required-data-types
      }
    ))
  )
)

(define-public (create-population-insight
  (category (string-ascii 50))
  (description (string-ascii 300))
  (affected-population uint)
  (risk-level (string-ascii 20))
  (recommendation (string-ascii 300))
  (data-points-used uint)
  (confidence-score uint))
  (let (
    (insight-id u1)
    (current-block stacks-block-height)
  )
    (asserts! (var-get contract-active) err-unauthorized)
    (asserts! (is-some (map-get? researcher-profiles {researcher: tx-sender})) err-unauthorized)
    (asserts! (> affected-population u0) err-invalid-input)
    (asserts! (>= confidence-score u70) err-invalid-input)
    (asserts! (or (is-eq risk-level "low")
                  (is-eq risk-level "medium")
                  (is-eq risk-level "high")
                  (is-eq risk-level "critical")) err-invalid-input)
    (ok true)
  )
)

(define-public (register-researcher
  (name (string-ascii 100))
  (institution (string-ascii 100)))
  (let (
    (researcher tx-sender)
    (current-block stacks-block-height)
  )
    (asserts! (var-get contract-active) err-unauthorized)
    (asserts! (is-none (map-get? researcher-profiles {researcher: researcher})) err-already-exists)
    
    (ok (map-set researcher-profiles
      {researcher: researcher}
      {
        name: name,
        institution: institution,
        verified: false,
        reputation-score: u0,
        total-studies: u0,
        created-at: current-block
      }
    ))
  )
)

;; Data contribution functions
(define-public (contribute-data
  (study-id uint)
  (data-hash (string-ascii 64))
  (data-types (list 10 (string-ascii 50))))
  (let (
    (contribution-id (+ (var-get contribution-counter) u1))
    (contributor tx-sender)
    (current-block stacks-block-height)
    (study (unwrap! (map-get? research-studies {study-id: study-id}) err-not-found))
  )
    (asserts! (var-get contract-active) err-unauthorized)
    (asserts! (get active study) err-study-inactive)
    (asserts! (< current-block (get end-date study)) err-study-inactive)
    (asserts! (> (len data-types) u0) err-invalid-input)
    (asserts! (> (len data-hash) u0) err-invalid-input)
    
    ;; Update contribution counter and create contribution record
    (var-set contribution-counter contribution-id)
    
    ;; Update study statistics
    (map-set research-studies
      {study-id: study-id}
      (merge study {total-contributions: (+ (get total-contributions study) u1)})
    )
    
    ;; Update contributor statistics
    (update-contributor-stats contributor)
    
    ;; Update study participant record
    (update-study-participation study-id contributor)
    
    (ok (map-set data-contributions
      {contribution-id: contribution-id}
      {
        contributor: contributor,
        study-id: study-id,
        data-hash: data-hash,
        data-types: data-types,
        contributed-at: current-block,
        reward-claimed: false,
        verified: false
      }
    ))
  )
)

(define-public (claim-contribution-reward (contribution-id uint))
  (let (
    (contribution (unwrap! (map-get? data-contributions {contribution-id: contribution-id}) err-not-found))
    (study (unwrap! (map-get? research-studies {study-id: (get study-id contribution)}) err-not-found))
    (reward-amount (get reward-per-contribution study))
  )
    (asserts! (is-eq tx-sender (get contributor contribution)) err-unauthorized)
    (asserts! (not (get reward-claimed contribution)) err-unauthorized)
    (asserts! (get verified contribution) err-unauthorized)
    (asserts! (>= (var-get total-reward-pool) reward-amount) err-insufficient-funds)
    
    ;; Update contribution record
    (map-set data-contributions
      {contribution-id: contribution-id}
      (merge contribution {reward-claimed: true})
    )
    
    ;; Update reward pool
    (var-set total-reward-pool (- (var-get total-reward-pool) reward-amount))
    
    ;; Transfer reward to contributor
    (stx-transfer? reward-amount (as-contract tx-sender) tx-sender)
  )
)

;; Administrative functions
(define-public (verify-contribution (contribution-id uint))
  (let (
    (contribution (unwrap! (map-get? data-contributions {contribution-id: contribution-id}) err-not-found))
    (study (unwrap! (map-get? research-studies {study-id: (get study-id contribution)}) err-not-found))
  )
    (asserts! (is-eq tx-sender (get researcher study)) err-unauthorized)
    (asserts! (not (get verified contribution)) err-unauthorized)
    
    (ok (map-set data-contributions
      {contribution-id: contribution-id}
      (merge contribution {verified: true})
    ))
  )
)

(define-public (verify-researcher (researcher principal))
  (let (
    (profile (unwrap! (map-get? researcher-profiles {researcher: researcher}) err-not-found))
  )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (not (get verified profile)) err-unauthorized)
    
    (ok (map-set researcher-profiles
      {researcher: researcher}
      (merge profile {verified: true})
    ))
  )
)

(define-public (fund-reward-pool (amount uint))
  (begin
    (asserts! (> amount u0) err-invalid-input)
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (var-set total-reward-pool (+ (var-get total-reward-pool) amount))
    (ok true)
  )
)

;; Helper functions
(define-private (update-contributor-stats (contributor principal))
  (let (
    (existing-stats (default-to
      {total-contributions: u0, total-rewards-earned: u0, reputation-score: u0, joined-at: stacks-block-height, active-studies: u0}
      (map-get? contributor-stats {contributor: contributor})
    ))
  )
    (map-set contributor-stats
      {contributor: contributor}
      (merge existing-stats {
        total-contributions: (+ (get total-contributions existing-stats) u1),
        reputation-score: (+ (get reputation-score existing-stats) u1)
      })
    )
  )
)

(define-private (update-study-participation (study-id uint) (participant principal))
  (let (
    (participation-key {study-id: study-id, participant: participant})
    (existing-participation (default-to
      {enrolled: true, enrollment-date: stacks-block-height, contributions-count: u0, total-rewards: u0}
      (map-get? study-participants participation-key)
    ))
  )
    (map-set study-participants
      participation-key
      (merge existing-participation {
        contributions-count: (+ (get contributions-count existing-participation) u1)
      })
    )
  )
)

;; Read-only functions
(define-read-only (get-research-study (study-id uint))
  (map-get? research-studies {study-id: study-id})
)

(define-read-only (get-contribution (contribution-id uint))
  (map-get? data-contributions {contribution-id: contribution-id})
)

(define-read-only (get-researcher-profile (researcher principal))
  (map-get? researcher-profiles {researcher: researcher})
)

(define-read-only (get-contributor-stats (contributor principal))
  (map-get? contributor-stats {contributor: contributor})
)

(define-read-only (get-study-participation (study-id uint) (participant principal))
  (map-get? study-participants {study-id: study-id, participant: participant})
)

(define-read-only (get-system-stats)
  {
    total-studies: (var-get study-counter),
    total-contributions: (var-get contribution-counter),
    reward-pool: (var-get total-reward-pool),
    contract-active: (var-get contract-active)
  }
)

(define-read-only (is-study-active (study-id uint))
  (match (map-get? research-studies {study-id: study-id})
    study (and (get active study) (< stacks-block-height (get end-date study)))
    false
  )
)

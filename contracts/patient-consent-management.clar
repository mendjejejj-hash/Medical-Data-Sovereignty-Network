;; Patient Consent Management Contract
;; Manages granular control over medical data sharing permissions with automatic expiration

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-expired (err u103))
(define-constant err-invalid-input (err u104))
(define-constant err-already-exists (err u105))

;; Data structures
(define-map consent-records
  { patient: principal, data-requester: principal, data-type: (string-ascii 50) }
  {
    granted: bool,
    consent-level: (string-ascii 20),
    expiration-block: uint,
    granted-at: uint,
    revoked-at: (optional uint),
    purpose: (string-ascii 200)
  }
)

(define-map patient-profiles
  { patient: principal }
  {
    active: bool,
    default-consent-level: (string-ascii 20),
    emergency-contact: (optional principal),
    created-at: uint,
    last-updated: uint
  }
)

(define-map authorized-requesters
  { requester: principal }
  {
    name: (string-ascii 100),
    organization: (string-ascii 100),
    authorized: bool,
    authorization-level: (string-ascii 20),
    authorized-at: uint
  }
)

;; Data variables
(define-data-var consent-counter uint u0)
(define-data-var contract-active bool true)

;; Patient profile management
(define-public (create-patient-profile 
  (default-consent-level (string-ascii 20))
  (emergency-contact (optional principal)))
  (let (
    (patient tx-sender)
    (current-block stacks-block-height)
  )
    (asserts! (var-get contract-active) err-unauthorized)
    (asserts! (is-none (map-get? patient-profiles {patient: patient})) err-already-exists)
    (asserts! (or (is-eq default-consent-level "basic")
                  (is-eq default-consent-level "detailed")
                  (is-eq default-consent-level "research")
                  (is-eq default-consent-level "emergency")) err-invalid-input)
    (ok (map-set patient-profiles
      {patient: patient}
      {
        active: true,
        default-consent-level: default-consent-level,
        emergency-contact: emergency-contact,
        created-at: current-block,
        last-updated: current-block
      }
    ))
  )
)

(define-public (update-patient-profile
  (default-consent-level (string-ascii 20))
  (emergency-contact (optional principal)))
  (let (
    (patient tx-sender)
    (current-block stacks-block-height)
    (existing-profile (unwrap! (map-get? patient-profiles {patient: patient}) err-not-found))
  )
    (asserts! (var-get contract-active) err-unauthorized)
    (asserts! (get active existing-profile) err-unauthorized)
    (asserts! (or (is-eq default-consent-level "basic")
                  (is-eq default-consent-level "detailed")
                  (is-eq default-consent-level "research")
                  (is-eq default-consent-level "emergency")) err-invalid-input)
    (ok (map-set patient-profiles
      {patient: patient}
      (merge existing-profile {
        default-consent-level: default-consent-level,
        emergency-contact: emergency-contact,
        last-updated: current-block
      })
    ))
  )
)

;; Consent management functions
(define-public (grant-consent
  (data-requester principal)
  (data-type (string-ascii 50))
  (consent-level (string-ascii 20))
  (expiration-blocks uint)
  (purpose (string-ascii 200)))
  (let (
    (patient tx-sender)
    (current-block stacks-block-height)
    (expiration-block (+ current-block expiration-blocks))
    (consent-key {patient: patient, data-requester: data-requester, data-type: data-type})
  )
    (asserts! (var-get contract-active) err-unauthorized)
    (asserts! (is-some (map-get? patient-profiles {patient: patient})) err-not-found)
    (asserts! (is-some (map-get? authorized-requesters {requester: data-requester})) err-unauthorized)
    (asserts! (> expiration-blocks u0) err-invalid-input)
    (asserts! (or (is-eq consent-level "basic")
                  (is-eq consent-level "detailed")
                  (is-eq consent-level "research")
                  (is-eq consent-level "emergency")) err-invalid-input)
    
    (var-set consent-counter (+ (var-get consent-counter) u1))
    (ok (map-set consent-records
      consent-key
      {
        granted: true,
        consent-level: consent-level,
        expiration-block: expiration-block,
        granted-at: current-block,
        revoked-at: none,
        purpose: purpose
      }
    ))
  )
)

(define-public (revoke-consent
  (data-requester principal)
  (data-type (string-ascii 50)))
  (let (
    (patient tx-sender)
    (current-block stacks-block-height)
    (consent-key {patient: patient, data-requester: data-requester, data-type: data-type})
    (existing-consent (unwrap! (map-get? consent-records consent-key) err-not-found))
  )
    (asserts! (var-get contract-active) err-unauthorized)
    (asserts! (get granted existing-consent) err-unauthorized)
    (asserts! (is-none (get revoked-at existing-consent)) err-unauthorized)
    
    (ok (map-set consent-records
      consent-key
      (merge existing-consent {
        granted: false,
        revoked-at: (some current-block)
      })
    ))
  )
)

;; Authorization management (contract owner only)
(define-public (authorize-requester
  (requester principal)
  (name (string-ascii 100))
  (organization (string-ascii 100))
  (authorization-level (string-ascii 20)))
  (let (
    (current-block stacks-block-height)
  )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (var-get contract-active) err-unauthorized)
    (asserts! (or (is-eq authorization-level "basic")
                  (is-eq authorization-level "research")
                  (is-eq authorization-level "emergency")) err-invalid-input)
    
    (ok (map-set authorized-requesters
      {requester: requester}
      {
        name: name,
        organization: organization,
        authorized: true,
        authorization-level: authorization-level,
        authorized-at: current-block
      }
    ))
  )
)

(define-public (revoke-requester-authorization (requester principal))
  (let (
    (existing-auth (unwrap! (map-get? authorized-requesters {requester: requester}) err-not-found))
  )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (var-get contract-active) err-unauthorized)
    (asserts! (get authorized existing-auth) err-unauthorized)
    
    (ok (map-set authorized-requesters
      {requester: requester}
      (merge existing-auth {authorized: false})
    ))
  )
)

;; Read-only functions
(define-read-only (check-consent
  (patient principal)
  (data-requester principal)
  (data-type (string-ascii 50)))
  (let (
    (consent-key {patient: patient, data-requester: data-requester, data-type: data-type})
    (consent-record (map-get? consent-records consent-key))
  )
    (match consent-record
      record {
        valid: (and (get granted record)
                   (is-none (get revoked-at record))
                   (> (get expiration-block record) stacks-block-height)),
        consent-level: (get consent-level record),
        expires-at: (get expiration-block record)
      }
      {valid: false, consent-level: "", expires-at: u0}
    )
  )
)

(define-read-only (get-patient-profile (patient principal))
  (map-get? patient-profiles {patient: patient})
)

(define-read-only (get-consent-record
  (patient principal)
  (data-requester principal)
  (data-type (string-ascii 50)))
  (map-get? consent-records {patient: patient, data-requester: data-requester, data-type: data-type})
)

(define-read-only (is-authorized-requester (requester principal))
  (match (map-get? authorized-requesters {requester: requester})
    auth (get authorized auth)
    false
  )
)

(define-read-only (get-consent-stats)
  {
    total-consents: (var-get consent-counter),
    contract-active: (var-get contract-active)
  }
)

;; Medical Emergency Access Contract
;; Emergency medical data access for first responders with comprehensive audit trails

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u400))
(define-constant err-not-found (err u401))
(define-constant err-unauthorized (err u402))
(define-constant err-invalid-input (err u403))
(define-constant err-already-exists (err u404))
(define-constant err-access-expired (err u405))
(define-constant err-emergency-not-active (err u406))
(define-constant err-responder-not-verified (err u407))

;; Emergency access duration (in blocks) - default 24 hours
(define-constant default-emergency-duration u144)
(define-constant max-emergency-duration u1008) ;; 1 week
(define-constant min-emergency-duration u24) ;; 4 hours

;; Data structures
(define-map emergency-responders
  { responder: principal }
  {
    name: (string-ascii 100),
    organization: (string-ascii 100),
    role: (string-ascii 50),
    badge-number: (string-ascii 20),
    verified: bool,
    verification-level: (string-ascii 20),
    total-accesses: uint,
    last-access: (optional uint),
    registered-at: uint
  }
)

(define-map emergency-incidents
  { incident-id: uint }
  {
    reported-by: principal,
    incident-type: (string-ascii 50),
    severity-level: (string-ascii 20),
    location: (string-ascii 200),
    description: (string-ascii 400),
    active: bool,
    created-at: uint,
    resolved-at: (optional uint),
    affected-patients: (list 10 (string-ascii 64))
  }
)

(define-map emergency-access-grants
  { access-id: uint }
  {
    incident-id: uint,
    patient-hash: (string-ascii 64),
    responder: principal,
    granted-by: principal,
    access-level: (string-ascii 20),
    granted-at: uint,
    expires-at: uint,
    accessed-data-types: (list 10 (string-ascii 50)),
    justification: (string-ascii 300),
    revoked: bool,
    revoked-at: (optional uint)
  }
)

(define-map access-audit-logs
  { log-id: uint }
  {
    access-id: uint,
    responder: principal,
    patient-hash: (string-ascii 64),
    action: (string-ascii 50),
    data-accessed: (string-ascii 100),
    timestamp: uint,
    ip-hash: (string-ascii 64),
    device-fingerprint: (string-ascii 64)
  }
)

(define-map patient-emergency-contacts
  { patient-hash: (string-ascii 64) }
  {
    emergency-contacts: (list 3 principal),
    medical-conditions: (list 10 (string-ascii 50)),
    allergies: (list 5 (string-ascii 50)),
    medications: (list 10 (string-ascii 100)),
    emergency-instructions: (string-ascii 400),
    last-updated: uint,
    opt-in-emergency-access: bool
  }
)

(define-map responder-organizations
  { organization: (string-ascii 100) }
  {
    verified: bool,
    organization-type: (string-ascii 50),
    contact-info: (string-ascii 200),
    authorized-roles: (list 10 (string-ascii 50)),
    registered-at: uint,
    total-responders: uint
  }
)

;; Data variables
(define-data-var incident-counter uint u0)
(define-data-var access-counter uint u0)
(define-data-var audit-log-counter uint u0)
(define-data-var total-emergency-accesses uint u0)
(define-data-var contract-active bool true)

;; Emergency responder management
(define-public (register-emergency-responder
  (name (string-ascii 100))
  (organization (string-ascii 100))
  (role (string-ascii 50))
  (badge-number (string-ascii 20)))
  (let (
    (responder tx-sender)
    (current-block stacks-block-height)
  )
    (asserts! (var-get contract-active) err-unauthorized)
    (asserts! (is-none (map-get? emergency-responders {responder: responder})) err-already-exists)
    (asserts! (> (len name) u0) err-invalid-input)
    (asserts! (> (len organization) u0) err-invalid-input)
    (asserts! (> (len role) u0) err-invalid-input)
    
    (ok (map-set emergency-responders
      {responder: responder}
      {
        name: name,
        organization: organization,
        role: role,
        badge-number: badge-number,
        verified: false,
        verification-level: "pending",
        total-accesses: u0,
        last-access: none,
        registered-at: current-block
      }
    ))
  )
)

(define-public (verify-emergency-responder
  (responder principal)
  (verification-level (string-ascii 20)))
  (let (
    (responder-profile (unwrap! (map-get? emergency-responders {responder: responder}) err-not-found))
  )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (not (get verified responder-profile)) err-already-exists)
    (asserts! (or (is-eq verification-level "basic")
                  (is-eq verification-level "advanced")
                  (is-eq verification-level "critical")) err-invalid-input)
    
    (ok (map-set emergency-responders
      {responder: responder}
      (merge responder-profile {
        verified: true,
        verification-level: verification-level
      })
    ))
  )
)

;; Emergency incident management
(define-public (report-emergency-incident
  (incident-type (string-ascii 50))
  (severity-level (string-ascii 20))
  (location (string-ascii 200))
  (description (string-ascii 400))
  (affected-patients (list 10 (string-ascii 64))))
  (let (
    (incident-id (+ (var-get incident-counter) u1))
    (reporter tx-sender)
    (current-block stacks-block-height)
  )
    (asserts! (var-get contract-active) err-unauthorized)
    (asserts! (is-some (map-get? emergency-responders {responder: reporter})) err-unauthorized)
    (asserts! (or (is-eq severity-level "low")
                  (is-eq severity-level "medium")
                  (is-eq severity-level "high")
                  (is-eq severity-level "critical")) err-invalid-input)
    (asserts! (> (len affected-patients) u0) err-invalid-input)
    
    (var-set incident-counter incident-id)
    
    (ok (map-set emergency-incidents
      {incident-id: incident-id}
      {
        reported-by: reporter,
        incident-type: incident-type,
        severity-level: severity-level,
        location: location,
        description: description,
        active: true,
        created-at: current-block,
        resolved-at: none,
        affected-patients: affected-patients
      }
    ))
  )
)

;; Emergency access management
(define-public (grant-emergency-access
  (incident-id uint)
  (patient-hash (string-ascii 64))
  (responder principal)
  (access-level (string-ascii 20))
  (duration-blocks uint)
  (justification (string-ascii 300)))
  (let (
    (access-id (+ (var-get access-counter) u1))
    (current-block stacks-block-height)
    (expires-at (+ current-block duration-blocks))
    (incident (unwrap! (map-get? emergency-incidents {incident-id: incident-id}) err-not-found))
    (responder-profile (unwrap! (map-get? emergency-responders {responder: responder}) err-not-found))
  )
    (asserts! (var-get contract-active) err-unauthorized)
    (asserts! (get active incident) err-emergency-not-active)
    (asserts! (get verified responder-profile) err-responder-not-verified)
    (asserts! (>= duration-blocks min-emergency-duration) err-invalid-input)
    (asserts! (<= duration-blocks max-emergency-duration) err-invalid-input)
    (asserts! (or (is-eq access-level "basic")
                  (is-eq access-level "detailed")
                  (is-eq access-level "full")) err-invalid-input)
    
    ;; Check if patient is affected by this incident
    (asserts! (is-some (index-of (get affected-patients incident) patient-hash)) err-unauthorized)
    
    (var-set access-counter access-id)
    (var-set total-emergency-accesses (+ (var-get total-emergency-accesses) u1))
    
    (ok (map-set emergency-access-grants
      {access-id: access-id}
      {
        incident-id: incident-id,
        patient-hash: patient-hash,
        responder: responder,
        granted-by: tx-sender,
        access-level: access-level,
        granted-at: current-block,
        expires-at: expires-at,
        accessed-data-types: (list),
        justification: justification,
        revoked: false,
        revoked-at: none
      }
    ))
  )
)

(define-public (access-patient-data
  (access-id uint)
  (data-type (string-ascii 50))
  (ip-hash (string-ascii 64))
  (device-fingerprint (string-ascii 64)))
  (let (
    (log-id (+ (var-get audit-log-counter) u1))
    (current-block stacks-block-height)
    (access-grant (unwrap! (map-get? emergency-access-grants {access-id: access-id}) err-not-found))
  )
    (asserts! (var-get contract-active) err-unauthorized)
    (asserts! (is-eq tx-sender (get responder access-grant)) err-unauthorized)
    (asserts! (not (get revoked access-grant)) err-unauthorized)
    (asserts! (< current-block (get expires-at access-grant)) err-access-expired)
    
    ;; Log the access
    (var-set audit-log-counter log-id)
    (map-set access-audit-logs
      {log-id: log-id}
      {
        access-id: access-id,
        responder: tx-sender,
        patient-hash: (get patient-hash access-grant),
        action: "data-access",
        data-accessed: data-type,
        timestamp: current-block,
        ip-hash: ip-hash,
        device-fingerprint: device-fingerprint
      }
    )
    
    ;; Update access grant with accessed data type
    (update-accessed-data-types access-id data-type)
    
    ;; Update responder statistics
    (update-responder-access-stats (get responder access-grant))
    
    (ok true)
  )
)

(define-public (revoke-emergency-access (access-id uint))
  (let (
    (access-grant (unwrap! (map-get? emergency-access-grants {access-id: access-id}) err-not-found))
    (current-block stacks-block-height)
  )
    (asserts! (or (is-eq tx-sender (get granted-by access-grant))
                  (is-eq tx-sender contract-owner)) err-unauthorized)
    (asserts! (not (get revoked access-grant)) err-unauthorized)
    
    (ok (map-set emergency-access-grants
      {access-id: access-id}
      (merge access-grant {
        revoked: true,
        revoked-at: (some current-block)
      })
    ))
  )
)

;; Patient emergency profile management
(define-public (update-emergency-profile
  (patient-hash (string-ascii 64))
  (emergency-contacts (list 3 principal))
  (medical-conditions (list 10 (string-ascii 50)))
  (allergies (list 5 (string-ascii 50)))
  (medications (list 10 (string-ascii 100)))
  (emergency-instructions (string-ascii 400)))
  (let (
    (current-block stacks-block-height)
  )
    (asserts! (var-get contract-active) err-unauthorized)
    
    (ok (map-set patient-emergency-contacts
      {patient-hash: patient-hash}
      {
        emergency-contacts: emergency-contacts,
        medical-conditions: medical-conditions,
        allergies: allergies,
        medications: medications,
        emergency-instructions: emergency-instructions,
        last-updated: current-block,
        opt-in-emergency-access: true
      }
    ))
  )
)

;; Helper functions
(define-private (update-accessed-data-types (access-id uint) (data-type (string-ascii 50)))
  (match (map-get? emergency-access-grants {access-id: access-id})
    access-grant (let ((current-types (get accessed-data-types access-grant)))
                   (if (is-none (index-of current-types data-type))
                     (match (as-max-len? (append current-types data-type) u10)
                       new-list (begin
                                  (map-set emergency-access-grants
                                    {access-id: access-id}
                                    (merge access-grant {accessed-data-types: new-list}))
                                  true)
                       false)
                     true))
    false
  )
)

(define-private (update-responder-access-stats (responder principal))
  (match (map-get? emergency-responders {responder: responder})
    responder-profile (begin
                        (map-set emergency-responders
                          {responder: responder}
                          (merge responder-profile {
                            total-accesses: (+ (get total-accesses responder-profile) u1),
                            last-access: (some stacks-block-height)
                          })
                        )
                        true)
    false
  )
)

;; Read-only functions
(define-read-only (get-emergency-responder (responder principal))
  (map-get? emergency-responders {responder: responder})
)

(define-read-only (get-emergency-incident (incident-id uint))
  (map-get? emergency-incidents {incident-id: incident-id})
)

(define-read-only (get-emergency-access-grant (access-id uint))
  (map-get? emergency-access-grants {access-id: access-id})
)

(define-read-only (get-audit-log (log-id uint))
  (map-get? access-audit-logs {log-id: log-id})
)

(define-read-only (get-patient-emergency-profile (patient-hash (string-ascii 64)))
  (map-get? patient-emergency-contacts {patient-hash: patient-hash})
)

(define-read-only (is-access-valid (access-id uint))
  (match (map-get? emergency-access-grants {access-id: access-id})
    access-grant (and (not (get revoked access-grant))
                     (< stacks-block-height (get expires-at access-grant)))
    false
  )
)

(define-read-only (is-verified-responder (responder principal))
  (match (map-get? emergency-responders {responder: responder})
    profile (get verified profile)
    false
  )
)

(define-read-only (get-system-stats)
  {
    total-incidents: (var-get incident-counter),
    total-access-grants: (var-get access-counter),
    total-audit-logs: (var-get audit-log-counter),
    total-emergency-accesses: (var-get total-emergency-accesses),
    contract-active: (var-get contract-active)
  }
)

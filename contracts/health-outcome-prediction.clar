;; Health Outcome Prediction Contract
;; AI-powered health predictions based on anonymized population data

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u300))
(define-constant err-not-found (err u301))
(define-constant err-unauthorized (err u302))
(define-constant err-invalid-input (err u303))
(define-constant err-already-exists (err u304))
(define-constant err-model-inactive (err u305))
(define-constant err-insufficient-data (err u306))

;; Prediction confidence thresholds
(define-constant min-confidence-threshold u70)
(define-constant high-confidence-threshold u90)

;; Data structures
(define-map prediction-models
  { model-id: uint }
  {
    name: (string-ascii 100),
    description: (string-ascii 300),
    model-type: (string-ascii 50),
    created-by: principal,
    active: bool,
    accuracy-score: uint,
    training-data-count: uint,
    last-updated: uint,
    version: uint
  }
)

(define-map health-predictions
  { prediction-id: uint }
  {
    patient-hash: (string-ascii 64),
    model-id: uint,
    prediction-type: (string-ascii 50),
    risk-score: uint,
    confidence-level: uint,
    predicted-outcome: (string-ascii 100),
    prediction-date: uint,
    expiration-date: uint,
    factors: (list 10 (string-ascii 50))
  }
)

(define-map population-insights
  { insight-id: uint }
  {
    category: (string-ascii 50),
    description: (string-ascii 300),
    affected-population: uint,
    risk-level: (string-ascii 20),
    recommendation: (string-ascii 300),
    created-at: uint,
    data-points-used: uint,
    confidence-score: uint
  }
)

(define-map data-scientist-profiles
  { scientist: principal }
  {
    name: (string-ascii 100),
    institution: (string-ascii 100),
    verified: bool,
    specialization: (string-ascii 100),
    models-created: uint,
    total-predictions: uint,
    accuracy-rating: uint
  }
)

(define-map patient-risk-profiles
  { patient-hash: (string-ascii 64) }
  {
    age-group: (string-ascii 20),
    risk-factors: (list 10 (string-ascii 50)),
    last-assessment: uint,
    overall-risk-score: uint,
    active-predictions: uint,
    opt-in-status: bool
  }
)

(define-map model-performance
  { model-id: uint, metric: (string-ascii 30) }
  {
    value: uint,
    last-calculated: uint,
    sample-size: uint
  }
)

;; Data variables
(define-data-var model-counter uint u0)
(define-data-var prediction-counter uint u0)
(define-data-var insight-counter uint u0)
(define-data-var total-anonymized-records uint u0)
(define-data-var contract-active bool true)

;; Model management functions
(define-public (register-data-scientist
  (name (string-ascii 100))
  (institution (string-ascii 100))
  (specialization (string-ascii 100)))
  (let (
    (scientist tx-sender)
    (current-block stacks-block-height)
  )
    (asserts! (var-get contract-active) err-unauthorized)
    (asserts! (is-none (map-get? data-scientist-profiles {scientist: scientist})) err-already-exists)
    
    (ok (map-set data-scientist-profiles
      {scientist: scientist}
      {
        name: name,
        institution: institution,
        verified: false,
        specialization: specialization,
        models-created: u0,
        total-predictions: u0,
        accuracy-rating: u0
      }
    ))
  )
)

(define-public (create-prediction-model
  (name (string-ascii 100))
  (description (string-ascii 300))
  (model-type (string-ascii 50)))
  (let (
    (model-id (+ (var-get model-counter) u1))
    (creator tx-sender)
    (current-block stacks-block-height)
  )
    (asserts! (var-get contract-active) err-unauthorized)
    (asserts! (is-some (map-get? data-scientist-profiles {scientist: creator})) err-unauthorized)
    (asserts! (> (len name) u0) err-invalid-input)
    (asserts! (> (len description) u0) err-invalid-input)
    
    (var-set model-counter model-id)
    
    ;; Update scientist profile
    (update-scientist-model-count creator)
    
    (ok (map-set prediction-models
      {model-id: model-id}
      {
        name: name,
        description: description,
        model-type: model-type,
        created-by: creator,
        active: true,
        accuracy-score: u0,
        training-data-count: u0,
        last-updated: current-block,
        version: u1
      }
    ))
  )
)

;; Prediction functions
(define-public (generate-health-prediction
  (patient-hash (string-ascii 64))
  (model-id uint)
  (prediction-type (string-ascii 50))
  (risk-score uint)
  (confidence-level uint)
  (predicted-outcome (string-ascii 100))
  (expiration-blocks uint)
  (factors (list 10 (string-ascii 50))))
  (let (
    (prediction-id (+ (var-get prediction-counter) u1))
    (current-block stacks-block-height)
    (expiration-date (+ current-block expiration-blocks))
    (model (unwrap! (map-get? prediction-models {model-id: model-id}) err-not-found))
  )
    (asserts! (var-get contract-active) err-unauthorized)
    (asserts! (get active model) err-model-inactive)
    (asserts! (is-eq tx-sender (get created-by model)) err-unauthorized)
    (asserts! (<= risk-score u100) err-invalid-input)
    (asserts! (<= confidence-level u100) err-invalid-input)
    (asserts! (>= confidence-level min-confidence-threshold) err-invalid-input)
    (asserts! (> expiration-blocks u0) err-invalid-input)
    
    (var-set prediction-counter prediction-id)
    
    ;; Update patient risk profile
    (update-patient-risk-profile patient-hash risk-score factors)
    
    ;; Update scientist statistics
    (update-scientist-prediction-count (get created-by model))
    
    (ok (map-set health-predictions
      {prediction-id: prediction-id}
      {
        patient-hash: patient-hash,
        model-id: model-id,
        prediction-type: prediction-type,
        risk-score: risk-score,
        confidence-level: confidence-level,
        predicted-outcome: predicted-outcome,
        prediction-date: current-block,
        expiration-date: expiration-date,
        factors: factors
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
    (insight-id (+ (var-get insight-counter) u1))
    (current-block stacks-block-height)
  )
    (asserts! (var-get contract-active) err-unauthorized)
    (asserts! (is-some (map-get? data-scientist-profiles {scientist: tx-sender})) err-unauthorized)
    (asserts! (> affected-population u0) err-invalid-input)
    (asserts! (>= confidence-score min-confidence-threshold) err-invalid-input)
    (asserts! (or (is-eq risk-level "low")
                  (is-eq risk-level "medium")
                  (is-eq risk-level "high")
                  (is-eq risk-level "critical")) err-invalid-input)
    
    (var-set insight-counter insight-id)
    
    (ok (map-set population-insights
      {insight-id: insight-id}
      {
        category: category,
        description: description,
        affected-population: affected-population,
        risk-level: risk-level,
        recommendation: recommendation,
        created-at: current-block,
        data-points-used: data-points-used,
        confidence-score: confidence-score
      }
    ))
  )
)

;; Model performance tracking
(define-public (update-model-accuracy
  (model-id uint)
  (new-accuracy uint)
  (training-data-count uint))
  (let (
    (model (unwrap! (map-get? prediction-models {model-id: model-id}) err-not-found))
    (current-block stacks-block-height)
  )
    (asserts! (is-eq tx-sender (get created-by model)) err-unauthorized)
    (asserts! (<= new-accuracy u100) err-invalid-input)
    (asserts! (> training-data-count (get training-data-count model)) err-invalid-input)
    
    (ok (map-set prediction-models
      {model-id: model-id}
      (merge model {
        accuracy-score: new-accuracy,
        training-data-count: training-data-count,
        last-updated: current-block,
        version: (+ (get version model) u1)
      })
    ))
  )
)

;; Administrative functions
(define-public (verify-data-scientist (scientist principal))
  (let (
    (profile (unwrap! (map-get? data-scientist-profiles {scientist: scientist}) err-not-found))
  )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (not (get verified profile)) err-unauthorized)
    
    (ok (map-set data-scientist-profiles
      {scientist: scientist}
      (merge profile {verified: true})
    ))
  )
)

;; Helper functions
(define-private (update-scientist-model-count (scientist principal))
  (match (map-get? data-scientist-profiles {scientist: scientist})
    profile (begin
              (map-set data-scientist-profiles
                {scientist: scientist}
                (merge profile {models-created: (+ (get models-created profile) u1)})
              )
              true)
    false
  )
)

(define-private (update-scientist-prediction-count (scientist principal))
  (match (map-get? data-scientist-profiles {scientist: scientist})
    profile (begin
              (map-set data-scientist-profiles
                {scientist: scientist}
                (merge profile {total-predictions: (+ (get total-predictions profile) u1)})
              )
              true)
    false
  )
)

(define-private (update-patient-risk-profile
  (patient-hash (string-ascii 64))
  (risk-score uint)
  (factors (list 10 (string-ascii 50))))
  (let (
    (existing-profile (default-to
      {age-group: "unknown", risk-factors: (list), last-assessment: stacks-block-height, overall-risk-score: u0, active-predictions: u0, opt-in-status: true}
      (map-get? patient-risk-profiles {patient-hash: patient-hash})
    ))
  )
    (map-set patient-risk-profiles
      {patient-hash: patient-hash}
      (merge existing-profile {
        risk-factors: factors,
        last-assessment: stacks-block-height,
        overall-risk-score: risk-score,
        active-predictions: (+ (get active-predictions existing-profile) u1)
      })
    )
  )
)

;; Read-only functions
(define-read-only (get-prediction-model (model-id uint))
  (map-get? prediction-models {model-id: model-id})
)

(define-read-only (get-health-prediction (prediction-id uint))
  (map-get? health-predictions {prediction-id: prediction-id})
)

(define-read-only (get-population-insight (insight-id uint))
  (map-get? population-insights {insight-id: insight-id})
)

(define-read-only (get-data-scientist-profile (scientist principal))
  (map-get? data-scientist-profiles {scientist: scientist})
)

(define-read-only (get-patient-risk-profile (patient-hash (string-ascii 64)))
  (map-get? patient-risk-profiles {patient-hash: patient-hash})
)

(define-read-only (is-prediction-valid (prediction-id uint))
  (match (map-get? health-predictions {prediction-id: prediction-id})
    prediction (> (get expiration-date prediction) stacks-block-height)
    false
  )
)

(define-read-only (get-system-statistics)
  {
    total-models: (var-get model-counter),
    total-predictions: (var-get prediction-counter),
    total-insights: (var-get insight-counter),
    anonymized-records: (var-get total-anonymized-records),
    contract-active: (var-get contract-active)
  }
)

(define-read-only (calculate-population-risk-score (risk-factors (list 10 (string-ascii 50))))
  (let (
    (factor-count (len risk-factors))
    (base-risk u20)
  )
    (if (> factor-count u5)
      (+ base-risk (* factor-count u15))
      (+ base-risk (* factor-count u10))
    )
  )
)

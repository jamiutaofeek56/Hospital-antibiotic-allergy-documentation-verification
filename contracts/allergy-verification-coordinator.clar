;; Hospital Antibiotic Allergy Documentation Verification System
;; Verify allergy documentation, clarify reaction types, assess cross-reactivity,
;; optimize therapy selection, and ensure patient safety

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-severity (err u103))
(define-constant err-already-exists (err u104))
(define-constant err-not-verified (err u105))
(define-constant err-invalid-status (err u106))

;; Reaction severity levels
(define-constant severity-mild u1)
(define-constant severity-moderate u2)
(define-constant severity-severe u3)
(define-constant severity-life-threatening u4)

;; Reaction types
(define-constant reaction-type-i-hypersensitivity u1)
(define-constant reaction-intolerance u2)
(define-constant reaction-side-effect u3)
(define-constant reaction-unknown u4)

;; Verification status
(define-constant status-pending u1)
(define-constant status-in-review u2)
(define-constant status-verified u3)
(define-constant status-delabeled u4)

;; Data Variables
(define-data-var patient-record-nonce uint u0)
(define-data-var verification-nonce uint u0)
(define-data-var total-verifications uint u0)
(define-data-var total-delabeled uint u0)

;; Data Maps

;; Patient Allergy Records
(define-map patient-allergy-records
  uint
  {
    patient-id: (string-ascii 50),
    antibiotic-name: (string-utf8 100),
    antibiotic-class: (string-ascii 30),
    reaction-description: (string-utf8 500),
    reaction-type: uint,
    severity: uint,
    year-of-reaction: uint,
    status: uint,
    reported-by: principal,
    report-date: uint,
    verified: bool
  }
)

;; Verification Records
(define-map verification-records
  uint
  {
    allergy-record-id: uint,
    verifier: principal,
    verification-date: uint,
    patient-interview-conducted: bool,
    source-documentation-reviewed: bool,
    updated-reaction-type: uint,
    updated-severity: uint,
    cross-reactivity-assessed: bool,
    safe-alternatives: (string-utf8 300),
    clinical-notes: (string-utf8 500),
    delabel-recommended: bool
  }
)

;; Healthcare Provider Authorization
(define-map authorized-providers
  principal
  {
    provider-name: (string-utf8 100),
    provider-type: (string-ascii 20),
    license-number: (string-ascii 30),
    active: bool,
    authorization-date: uint
  }
)

;; Antibiotic Cross-Reactivity Matrix
(define-map cross-reactivity-data
  { class-1: (string-ascii 30), class-2: (string-ascii 30) }
  {
    risk-level: uint,
    description: (string-utf8 200),
    recommendations: (string-utf8 300)
  }
)

;; Patient Allergy Profile - Aggregated view
(define-map patient-profiles
  (string-ascii 50)
  {
    total-allergies: uint,
    verified-allergies: uint,
    delabeled-allergies: uint,
    last-update: uint,
    managing-pharmacist: (optional principal)
  }
)

;; Provider Verification Statistics
(define-map provider-stats
  principal
  {
    total-verifications: uint,
    delabeling-count: uint,
    last-verification: uint
  }
)

;; Public Functions

;; Authorize healthcare provider
(define-public (authorize-provider
  (provider principal)
  (provider-name (string-utf8 100))
  (provider-type (string-ascii 20))
  (license-number (string-ascii 30)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set authorized-providers provider
      {
        provider-name: provider-name,
        provider-type: provider-type,
        license-number: license-number,
        active: true,
        authorization-date: block-height
      }
    )
    
    (map-set provider-stats provider
      {
        total-verifications: u0,
        delabeling-count: u0,
        last-verification: u0
      }
    )
    
    (ok true)
  )
)

;; Register patient allergy record
(define-public (register-allergy
  (patient-id (string-ascii 50))
  (antibiotic-name (string-utf8 100))
  (antibiotic-class (string-ascii 30))
  (reaction-description (string-utf8 500))
  (reaction-type uint)
  (severity uint)
  (year-of-reaction uint))
  (let
    (
      (new-record-id (+ (var-get patient-record-nonce) u1))
      (provider-auth (unwrap! (map-get? authorized-providers tx-sender) err-unauthorized))
      (patient-profile (default-to
        { total-allergies: u0, verified-allergies: u0, delabeled-allergies: u0, 
          last-update: u0, managing-pharmacist: none }
        (map-get? patient-profiles patient-id)))
    )
    (asserts! (get active provider-auth) err-unauthorized)
    (asserts! (<= severity severity-life-threatening) err-invalid-severity)
    (asserts! (>= severity severity-mild) err-invalid-severity)
    
    (map-set patient-allergy-records new-record-id
      {
        patient-id: patient-id,
        antibiotic-name: antibiotic-name,
        antibiotic-class: antibiotic-class,
        reaction-description: reaction-description,
        reaction-type: reaction-type,
        severity: severity,
        year-of-reaction: year-of-reaction,
        status: status-pending,
        reported-by: tx-sender,
        report-date: block-height,
        verified: false
      }
    )
    
    (map-set patient-profiles patient-id
      (merge patient-profile 
        { 
          total-allergies: (+ (get total-allergies patient-profile) u1),
          last-update: block-height
        }
      )
    )
    
    (var-set patient-record-nonce new-record-id)
    (ok new-record-id)
  )
)

;; Conduct allergy verification
(define-public (verify-allergy
  (allergy-record-id uint)
  (patient-interview-conducted bool)
  (source-documentation-reviewed bool)
  (updated-reaction-type uint)
  (updated-severity uint)
  (cross-reactivity-assessed bool)
  (safe-alternatives (string-utf8 300))
  (clinical-notes (string-utf8 500))
  (delabel-recommended bool))
  (let
    (
      (new-verification-id (+ (var-get verification-nonce) u1))
      (allergy-record (unwrap! (map-get? patient-allergy-records allergy-record-id) err-not-found))
      (provider-auth (unwrap! (map-get? authorized-providers tx-sender) err-unauthorized))
      (provider-statistics (default-to
        { total-verifications: u0, delabeling-count: u0, last-verification: u0 }
        (map-get? provider-stats tx-sender)))
      (patient-profile (unwrap! (map-get? patient-profiles (get patient-id allergy-record)) err-not-found))
    )
    (asserts! (get active provider-auth) err-unauthorized)
    (asserts! (<= updated-severity severity-life-threatening) err-invalid-severity)
    
    ;; Create verification record
    (map-set verification-records new-verification-id
      {
        allergy-record-id: allergy-record-id,
        verifier: tx-sender,
        verification-date: block-height,
        patient-interview-conducted: patient-interview-conducted,
        source-documentation-reviewed: source-documentation-reviewed,
        updated-reaction-type: updated-reaction-type,
        updated-severity: updated-severity,
        cross-reactivity-assessed: cross-reactivity-assessed,
        safe-alternatives: safe-alternatives,
        clinical-notes: clinical-notes,
        delabel-recommended: delabel-recommended
      }
    )
    
    ;; Update allergy record
    (map-set patient-allergy-records allergy-record-id
      (merge allergy-record
        {
          reaction-type: updated-reaction-type,
          severity: updated-severity,
          status: (if delabel-recommended status-delabeled status-verified),
          verified: true
        }
      )
    )
    
    ;; Update patient profile
    (map-set patient-profiles (get patient-id allergy-record)
      (merge patient-profile
        {
          verified-allergies: (if (not delabel-recommended)
            (+ (get verified-allergies patient-profile) u1)
            (get verified-allergies patient-profile)),
          delabeled-allergies: (if delabel-recommended
            (+ (get delabeled-allergies patient-profile) u1)
            (get delabeled-allergies patient-profile)),
          last-update: block-height,
          managing-pharmacist: (some tx-sender)
        }
      )
    )
    
    ;; Update provider statistics
    (map-set provider-stats tx-sender
      {
        total-verifications: (+ (get total-verifications provider-statistics) u1),
        delabeling-count: (if delabel-recommended
          (+ (get delabeling-count provider-statistics) u1)
          (get delabeling-count provider-statistics)),
        last-verification: block-height
      }
    )
    
    ;; Update global statistics
    (var-set total-verifications (+ (var-get total-verifications) u1))
    (if delabel-recommended
      (var-set total-delabeled (+ (var-get total-delabeled) u1))
      true
    )
    (var-set verification-nonce new-verification-id)
    
    (ok new-verification-id)
  )
)

;; Register cross-reactivity data
(define-public (register-cross-reactivity
  (class-1 (string-ascii 30))
  (class-2 (string-ascii 30))
  (risk-level uint)
  (description (string-utf8 200))
  (recommendations (string-utf8 300)))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set cross-reactivity-data
      { class-1: class-1, class-2: class-2 }
      {
        risk-level: risk-level,
        description: description,
        recommendations: recommendations
      }
    )
    (ok true)
  )
)

;; Update allergy status
(define-public (update-allergy-status
  (allergy-record-id uint)
  (new-status uint))
  (let
    (
      (allergy-record (unwrap! (map-get? patient-allergy-records allergy-record-id) err-not-found))
      (provider-auth (unwrap! (map-get? authorized-providers tx-sender) err-unauthorized))
    )
    (asserts! (get active provider-auth) err-unauthorized)
    (asserts! (<= new-status status-delabeled) err-invalid-status)
    (asserts! (>= new-status status-pending) err-invalid-status)
    
    (map-set patient-allergy-records allergy-record-id
      (merge allergy-record { status: new-status })
    )
    (ok true)
  )
)

;; Deactivate provider
(define-public (deactivate-provider (provider principal))
  (let
    (
      (provider-info (unwrap! (map-get? authorized-providers provider) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set authorized-providers provider
      (merge provider-info { active: false })
    )
    (ok true)
  )
)

;; Read-Only Functions

;; Get allergy record
(define-read-only (get-allergy-record (record-id uint))
  (map-get? patient-allergy-records record-id)
)

;; Get verification record
(define-read-only (get-verification-record (verification-id uint))
  (map-get? verification-records verification-id)
)

;; Get patient profile
(define-read-only (get-patient-profile (patient-id (string-ascii 50)))
  (map-get? patient-profiles patient-id)
)

;; Get provider authorization
(define-read-only (get-provider-info (provider principal))
  (map-get? authorized-providers provider)
)

;; Get cross-reactivity data
(define-read-only (get-cross-reactivity
  (class-1 (string-ascii 30))
  (class-2 (string-ascii 30)))
  (map-get? cross-reactivity-data { class-1: class-1, class-2: class-2 })
)

;; Get provider statistics
(define-read-only (get-provider-stats (provider principal))
  (map-get? provider-stats provider)
)

;; Get global statistics
(define-read-only (get-global-stats)
  {
    total-verifications: (var-get total-verifications),
    total-delabeled: (var-get total-delabeled),
    total-records: (var-get patient-record-nonce),
    delabel-rate: (if (> (var-get total-verifications) u0)
      (/ (* (var-get total-delabeled) u100) (var-get total-verifications))
      u0)
  }
)

;; Check if allergy is verified
(define-read-only (is-allergy-verified (record-id uint))
  (match (map-get? patient-allergy-records record-id)
    record (ok (get verified record))
    err-not-found
  )
)

;; Get contract owner
(define-read-only (get-contract-owner)
  contract-owner
)


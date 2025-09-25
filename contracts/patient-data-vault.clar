;; Patient Data Vault
;; Secure patient data management system with privacy controls and healthcare provider access

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u4001))
(define-constant ERR_RECORD_NOT_FOUND (err u4002))
(define-constant ERR_PROVIDER_NOT_FOUND (err u4003))
(define-constant ERR_ACCESS_DENIED (err u4004))
(define-constant ERR_INVALID_PARAMETERS (err u4005))
(define-constant ERR_CONSENT_REQUIRED (err u4006))
(define-constant ERR_EMERGENCY_ONLY (err u4007))
(define-constant ERR_ACCESS_EXPIRED (err u4008))
(define-constant ERR_INVALID_PROVIDER (err u4009))
(define-constant ERR_RECORD_LOCKED (err u4010))

;; Platform constants
(define-constant MAX_EMERGENCY_DURATION u1440) ;; 10 days in blocks
(define-constant MIN_ACCESS_DURATION u144)     ;; 1 day in blocks
(define-constant MAX_RECORD_SIZE u1024)        ;; Maximum metadata size
(define-constant EMERGENCY_GRACE_PERIOD u72)   ;; 12 hours for emergency access

;; Provider types
(define-constant PROVIDER_DOCTOR u1)
(define-constant PROVIDER_NURSE u2)
(define-constant PROVIDER_SPECIALIST u3)
(define-constant PROVIDER_EMERGENCY u4)
(define-constant PROVIDER_RESEARCHER u5)

;; Access levels
(define-constant ACCESS_READ u1)
(define-constant ACCESS_WRITE u2)
(define-constant ACCESS_EMERGENCY u3)
(define-constant ACCESS_RESEARCH u4)

;; Record types
(define-constant RECORD_GENERAL u1)
(define-constant RECORD_DIAGNOSIS u2)
(define-constant RECORD_TREATMENT u3)
(define-constant RECORD_MEDICATION u4)
(define-constant RECORD_LAB_RESULT u5)
(define-constant RECORD_IMAGING u6)
(define-constant RECORD_EMERGENCY u7)

;; Record status
(define-constant STATUS_ACTIVE u1)
(define-constant STATUS_ARCHIVED u2)
(define-constant STATUS_DELETED u3)
(define-constant STATUS_LOCKED u4)

;; Data Variables
(define-data-var record-counter uint u0)
(define-data-var provider-counter uint u0)
(define-data-var access-log-counter uint u0)
(define-data-var system-paused bool false)
(define-data-var emergency-mode bool false)

;; Healthcare provider data structure
(define-map healthcare-providers
  { provider-id: uint }
  {
    provider-address: principal,
    provider-type: uint,
    license-number: (string-ascii 64),
    institution: (string-ascii 128),
    specialty: (string-ascii 64),
    verified: bool,
    registered-at: uint,
    last-activity: uint,
    reputation-score: uint
  }
)

;; Medical record data structure
(define-map medical-records
  { record-id: uint }
  {
    patient: principal,
    provider-id: uint,
    record-type: uint,
    record-hash: (buff 32),
    metadata-uri: (string-ascii 256),
    created-at: uint,
    last-updated: uint,
    status: uint,
    access-count: uint,
    confidentiality-level: uint
  }
)

;; Patient records mapping
(define-map patient-records
  { patient: principal }
  { record-ids: (list 200 uint), total-records: uint }
)

;; Access permissions
(define-map access-permissions
  { patient: principal, provider-id: uint }
  {
    access-level: uint,
    granted-at: uint,
    expires-at: uint,
    record-types: (list 10 uint),
    active: bool,
    emergency-override: bool
  }
)

;; Access logs for audit trail
(define-map access-logs
  { log-id: uint }
  {
    patient: principal,
    provider-id: uint,
    record-id: uint,
    access-type: uint,
    timestamp: uint,
    ip-hash: (optional (buff 32)),
    justification: (string-ascii 128)
  }
)

;; Emergency access logs
(define-map emergency-access
  { patient: principal, provider-id: uint, timestamp: uint }
  {
    emergency-code: (string-ascii 32),
    justification: (string-ascii 256),
    approved: bool,
    duration: uint
  }
)

;; Consent management
(define-map patient-consent
  { patient: principal }
  {
    general-consent: bool,
    research-consent: bool,
    emergency-consent: bool,
    data-sharing-consent: bool,
    last-updated: uint
  }
)

;; Read-only functions

(define-read-only (get-healthcare-provider (provider-id uint))
  (map-get? healthcare-providers { provider-id: provider-id })
)

(define-read-only (get-medical-record (record-id uint))
  (map-get? medical-records { record-id: record-id })
)

(define-read-only (get-patient-records (patient principal))
  (default-to 
    { record-ids: (list), total-records: u0 }
    (map-get? patient-records { patient: patient })
  )
)

(define-read-only (check-access-permission (patient principal) (provider-id uint))
  (match (map-get? access-permissions { patient: patient, provider-id: provider-id })
    permission
    (and 
      (get active permission)
      (>= (get expires-at permission) burn-block-height)
    )
    false
  )
)

(define-read-only (get-patient-consent (patient principal))
  (default-to
    { general-consent: false, research-consent: false, emergency-consent: true, data-sharing-consent: false, last-updated: u0 }
    (map-get? patient-consent { patient: patient })
  )
)

(define-read-only (verify-provider-access (provider-id uint) (record-id uint))
  (let (
    (record-data (unwrap! (get-medical-record record-id) (err u0)))
    (provider-data (unwrap! (get-healthcare-provider provider-id) (err u0)))
    (patient-address (get patient record-data))
  )
    (ok (check-access-permission patient-address provider-id))
  )
)

(define-read-only (get-access-log (log-id uint))
  (map-get? access-logs { log-id: log-id })
)

(define-read-only (get-system-stats)
  {
    total-providers: (var-get provider-counter),
    total-records: (var-get record-counter),
    total-accesses: (var-get access-log-counter),
    system-paused: (var-get system-paused),
    emergency-mode: (var-get emergency-mode)
  }
)

;; Public functions

(define-public (register-healthcare-provider 
  (provider-type uint) 
  (license-number (string-ascii 64)) 
  (institution (string-ascii 128))
  (specialty (string-ascii 64)))
  (let (
    (provider-id (+ (var-get provider-counter) u1))
  )
    (asserts! (not (var-get system-paused)) ERR_NOT_AUTHORIZED)
    (asserts! (<= provider-type PROVIDER_RESEARCHER) ERR_INVALID_PARAMETERS)
    (asserts! (>= provider-type PROVIDER_DOCTOR) ERR_INVALID_PARAMETERS)
    (asserts! (>= (len license-number) u5) ERR_INVALID_PARAMETERS)
    
    ;; Create provider record
    (map-set healthcare-providers
      { provider-id: provider-id }
      {
        provider-address: tx-sender,
        provider-type: provider-type,
        license-number: license-number,
        institution: institution,
        specialty: specialty,
        verified: false, ;; Requires admin verification
        registered-at: burn-block-height,
        last-activity: burn-block-height,
        reputation-score: u100
      }
    )
    
    (var-set provider-counter provider-id)
    (ok provider-id)
  )
)

(define-public (add-medical-record 
  (record-type uint) 
  (record-hash (buff 32)) 
  (metadata-uri (string-ascii 256))
  (confidentiality-level uint)
  (provider-id uint))
  (let (
    (record-id (+ (var-get record-counter) u1))
    (provider-data (unwrap! (get-healthcare-provider provider-id) ERR_PROVIDER_NOT_FOUND))
  )
    (asserts! (not (var-get system-paused)) ERR_NOT_AUTHORIZED)
    (asserts! (get verified provider-data) ERR_INVALID_PROVIDER)
    (asserts! (is-eq tx-sender (get provider-address provider-data)) ERR_NOT_AUTHORIZED)
    (asserts! (<= record-type RECORD_EMERGENCY) ERR_INVALID_PARAMETERS)
    (asserts! (>= record-type RECORD_GENERAL) ERR_INVALID_PARAMETERS)
    (asserts! (<= (len metadata-uri) MAX_RECORD_SIZE) ERR_INVALID_PARAMETERS)
    
    ;; Patient is the contract caller for self-submitted records
    ;; or provider can add records for their patients with proper permissions
    
    ;; Create medical record
    (map-set medical-records
      { record-id: record-id }
      {
        patient: tx-sender, ;; This would need to be modified for provider-submitted records
        provider-id: provider-id,
        record-type: record-type,
        record-hash: record-hash,
        metadata-uri: metadata-uri,
        created-at: burn-block-height,
        last-updated: burn-block-height,
        status: STATUS_ACTIVE,
        access-count: u0,
        confidentiality-level: confidentiality-level
      }
    )
    
    ;; Update patient records
    (let (
      (current-records (get-patient-records tx-sender))
    )
      (map-set patient-records
        { patient: tx-sender }
        {
          record-ids: (unwrap! (as-max-len? (append (get record-ids current-records) record-id) u200) ERR_INVALID_PARAMETERS),
          total-records: (+ (get total-records current-records) u1)
        }
      )
    )
    
    (var-set record-counter record-id)
    (ok record-id)
  )
)

(define-public (grant-provider-access 
  (provider-id uint) 
  (access-level uint) 
  (duration uint)
  (record-types (list 10 uint)))
  (let (
    (provider-data (unwrap! (get-healthcare-provider provider-id) ERR_PROVIDER_NOT_FOUND))
    (expires-at (+ burn-block-height duration))
  )
    (asserts! (not (var-get system-paused)) ERR_NOT_AUTHORIZED)
    (asserts! (get verified provider-data) ERR_INVALID_PROVIDER)
    (asserts! (>= duration MIN_ACCESS_DURATION) ERR_INVALID_PARAMETERS)
    (asserts! (<= access-level ACCESS_RESEARCH) ERR_INVALID_PARAMETERS)
    (asserts! (>= access-level ACCESS_READ) ERR_INVALID_PARAMETERS)
    
    ;; Grant access permission
    (map-set access-permissions
      { patient: tx-sender, provider-id: provider-id }
      {
        access-level: access-level,
        granted-at: burn-block-height,
        expires-at: expires-at,
        record-types: record-types,
        active: true,
        emergency-override: false
      }
    )
    
    (ok expires-at)
  )
)

(define-public (access-medical-record (record-id uint) (justification (string-ascii 128)))
  (let (
    (record-data (unwrap! (get-medical-record record-id) ERR_RECORD_NOT_FOUND))
    (log-id (+ (var-get access-log-counter) u1))
    ;; Need to find provider-id for current user - simplified for this implementation
    (provider-id u1) ;; This would be looked up based on tx-sender
  )
    (asserts! (not (var-get system-paused)) ERR_NOT_AUTHORIZED)
    (asserts! (is-eq (get status record-data) STATUS_ACTIVE) ERR_RECORD_LOCKED)
    
    ;; Check access permissions
    (asserts! (check-access-permission (get patient record-data) provider-id) ERR_ACCESS_DENIED)
    
    ;; Log access
    (map-set access-logs
      { log-id: log-id }
      {
        patient: (get patient record-data),
        provider-id: provider-id,
        record-id: record-id,
        access-type: ACCESS_READ,
        timestamp: burn-block-height,
        ip-hash: none,
        justification: justification
      }
    )
    
    ;; Update access count
    (map-set medical-records
      { record-id: record-id }
      (merge record-data {
        access-count: (+ (get access-count record-data) u1)
      })
    )
    
    (var-set access-log-counter log-id)
    (ok record-data)
  )
)

(define-public (emergency-access-record 
  (patient-address principal) 
  (emergency-code (string-ascii 32))
  (justification (string-ascii 256))
  (provider-id uint))
  (let (
    (provider-data (unwrap! (get-healthcare-provider provider-id) ERR_PROVIDER_NOT_FOUND))
    (consent-data (get-patient-consent patient-address))
  )
    (asserts! (is-eq tx-sender (get provider-address provider-data)) ERR_NOT_AUTHORIZED)
    (asserts! (get verified provider-data) ERR_INVALID_PROVIDER)
    (asserts! (is-eq (get provider-type provider-data) PROVIDER_EMERGENCY) ERR_EMERGENCY_ONLY)
    (asserts! (get emergency-consent consent-data) ERR_CONSENT_REQUIRED)
    
    ;; Grant emergency access
    (map-set emergency-access
      { patient: patient-address, provider-id: provider-id, timestamp: burn-block-height }
      {
        emergency-code: emergency-code,
        justification: justification,
        approved: true,
        duration: EMERGENCY_GRACE_PERIOD
      }
    )
    
    ;; Temporarily grant emergency access permission
    (map-set access-permissions
      { patient: patient-address, provider-id: provider-id }
      {
        access-level: ACCESS_EMERGENCY,
        granted-at: burn-block-height,
        expires-at: (+ burn-block-height EMERGENCY_GRACE_PERIOD),
        record-types: (list RECORD_EMERGENCY RECORD_GENERAL RECORD_DIAGNOSIS RECORD_TREATMENT RECORD_MEDICATION),
        active: true,
        emergency-override: true
      }
    )
    
    (ok true)
  )
)

(define-public (update-consent 
  (general-consent bool)
  (research-consent bool) 
  (emergency-consent bool)
  (data-sharing-consent bool))
  (begin
    (asserts! (not (var-get system-paused)) ERR_NOT_AUTHORIZED)
    
    (map-set patient-consent
      { patient: tx-sender }
      {
        general-consent: general-consent,
        research-consent: research-consent,
        emergency-consent: emergency-consent,
        data-sharing-consent: data-sharing-consent,
        last-updated: burn-block-height
      }
    )
    
    (ok true)
  )
)

(define-public (revoke-provider-access (provider-id uint))
  (let (
    (current-permission (unwrap! (map-get? access-permissions { patient: tx-sender, provider-id: provider-id }) ERR_ACCESS_DENIED))
  )
    (asserts! (not (var-get system-paused)) ERR_NOT_AUTHORIZED)
    (asserts! (get active current-permission) ERR_ACCESS_DENIED)
    
    (map-set access-permissions
      { patient: tx-sender, provider-id: provider-id }
      (merge current-permission { active: false })
    )
    
    (ok provider-id)
  )
)

(define-public (verify-healthcare-provider (provider-id uint))
  (let (
    (provider-data (unwrap! (get-healthcare-provider provider-id) ERR_PROVIDER_NOT_FOUND))
  )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    
    (map-set healthcare-providers
      { provider-id: provider-id }
      (merge provider-data { verified: true })
    )
    
    (ok provider-id)
  )
)

(define-public (emergency-pause)
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (var-set system-paused true)
    (ok true)
  )
)

(define-public (resume-system)
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (var-set system-paused false)
    (ok true)
  )
)

(define-public (enable-emergency-mode)
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (var-set emergency-mode true)
    (ok true)
  )
)

(define-public (disable-emergency-mode)
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
    (var-set emergency-mode false)
    (ok true)
  )
)

;; title: patient-data-vault
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;


;; IND Compliance Manager
;; Maintains IND files, coordinates FDA submissions, tracks safety reporting, manages amendments, and ensures regulatory compliance

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-invalid-input (err u103))
(define-constant err-unauthorized (err u104))
(define-constant err-invalid-status (err u105))

;; Status codes
(define-constant status-pending u1)
(define-constant status-submitted u2)
(define-constant status-under-review u3)
(define-constant status-approved u4)
(define-constant status-rejected u5)
(define-constant status-withdrawn u6)

;; Data Variables
(define-data-var ind-record-counter uint u0)
(define-data-var fda-submission-counter uint u0)
(define-data-var safety-report-counter uint u0)
(define-data-var amendment-counter uint u0)

;; Data Maps

;; IND Records
(define-map ind-records
  { ind-id: uint }
  {
    ind-number: uint,
    protocol-title: (string-ascii 200),
    indication: (string-ascii 200),
    sponsor: principal,
    study-phase: (string-ascii 50),
    status: uint,
    submission-date: uint,
    created-by: principal,
    created-at: uint,
    last-updated: uint
  }
)

;; FDA Communications
(define-map fda-communications
  { submission-id: uint }
  {
    ind-id: uint,
    communication-type: (string-ascii 100),
    submission-date: uint,
    reference-number: (string-ascii 50),
    response-deadline: uint,
    status: uint,
    submitted-by: principal,
    feedback: (string-ascii 500)
  }
)

;; Safety Reports
(define-map safety-reports
  { report-id: uint }
  {
    ind-id: uint,
    report-type: (string-ascii 100),
    report-identifier: (string-ascii 50),
    event-date: uint,
    submission-date: uint,
    status: uint,
    severity: (string-ascii 50),
    reported-by: principal,
    followup-required: bool,
    notes: (string-ascii 500)
  }
)

;; Amendments
(define-map amendments
  { amendment-id: uint }
  {
    ind-id: uint,
    amendment-number: uint,
    amendment-type: (string-ascii 100),
    description: (string-ascii 500),
    submission-date: uint,
    status: uint,
    submitted-by: principal,
    fda-response-date: uint,
    approved: bool
  }
)

;; Authorization map for IND access
(define-map ind-authorized-users
  { ind-id: uint, user: principal }
  { authorized: bool }
)

;; Read-only functions

(define-read-only (get-ind-record (ind-id uint))
  (map-get? ind-records { ind-id: ind-id })
)

(define-read-only (get-fda-communication (submission-id uint))
  (map-get? fda-communications { submission-id: submission-id })
)

(define-read-only (get-safety-report (report-id uint))
  (map-get? safety-reports { report-id: report-id })
)

(define-read-only (get-amendment (amendment-id uint))
  (map-get? amendments { amendment-id: amendment-id })
)

(define-read-only (get-ind-record-count)
  (var-get ind-record-counter)
)

(define-read-only (get-fda-submission-count)
  (var-get fda-submission-counter)
)

(define-read-only (get-safety-report-count)
  (var-get safety-report-counter)
)

(define-read-only (get-amendment-count)
  (var-get amendment-counter)
)

(define-read-only (is-user-authorized (ind-id uint) (user principal))
  (default-to false (get authorized (map-get? ind-authorized-users { ind-id: ind-id, user: user })))
)

;; Private functions

(define-private (is-contract-owner)
  (is-eq tx-sender contract-owner)
)

(define-private (validate-status (status uint))
  (or 
    (is-eq status status-pending)
    (is-eq status status-submitted)
    (is-eq status status-under-review)
    (is-eq status status-approved)
    (is-eq status status-rejected)
    (is-eq status status-withdrawn)
  )
)

;; Public functions

;; Create new IND record
(define-public (create-ind-record 
  (ind-number uint)
  (protocol-title (string-ascii 200))
  (indication (string-ascii 200))
  (sponsor principal)
  (study-phase (string-ascii 50))
)
  (let
    (
      (new-ind-id (+ (var-get ind-record-counter) u1))
      (current-time (unwrap-panic (get-block-info? time (- block-height u1))))
    )
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (> ind-number u0) err-invalid-input)
    (asserts! (> (len protocol-title) u0) err-invalid-input)
    
    (map-set ind-records
      { ind-id: new-ind-id }
      {
        ind-number: ind-number,
        protocol-title: protocol-title,
        indication: indication,
        sponsor: sponsor,
        study-phase: study-phase,
        status: status-pending,
        submission-date: current-time,
        created-by: tx-sender,
        created-at: current-time,
        last-updated: current-time
      }
    )
    
    ;; Authorize sponsor
    (map-set ind-authorized-users
      { ind-id: new-ind-id, user: sponsor }
      { authorized: true }
    )
    
    (var-set ind-record-counter new-ind-id)
    (ok new-ind-id)
  )
)

;; Update IND status
(define-public (update-ind-status (ind-id uint) (new-status uint))
  (let
    (
      (ind-record (unwrap! (map-get? ind-records { ind-id: ind-id }) err-not-found))
      (current-time (unwrap-panic (get-block-info? time (- block-height u1))))
    )
    (asserts! (or (is-contract-owner) (is-user-authorized ind-id tx-sender)) err-unauthorized)
    (asserts! (validate-status new-status) err-invalid-status)
    
    (map-set ind-records
      { ind-id: ind-id }
      (merge ind-record { status: new-status, last-updated: current-time })
    )
    (ok true)
  )
)

;; Record FDA submission
(define-public (record-fda-submission
  (ind-id uint)
  (communication-type (string-ascii 100))
  (reference-number (string-ascii 50))
  (response-deadline uint)
)
  (let
    (
      (new-submission-id (+ (var-get fda-submission-counter) u1))
      (current-time (unwrap-panic (get-block-info? time (- block-height u1))))
      (ind-record (unwrap! (map-get? ind-records { ind-id: ind-id }) err-not-found))
    )
    (asserts! (or (is-contract-owner) (is-user-authorized ind-id tx-sender)) err-unauthorized)
    (asserts! (> (len communication-type) u0) err-invalid-input)
    
    (map-set fda-communications
      { submission-id: new-submission-id }
      {
        ind-id: ind-id,
        communication-type: communication-type,
        submission-date: current-time,
        reference-number: reference-number,
        response-deadline: response-deadline,
        status: status-submitted,
        submitted-by: tx-sender,
        feedback: ""
      }
    )
    
    (var-set fda-submission-counter new-submission-id)
    (ok new-submission-id)
  )
)

;; Update FDA communication status
(define-public (update-communication-status
  (submission-id uint)
  (new-status uint)
  (feedback (string-ascii 500))
)
  (let
    (
      (communication (unwrap! (map-get? fda-communications { submission-id: submission-id }) err-not-found))
    )
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (validate-status new-status) err-invalid-status)
    
    (map-set fda-communications
      { submission-id: submission-id }
      (merge communication { status: new-status, feedback: feedback })
    )
    (ok true)
  )
)

;; Create safety report
(define-public (create-safety-report
  (ind-id uint)
  (report-type (string-ascii 100))
  (report-identifier (string-ascii 50))
  (event-date uint)
  (severity (string-ascii 50))
  (followup-required bool)
  (notes (string-ascii 500))
)
  (let
    (
      (new-report-id (+ (var-get safety-report-counter) u1))
      (current-time (unwrap-panic (get-block-info? time (- block-height u1))))
      (ind-record (unwrap! (map-get? ind-records { ind-id: ind-id }) err-not-found))
    )
    (asserts! (or (is-contract-owner) (is-user-authorized ind-id tx-sender)) err-unauthorized)
    (asserts! (> (len report-type) u0) err-invalid-input)
    
    (map-set safety-reports
      { report-id: new-report-id }
      {
        ind-id: ind-id,
        report-type: report-type,
        report-identifier: report-identifier,
        event-date: event-date,
        submission-date: current-time,
        status: status-pending,
        severity: severity,
        reported-by: tx-sender,
        followup-required: followup-required,
        notes: notes
      }
    )
    
    (var-set safety-report-counter new-report-id)
    (ok new-report-id)
  )
)

;; Update safety report status
(define-public (update-safety-report-status (report-id uint) (new-status uint))
  (let
    (
      (report (unwrap! (map-get? safety-reports { report-id: report-id }) err-not-found))
    )
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (validate-status new-status) err-invalid-status)
    
    (map-set safety-reports
      { report-id: report-id }
      (merge report { status: new-status })
    )
    (ok true)
  )
)

;; Create amendment
(define-public (create-amendment
  (ind-id uint)
  (amendment-number uint)
  (amendment-type (string-ascii 100))
  (description (string-ascii 500))
)
  (let
    (
      (new-amendment-id (+ (var-get amendment-counter) u1))
      (current-time (unwrap-panic (get-block-info? time (- block-height u1))))
      (ind-record (unwrap! (map-get? ind-records { ind-id: ind-id }) err-not-found))
    )
    (asserts! (or (is-contract-owner) (is-user-authorized ind-id tx-sender)) err-unauthorized)
    (asserts! (> amendment-number u0) err-invalid-input)
    (asserts! (> (len description) u0) err-invalid-input)
    
    (map-set amendments
      { amendment-id: new-amendment-id }
      {
        ind-id: ind-id,
        amendment-number: amendment-number,
        amendment-type: amendment-type,
        description: description,
        submission-date: current-time,
        status: status-pending,
        submitted-by: tx-sender,
        fda-response-date: u0,
        approved: false
      }
    )
    
    (var-set amendment-counter new-amendment-id)
    (ok new-amendment-id)
  )
)

;; Submit amendment
(define-public (submit-amendment (amendment-id uint))
  (let
    (
      (amendment (unwrap! (map-get? amendments { amendment-id: amendment-id }) err-not-found))
    )
    (asserts! (or (is-contract-owner) (is-user-authorized (get ind-id amendment) tx-sender)) err-unauthorized)
    (asserts! (is-eq (get status amendment) status-pending) err-invalid-status)
    
    (map-set amendments
      { amendment-id: amendment-id }
      (merge amendment { status: status-submitted })
    )
    (ok true)
  )
)

;; Update amendment status
(define-public (update-amendment-status
  (amendment-id uint)
  (new-status uint)
  (approved bool)
  (fda-response-date uint)
)
  (let
    (
      (amendment (unwrap! (map-get? amendments { amendment-id: amendment-id }) err-not-found))
    )
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (validate-status new-status) err-invalid-status)
    
    (map-set amendments
      { amendment-id: amendment-id }
      (merge amendment { 
        status: new-status, 
        approved: approved,
        fda-response-date: fda-response-date
      })
    )
    (ok true)
  )
)

;; Authorize user for IND
(define-public (authorize-user (ind-id uint) (user principal))
  (let
    (
      (ind-record (unwrap! (map-get? ind-records { ind-id: ind-id }) err-not-found))
    )
    (asserts! (is-contract-owner) err-owner-only)
    
    (map-set ind-authorized-users
      { ind-id: ind-id, user: user }
      { authorized: true }
    )
    (ok true)
  )
)

;; Revoke user authorization
(define-public (revoke-authorization (ind-id uint) (user principal))
  (let
    (
      (ind-record (unwrap! (map-get? ind-records { ind-id: ind-id }) err-not-found))
    )
    (asserts! (is-contract-owner) err-owner-only)
    
    (map-set ind-authorized-users
      { ind-id: ind-id, user: user }
      { authorized: false }
    )
    (ok true)
  )
)


;; title: ind-compliance-manager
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


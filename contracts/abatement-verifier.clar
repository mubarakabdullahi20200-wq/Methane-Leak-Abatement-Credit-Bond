;; Abatement Verifier Contract
;; Repair ticket attestation and post-repair verification
;; Tracks leak repairs from detection through verification

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-TICKET-NOT-FOUND (err u201))
(define-constant ERR-CERTIFICATE-NOT-FOUND (err u202))
(define-constant ERR-INVALID-DETECTION (err u203))
(define-constant ERR-TICKET-ALREADY-COMPLETED (err u204))
(define-constant ERR-INVALID-EMISSION-DATA (err u205))
(define-constant ERR-TICKET-NOT-COMPLETED (err u206))
(define-constant ERR-ALREADY-VERIFIED (err u207))
(define-constant ERR-VERIFICATION-FAILED (err u208))

;; Data Variables
(define-data-var repair-ticket-nonce uint u0)
(define-data-var certificate-nonce uint u0)

;; Data Maps

;; Repair tickets linked to detections
(define-map repair-tickets
  { ticket-id: uint }
  {
    detection-id: uint,
    contractor: principal,
    repair-description: (string-ascii 300),
    pre-repair-rate-grams-per-hour: uint,
    post-repair-rate-grams-per-hour: uint,
    repair-completed-at: uint,
    completed: bool,
    verified: bool
  }
)

;; Detection to ticket mapping
(define-map detection-ticket-map
  { detection-id: uint }
  { ticket-id: uint }
)

;; Abatement certificates
(define-map abatement-certificates
  { certificate-id: uint }
  {
    ticket-id: uint,
    detection-id: uint,
    verifier: principal,
    emission-reduction-grams-per-hour: uint,
    verification-timestamp: uint,
    repair-duration-hours: uint,
    total-emissions-avoided-kg: uint,
    certified: bool
  }
)

;; Ticket to certificate mapping
(define-map ticket-certificate-map
  { ticket-id: uint }
  { certificate-id: uint }
)

;; Authorized verifiers
(define-map authorized-verifiers
  { verifier: principal }
  { authorized: bool, total-verifications: uint }
)

;; Read-only functions

(define-read-only (get-repair-ticket (ticket-id uint))
  (map-get? repair-tickets { ticket-id: ticket-id })
)

(define-read-only (get-ticket-by-detection (detection-id uint))
  (match (map-get? detection-ticket-map { detection-id: detection-id })
    mapping (map-get? repair-tickets { ticket-id: (get ticket-id mapping) })
    none
  )
)

(define-read-only (get-certificate (certificate-id uint))
  (map-get? abatement-certificates { certificate-id: certificate-id })
)

(define-read-only (get-certificate-by-ticket (ticket-id uint))
  (match (map-get? ticket-certificate-map { ticket-id: ticket-id })
    mapping (map-get? abatement-certificates { certificate-id: (get certificate-id mapping) })
    none
  )
)

(define-read-only (get-ticket-count)
  (var-get repair-ticket-nonce)
)

(define-read-only (get-certificate-count)
  (var-get certificate-nonce)
)

(define-read-only (is-verifier-authorized (verifier principal))
  (match (map-get? authorized-verifiers { verifier: verifier })
    verifier-data (get authorized verifier-data)
    false
  )
)

(define-read-only (get-verifier-stats (verifier principal))
  (map-get? authorized-verifiers { verifier: verifier })
)

;; Public functions

;; Authorize a verifier (admin only)
(define-public (authorize-verifier (verifier principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (map-set authorized-verifiers
      { verifier: verifier }
      { authorized: true, total-verifications: u0 }
    )
    (ok true)
  )
)

;; Create repair ticket
(define-public (create-repair-ticket
    (detection-id uint)
    (repair-description (string-ascii 300))
    (pre-repair-rate-grams-per-hour uint)
  )
  (let
    (
      (new-ticket-id (+ (var-get repair-ticket-nonce) u1))
    )
    ;; Validate detection ID exists (simple check - assumes > 0)
    (asserts! (> detection-id u0) ERR-INVALID-DETECTION)
    
    ;; Validate emission rate
    (asserts! (> pre-repair-rate-grams-per-hour u0) ERR-INVALID-EMISSION-DATA)
    
    ;; Create repair ticket
    (map-set repair-tickets
      { ticket-id: new-ticket-id }
      {
        detection-id: detection-id,
        contractor: tx-sender,
        repair-description: repair-description,
        pre-repair-rate-grams-per-hour: pre-repair-rate-grams-per-hour,
        post-repair-rate-grams-per-hour: u0,
        repair-completed-at: u0,
        completed: false,
        verified: false
      }
    )
    
    ;; Map detection to ticket
    (map-set detection-ticket-map
      { detection-id: detection-id }
      { ticket-id: new-ticket-id }
    )
    
    ;; Increment nonce
    (var-set repair-ticket-nonce new-ticket-id)
    
    (ok new-ticket-id)
  )
)

;; Complete repair and attest
(define-public (complete-repair
    (ticket-id uint)
    (post-repair-rate-grams-per-hour uint)
  )
  (let
    (
      (ticket-data (unwrap! (get-repair-ticket ticket-id) ERR-TICKET-NOT-FOUND))
    )
    ;; Only contractor can complete
    (asserts! (is-eq tx-sender (get contractor ticket-data)) ERR-NOT-AUTHORIZED)
    
    ;; Check not already completed
    (asserts! (not (get completed ticket-data)) ERR-TICKET-ALREADY-COMPLETED)
    
    ;; Update ticket
    (map-set repair-tickets
      { ticket-id: ticket-id }
      (merge ticket-data {
        post-repair-rate-grams-per-hour: post-repair-rate-grams-per-hour,
        repair-completed-at: stacks-block-height,
        completed: true
      })
    )
    
    (ok true)
  )
)

;; Verify repair and issue certificate
(define-public (verify-and-certify
    (ticket-id uint)
    (repair-duration-hours uint)
  )
  (let
    (
      (ticket-data (unwrap! (get-repair-ticket ticket-id) ERR-TICKET-NOT-FOUND))
      (new-certificate-id (+ (var-get certificate-nonce) u1))
    )
    ;; Must be authorized verifier
    (asserts! (is-verifier-authorized tx-sender) ERR-NOT-AUTHORIZED)
    
    ;; Ticket must be completed
    (asserts! (get completed ticket-data) ERR-TICKET-NOT-COMPLETED)
    
    ;; Not already verified
    (asserts! (not (get verified ticket-data)) ERR-ALREADY-VERIFIED)
    
    ;; Calculate emission reduction
    (let
      (
        (pre-rate (get pre-repair-rate-grams-per-hour ticket-data))
        (post-rate (get post-repair-rate-grams-per-hour ticket-data))
        (emission-reduction (if (>= pre-rate post-rate) (- pre-rate post-rate) u0))
        (total-avoided-grams (* emission-reduction repair-duration-hours))
        (total-avoided-kg (/ total-avoided-grams u1000))
      )
      ;; Verify actual reduction occurred
      (asserts! (> emission-reduction u0) ERR-VERIFICATION-FAILED)
      
      ;; Issue certificate
      (map-set abatement-certificates
        { certificate-id: new-certificate-id }
        {
          ticket-id: ticket-id,
          detection-id: (get detection-id ticket-data),
          verifier: tx-sender,
          emission-reduction-grams-per-hour: emission-reduction,
          verification-timestamp: stacks-block-height,
          repair-duration-hours: repair-duration-hours,
          total-emissions-avoided-kg: total-avoided-kg,
          certified: true
        }
      )
      
      ;; Map ticket to certificate
      (map-set ticket-certificate-map
        { ticket-id: ticket-id }
        { certificate-id: new-certificate-id }
      )
      
      ;; Mark ticket as verified
      (map-set repair-tickets
        { ticket-id: ticket-id }
        (merge ticket-data { verified: true })
      )
      
      ;; Update verifier stats
      (match (map-get? authorized-verifiers { verifier: tx-sender })
        verifier-data
          (map-set authorized-verifiers
            { verifier: tx-sender }
            (merge verifier-data { total-verifications: (+ (get total-verifications verifier-data) u1) })
          )
        false
      )
      
      ;; Increment nonce
      (var-set certificate-nonce new-certificate-id)
      
      (ok new-certificate-id)
    )
  )
)

;; Revoke verifier authorization (admin only)
(define-public (revoke-verifier (verifier principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (match (map-get? authorized-verifiers { verifier: verifier })
      verifier-data
        (map-set authorized-verifiers
          { verifier: verifier }
          (merge verifier-data { authorized: false })
        )
      false
    )
    (ok true)
  )
)


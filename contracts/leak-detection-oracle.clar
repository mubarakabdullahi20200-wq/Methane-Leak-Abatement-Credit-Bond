;; Leak Detection Oracle Contract
;; Airborne/mobile sensors with plume quantification
;; Records methane leak detections with GPS coordinates and emission rates

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-OPERATOR-EXISTS (err u101))
(define-constant ERR-OPERATOR-NOT-FOUND (err u102))
(define-constant ERR-DETECTION-NOT-FOUND (err u103))
(define-constant ERR-INVALID-COORDINATES (err u104))
(define-constant ERR-INVALID-EMISSION-RATE (err u105))
(define-constant ERR-OPERATOR-INACTIVE (err u106))

;; Data Variables
(define-data-var detection-nonce uint u0)
(define-data-var operator-nonce uint u0)

;; Data Maps

;; Sensor operator registry
(define-map operators
  { operator-id: uint }
  {
    operator-address: principal,
    operator-name: (string-ascii 100),
    equipment-type: (string-ascii 100),
    active: bool,
    total-detections: uint,
    registered-at: uint
  }
)

;; Principal to operator-id mapping
(define-map operator-lookup
  { operator-address: principal }
  { operator-id: uint }
)

;; Detection events
(define-map detections
  { detection-id: uint }
  {
    operator-id: uint,
    latitude: int,
    longitude: int,
    emission-rate-grams-per-hour: uint,
    location-description: (string-ascii 200),
    detection-timestamp: uint,
    verified: bool,
    linked-to-repair: bool
  }
)

;; Read-only functions

(define-read-only (get-operator (operator-id uint))
  (map-get? operators { operator-id: operator-id })
)

(define-read-only (get-operator-by-address (operator-address principal))
  (match (map-get? operator-lookup { operator-address: operator-address })
    lookup (map-get? operators { operator-id: (get operator-id lookup) })
    none
  )
)

(define-read-only (get-detection (detection-id uint))
  (map-get? detections { detection-id: detection-id })
)

(define-read-only (get-detection-count)
  (var-get detection-nonce)
)

(define-read-only (get-operator-count)
  (var-get operator-nonce)
)

(define-read-only (is-operator-active (operator-address principal))
  (match (get-operator-by-address operator-address)
    operator-data (get active operator-data)
    false
  )
)

(define-read-only (get-operator-detection-count (operator-id uint))
  (match (get-operator operator-id)
    operator-data (some (get total-detections operator-data))
    none
  )
)

;; Public functions

;; Register a new sensor operator
(define-public (register-operator (operator-name (string-ascii 100)) (equipment-type (string-ascii 100)))
  (let
    (
      (new-operator-id (+ (var-get operator-nonce) u1))
    )
    ;; Check if operator already registered
    (asserts! (is-none (map-get? operator-lookup { operator-address: tx-sender })) ERR-OPERATOR-EXISTS)
    
    ;; Create operator record
    (map-set operators
      { operator-id: new-operator-id }
      {
        operator-address: tx-sender,
        operator-name: operator-name,
        equipment-type: equipment-type,
        active: true,
        total-detections: u0,
        registered-at: stacks-block-height
      }
    )
    
    ;; Create lookup mapping
    (map-set operator-lookup
      { operator-address: tx-sender }
      { operator-id: new-operator-id }
    )
    
    ;; Increment nonce
    (var-set operator-nonce new-operator-id)
    
    (ok new-operator-id)
  )
)

;; Record a leak detection event
(define-public (record-detection 
    (latitude int)
    (longitude int)
    (emission-rate-grams-per-hour uint)
    (location-description (string-ascii 200))
  )
  (let
    (
      (operator-lookup-result (map-get? operator-lookup { operator-address: tx-sender }))
      (new-detection-id (+ (var-get detection-nonce) u1))
    )
    ;; Verify operator is registered
    (asserts! (is-some operator-lookup-result) ERR-OPERATOR-NOT-FOUND)
    
    (let
      (
        (operator-id (get operator-id (unwrap-panic operator-lookup-result)))
        (operator-data (unwrap-panic (get-operator operator-id)))
      )
      ;; Verify operator is active
      (asserts! (get active operator-data) ERR-OPERATOR-INACTIVE)
      
      ;; Validate coordinates (latitude: -90 to 90, longitude: -180 to 180)
      ;; Using degrees * 1000000 for precision
      (asserts! (and (>= latitude -90000000) (<= latitude 90000000)) ERR-INVALID-COORDINATES)
      (asserts! (and (>= longitude -180000000) (<= longitude 180000000)) ERR-INVALID-COORDINATES)
      
      ;; Validate emission rate (must be positive)
      (asserts! (> emission-rate-grams-per-hour u0) ERR-INVALID-EMISSION-RATE)
      
      ;; Create detection record
      (map-set detections
        { detection-id: new-detection-id }
        {
          operator-id: operator-id,
          latitude: latitude,
          longitude: longitude,
          emission-rate-grams-per-hour: emission-rate-grams-per-hour,
          location-description: location-description,
          detection-timestamp: stacks-block-height,
          verified: true,
          linked-to-repair: false
        }
      )
      
      ;; Update operator detection count
      (map-set operators
        { operator-id: operator-id }
        (merge operator-data { total-detections: (+ (get total-detections operator-data) u1) })
      )
      
      ;; Increment nonce
      (var-set detection-nonce new-detection-id)
      
      (ok new-detection-id)
    )
  )
)

;; Mark detection as linked to repair ticket
(define-public (link-detection-to-repair (detection-id uint))
  (let
    (
      (detection-data (unwrap! (get-detection detection-id) ERR-DETECTION-NOT-FOUND))
    )
    ;; Update detection record
    (map-set detections
      { detection-id: detection-id }
      (merge detection-data { linked-to-repair: true })
    )
    (ok true)
  )
)

;; Admin function to deactivate operator
(define-public (deactivate-operator (operator-id uint))
  (let
    (
      (operator-data (unwrap! (get-operator operator-id) ERR-OPERATOR-NOT-FOUND))
    )
    ;; Only contract owner can deactivate
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    
    ;; Update operator status
    (map-set operators
      { operator-id: operator-id }
      (merge operator-data { active: false })
    )
    (ok true)
  )
)

;; Admin function to reactivate operator
(define-public (reactivate-operator (operator-id uint))
  (let
    (
      (operator-data (unwrap! (get-operator operator-id) ERR-OPERATOR-NOT-FOUND))
    )
    ;; Only contract owner can reactivate
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    
    ;; Update operator status
    (map-set operators
      { operator-id: operator-id }
      (merge operator-data { active: true })
    )
    (ok true)
  )
)

;; title: leak-detection-oracle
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


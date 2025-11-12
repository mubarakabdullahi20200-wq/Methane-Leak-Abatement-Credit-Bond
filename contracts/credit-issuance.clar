;; Credit Issuance Contract
;; CO2e credits minted per verified abatement, pledged to debt service
;; Converts methane abatement to carbon credits for bond coupon reduction

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u300))
(define-constant ERR-CREDIT-NOT-FOUND (err u301))
(define-constant ERR-BOND-NOT-FOUND (err u302))
(define-constant ERR-INVALID-CERTIFICATE (err u303))
(define-constant ERR-CREDIT-ALREADY-ISSUED (err u304))
(define-constant ERR-CREDIT-ALREADY-RETIRED (err u305))
(define-constant ERR-INSUFFICIENT-CREDITS (err u306))
(define-constant ERR-BOND-ALREADY-EXISTS (err u307))

;; Methane Global Warming Potential (100-year)
(define-constant METHANE-GWP-MULTIPLIER u25)

;; Data Variables
(define-data-var credit-nonce uint u0)
(define-data-var bond-nonce uint u0)
(define-data-var total-credits-issued uint u0)
(define-data-var total-credits-retired uint u0)

;; Data Maps

;; Carbon credits
(define-map carbon-credits
  { credit-id: uint }
  {
    certificate-id: uint,
    methane-avoided-kg: uint,
    co2e-tonnes: uint,
    issued-to: principal,
    issued-at: uint,
    bond-id: (optional uint),
    retired: bool,
    retired-at: (optional uint)
  }
)

;; Certificate to credit mapping
(define-map certificate-credit-map
  { certificate-id: uint }
  { credit-id: uint }
)

;; Bond instruments
(define-map bonds
  { bond-id: uint }
  {
    bond-identifier: (string-ascii 100),
    issuer: principal,
    initial-coupon-rate: uint,
    current-coupon-rate: uint,
    pledged-credits: uint,
    coupon-reduction-per-tonne: uint,
    active: bool,
    created-at: uint
  }
)

;; Bond identifier lookup
(define-map bond-lookup
  { bond-identifier: (string-ascii 100) }
  { bond-id: uint }
)

;; Credit balances by principal
(define-map credit-balances
  { holder: principal }
  { balance: uint }
)

;; Read-only functions

(define-read-only (get-credit (credit-id uint))
  (map-get? carbon-credits { credit-id: credit-id })
)

(define-read-only (get-credit-by-certificate (certificate-id uint))
  (match (map-get? certificate-credit-map { certificate-id: certificate-id })
    mapping (map-get? carbon-credits { credit-id: (get credit-id mapping) })
    none
  )
)

(define-read-only (get-bond (bond-id uint))
  (map-get? bonds { bond-id: bond-id })
)

(define-read-only (get-bond-by-identifier (bond-identifier (string-ascii 100)))
  (match (map-get? bond-lookup { bond-identifier: bond-identifier })
    lookup (map-get? bonds { bond-id: (get bond-id lookup) })
    none
  )
)

(define-read-only (get-credit-balance (holder principal))
  (default-to { balance: u0 } (map-get? credit-balances { holder: holder }))
)

(define-read-only (get-total-credits-issued)
  (var-get total-credits-issued)
)

(define-read-only (get-total-credits-retired)
  (var-get total-credits-retired)
)

(define-read-only (get-credit-count)
  (var-get credit-nonce)
)

(define-read-only (get-bond-count)
  (var-get bond-nonce)
)

;; Calculate CO2e from methane kg
(define-read-only (calculate-co2e (methane-kg uint))
  (/ (* methane-kg METHANE-GWP-MULTIPLIER) u1000)
)

;; Public functions

;; Register a bond instrument
(define-public (register-bond
    (bond-identifier (string-ascii 100))
    (initial-coupon-rate uint)
    (coupon-reduction-per-tonne uint)
  )
  (let
    (
      (new-bond-id (+ (var-get bond-nonce) u1))
    )
    ;; Check bond doesn't already exist
    (asserts! (is-none (map-get? bond-lookup { bond-identifier: bond-identifier })) ERR-BOND-ALREADY-EXISTS)
    
    ;; Create bond record
    (map-set bonds
      { bond-id: new-bond-id }
      {
        bond-identifier: bond-identifier,
        issuer: tx-sender,
        initial-coupon-rate: initial-coupon-rate,
        current-coupon-rate: initial-coupon-rate,
        pledged-credits: u0,
        coupon-reduction-per-tonne: coupon-reduction-per-tonne,
        active: true,
        created-at: stacks-block-height
      }
    )
    
    ;; Create lookup
    (map-set bond-lookup
      { bond-identifier: bond-identifier }
      { bond-id: new-bond-id }
    )
    
    ;; Increment nonce
    (var-set bond-nonce new-bond-id)
    
    (ok new-bond-id)
  )
)

;; Issue carbon credits from verified abatement
(define-public (mint-credits
    (certificate-id uint)
    (methane-avoided-kg uint)
    (bond-identifier (string-ascii 100))
  )
  (let
    (
      (new-credit-id (+ (var-get credit-nonce) u1))
      (co2e-tonnes (calculate-co2e methane-avoided-kg))
      (bond-lookup-result (map-get? bond-lookup { bond-identifier: bond-identifier }))
    )
    ;; Validate certificate hasn't been used
    (asserts! (is-none (map-get? certificate-credit-map { certificate-id: certificate-id })) ERR-CREDIT-ALREADY-ISSUED)
    
    ;; Validate bond exists
    (asserts! (is-some bond-lookup-result) ERR-BOND-NOT-FOUND)
    
    (let
      (
        (bond-id (get bond-id (unwrap-panic bond-lookup-result)))
        (bond-data (unwrap-panic (get-bond bond-id)))
      )
      ;; Create credit record
      (map-set carbon-credits
        { credit-id: new-credit-id }
        {
          certificate-id: certificate-id,
          methane-avoided-kg: methane-avoided-kg,
          co2e-tonnes: co2e-tonnes,
          issued-to: tx-sender,
          issued-at: stacks-block-height,
          bond-id: (some bond-id),
          retired: false,
          retired-at: none
        }
      )
      
      ;; Map certificate to credit
      (map-set certificate-credit-map
        { certificate-id: certificate-id }
        { credit-id: new-credit-id }
      )
      
      ;; Update credit balance
      (let
        (
          (current-balance (get balance (get-credit-balance tx-sender)))
        )
        (map-set credit-balances
          { holder: tx-sender }
          { balance: (+ current-balance co2e-tonnes) }
        )
      )
      
      ;; Update bond pledged credits
      (map-set bonds
        { bond-id: bond-id }
        (merge bond-data { pledged-credits: (+ (get pledged-credits bond-data) co2e-tonnes) })
      )
      
      ;; Update totals
      (var-set total-credits-issued (+ (var-get total-credits-issued) co2e-tonnes))
      (var-set credit-nonce new-credit-id)
      
      (ok new-credit-id)
    )
  )
)

;; Retire credits and apply coupon reduction
(define-public (retire-credits-for-coupon-reduction (credit-id uint))
  (let
    (
      (credit-data (unwrap! (get-credit credit-id) ERR-CREDIT-NOT-FOUND))
    )
    ;; Only credit holder can retire
    (asserts! (is-eq tx-sender (get issued-to credit-data)) ERR-NOT-AUTHORIZED)
    
    ;; Check not already retired
    (asserts! (not (get retired credit-data)) ERR-CREDIT-ALREADY-RETIRED)
    
    (let
      (
        (bond-id (unwrap! (get bond-id credit-data) ERR-BOND-NOT-FOUND))
        (bond-data (unwrap! (get-bond bond-id) ERR-BOND-NOT-FOUND))
        (co2e-tonnes (get co2e-tonnes credit-data))
        (coupon-reduction (* co2e-tonnes (get coupon-reduction-per-tonne bond-data)))
        (new-coupon-rate (if (>= (get current-coupon-rate bond-data) coupon-reduction)
                           (- (get current-coupon-rate bond-data) coupon-reduction)
                           u0))
      )
      ;; Mark credit as retired
      (map-set carbon-credits
        { credit-id: credit-id }
        (merge credit-data {
          retired: true,
          retired-at: (some stacks-block-height)
        })
      )
      
      ;; Update credit balance
      (let
        (
          (current-balance (get balance (get-credit-balance tx-sender)))
        )
        (asserts! (>= current-balance co2e-tonnes) ERR-INSUFFICIENT-CREDITS)
        (map-set credit-balances
          { holder: tx-sender }
          { balance: (- current-balance co2e-tonnes) }
        )
      )
      
      ;; Update bond coupon rate
      (map-set bonds
        { bond-id: bond-id }
        (merge bond-data { current-coupon-rate: new-coupon-rate })
      )
      
      ;; Update total retired
      (var-set total-credits-retired (+ (var-get total-credits-retired) co2e-tonnes))
      
      (ok { new-coupon-rate: new-coupon-rate, credits-retired: co2e-tonnes })
    )
  )
)

;; Admin function to deactivate bond
(define-public (deactivate-bond (bond-id uint))
  (let
    (
      (bond-data (unwrap! (get-bond bond-id) ERR-BOND-NOT-FOUND))
    )
    ;; Only contract owner can deactivate
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    
    ;; Update bond status
    (map-set bonds
      { bond-id: bond-id }
      (merge bond-data { active: false })
    )
    (ok true)
  )
)


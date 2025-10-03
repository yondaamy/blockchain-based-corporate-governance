;; shareholder-registry
;; Smart contract to register shareholders and their voting rights in corporate governance

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_ALREADY_REGISTERED (err u101))
(define-constant ERR_NOT_REGISTERED (err u102))
(define-constant ERR_INVALID_AMOUNT (err u103))
(define-constant ERR_INSUFFICIENT_SHARES (err u104))
(define-constant ERR_TRANSFER_FAILED (err u105))
(define-constant ERR_INVALID_ADDRESS (err u106))
(define-constant ERR_SAME_ADDRESS (err u107))

;; Data maps and variables
(define-map shareholders
  { address: principal }
  { 
    shares: uint,
    registered-at: uint,
    active: bool,
    voting-power: uint
  }
)

(define-map shareholder-list
  { index: uint }
  { address: principal }
)

(define-data-var total-shareholders uint u0)
(define-data-var total-shares uint u0)
(define-data-var registration-enabled bool true)
(define-data-var minimum-shares uint u1)

;; Private functions
(define-private (is-contract-owner (sender principal))
  (is-eq sender CONTRACT_OWNER)
)

(define-private (is-valid-address (address principal))
  (not (is-eq address 'SP000000000000000000002Q6VF78))
)

(define-private (calculate-voting-power (shares uint))
  ;; Simple 1:1 voting power ratio
  shares
)

(define-private (update-shareholder-index (address principal))
  (let 
    (
      (current-count (var-get total-shareholders))
    )
    (map-set shareholder-list
      { index: current-count }
      { address: address }
    )
    (var-set total-shareholders (+ current-count u1))
  )
)

(define-private (remove-from-index (target-address principal))
  (let
    (
      (total-count (var-get total-shareholders))
    )
    (if (> total-count u0)
      (begin
        (var-set total-shareholders (- total-count u1))
        true
      )
      false
    )
  )
)

;; Public functions
(define-public (register-shareholder (shares uint))
  (let 
    (
      (sender tx-sender)
      (current-block-height stacks-block-height)
      (min-shares (var-get minimum-shares))
    )
    (asserts! (var-get registration-enabled) ERR_UNAUTHORIZED)
    (asserts! (is-valid-address sender) ERR_INVALID_ADDRESS)
    (asserts! (>= shares min-shares) ERR_INVALID_AMOUNT)
    (asserts! (is-none (map-get? shareholders { address: sender })) ERR_ALREADY_REGISTERED)
    
    (let
      (
        (voting-power (calculate-voting-power shares))
      )
      (map-set shareholders
        { address: sender }
        {
          shares: shares,
          registered-at: current-block-height,
          active: true,
          voting-power: voting-power
        }
      )
      
      (update-shareholder-index sender)
      (var-set total-shares (+ (var-get total-shares) shares))
      
      (ok { 
        address: sender,
        shares: shares,
        voting-power: voting-power
      })
    )
  )
)

(define-public (update-shares (target-address principal) (new-shares uint))
  (begin
    (asserts! (is-contract-owner tx-sender) ERR_UNAUTHORIZED)
    (asserts! (>= new-shares (var-get minimum-shares)) ERR_INVALID_AMOUNT)
    
    (match (map-get? shareholders { address: target-address })
      shareholder-data
      (let
        (
          (old-shares (get shares shareholder-data))
          (new-voting-power (calculate-voting-power new-shares))
        )
        (map-set shareholders
          { address: target-address }
          (merge shareholder-data {
            shares: new-shares,
            voting-power: new-voting-power
          })
        )
        
        (var-set total-shares (+ (- (var-get total-shares) old-shares) new-shares))
        
        (ok {
          address: target-address,
          old-shares: old-shares,
          new-shares: new-shares,
          voting-power: new-voting-power
        })
      )
      ERR_NOT_REGISTERED
    )
  )
)

(define-public (transfer-shares (from principal) (to principal) (amount uint))
  (begin
    (asserts! (is-eq tx-sender from) ERR_UNAUTHORIZED)
    (asserts! (is-valid-address to) ERR_INVALID_ADDRESS)
    (asserts! (not (is-eq from to)) ERR_SAME_ADDRESS)
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    
    (match (map-get? shareholders { address: from })
      from-data
      (begin
        (asserts! (>= (get shares from-data) amount) ERR_INSUFFICIENT_SHARES)
        (asserts! (get active from-data) ERR_UNAUTHORIZED)
        
        (let
          (
            (remaining-shares (- (get shares from-data) amount))
            (remaining-voting-power (calculate-voting-power remaining-shares))
          )
          ;; Update sender's shares
          (map-set shareholders
            { address: from }
            (merge from-data {
              shares: remaining-shares,
              voting-power: remaining-voting-power
            })
          )
          
          ;; Update or create recipient's shares
          (match (map-get? shareholders { address: to })
            to-data
            (let
              (
                (new-shares (+ (get shares to-data) amount))
                (new-voting-power (calculate-voting-power new-shares))
              )
              (map-set shareholders
                { address: to }
                (merge to-data {
                  shares: new-shares,
                  voting-power: new-voting-power
                })
              )
            )
            ;; Register new shareholder if not exists
            (begin
              (let
                (
                  (voting-power (calculate-voting-power amount))
                )
                (map-set shareholders
                  { address: to }
                  {
                    shares: amount,
                    registered-at: stacks-block-height,
                    active: true,
                    voting-power: voting-power
                  }
                )
                (update-shareholder-index to)
              )
            )
          )
          
          (ok {
            from: from,
            to: to,
            amount: amount,
            remaining-shares: remaining-shares
          })
        )
      )
      ERR_NOT_REGISTERED
    )
  )
)

(define-public (deactivate-shareholder (target-address principal))
  (begin
    (asserts! (is-contract-owner tx-sender) ERR_UNAUTHORIZED)
    
    (match (map-get? shareholders { address: target-address })
      shareholder-data
      (begin
        (map-set shareholders
          { address: target-address }
          (merge shareholder-data { active: false })
        )
        (ok { address: target-address, status: "deactivated" })
      )
      ERR_NOT_REGISTERED
    )
  )
)

(define-public (reactivate-shareholder (target-address principal))
  (begin
    (asserts! (is-contract-owner tx-sender) ERR_UNAUTHORIZED)
    
    (match (map-get? shareholders { address: target-address })
      shareholder-data
      (begin
        (map-set shareholders
          { address: target-address }
          (merge shareholder-data { active: true })
        )
        (ok { address: target-address, status: "reactivated" })
      )
      ERR_NOT_REGISTERED
    )
  )
)

(define-public (set-minimum-shares (new-minimum uint))
  (begin
    (asserts! (is-contract-owner tx-sender) ERR_UNAUTHORIZED)
    (var-set minimum-shares new-minimum)
    (ok new-minimum)
  )
)

(define-public (toggle-registration)
  (begin
    (asserts! (is-contract-owner tx-sender) ERR_UNAUTHORIZED)
    (let
      (
        (current-status (var-get registration-enabled))
      )
      (var-set registration-enabled (not current-status))
      (ok (not current-status))
    )
  )
)

;; Read-only functions
(define-read-only (get-shareholder (address principal))
  (map-get? shareholders { address: address })
)

(define-read-only (get-shareholder-by-index (index uint))
  (match (map-get? shareholder-list { index: index })
    entry
    (get-shareholder (get address entry))
    none
  )
)

(define-read-only (is-registered (address principal))
  (is-some (map-get? shareholders { address: address }))
)

(define-read-only (is-active-shareholder (address principal))
  (match (map-get? shareholders { address: address })
    shareholder-data
    (get active shareholder-data)
    false
  )
)

(define-read-only (get-voting-power (address principal))
  (match (map-get? shareholders { address: address })
    shareholder-data
    (if (get active shareholder-data)
      (some (get voting-power shareholder-data))
      none
    )
    none
  )
)

(define-read-only (get-total-shareholders)
  (var-get total-shareholders)
)

(define-read-only (get-total-shares)
  (var-get total-shares)
)

(define-read-only (get-minimum-shares)
  (var-get minimum-shares)
)

(define-read-only (is-registration-enabled)
  (var-get registration-enabled)
)

(define-read-only (get-contract-owner)
  CONTRACT_OWNER
)

;; Insurance Pool Contract
;; Manages premium collection, pool funds, and member management

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_POOL_NOT_FOUND (err u101))
(define-constant ERR_INSUFFICIENT_FUNDS (err u102))
(define-constant ERR_ALREADY_MEMBER (err u103))
(define-constant ERR_NOT_MEMBER (err u104))
(define-constant ERR_INVALID_AMOUNT (err u105))

;; Data Variables
(define-data-var pool-counter uint u0)

;; Data Maps
(define-map insurance-pools
  { pool-id: uint }
  {
    name: (string-ascii 50),
    description: (string-ascii 200),
    premium-amount: uint,
    total-funds: uint,
    member-count: uint,
    active: bool,
    creator: principal
  }
)

(define-map pool-members
  { pool-id: uint, member: principal }
  {
    premium-paid: uint,
    last-payment: uint,
    active: bool
  }
)

(define-map member-pools
  { member: principal }
  { pool-ids: (list 10 uint) }
)

;; Public Functions

;; Create a new insurance pool
(define-public (create-pool (name (string-ascii 50)) (description (string-ascii 200)) (premium-amount uint))
  (let ((pool-id (+ (var-get pool-counter) u1)))
    (asserts! (> premium-amount u0) ERR_INVALID_AMOUNT)
    (map-set insurance-pools
      { pool-id: pool-id }
      {
        name: name,
        description: description,
        premium-amount: premium-amount,
        total-funds: u0,
        member-count: u0,
        active: true,
        creator: tx-sender
      }
    )
    (var-set pool-counter pool-id)
    (ok pool-id)
  )
)

;; Join an insurance pool
(define-public (join-pool (pool-id uint))
  (let ((pool (unwrap! (map-get? insurance-pools { pool-id: pool-id }) ERR_POOL_NOT_FOUND)))
    (asserts! (get active pool) ERR_POOL_NOT_FOUND)
    (asserts! (is-none (map-get? pool-members { pool-id: pool-id, member: tx-sender })) ERR_ALREADY_MEMBER)
    
    (map-set pool-members
      { pool-id: pool-id, member: tx-sender }
      {
        premium-paid: u0,
        last-payment: u0,
        active: true
      }
    )
    
    (map-set insurance-pools
      { pool-id: pool-id }
      (merge pool { member-count: (+ (get member-count pool) u1) })
    )
    
    (ok true)
  )
)

;; Pay premium to pool
(define-public (pay-premium (pool-id uint) (amount uint))
  (let (
    (pool (unwrap! (map-get? insurance-pools { pool-id: pool-id }) ERR_POOL_NOT_FOUND))
    (member-info (unwrap! (map-get? pool-members { pool-id: pool-id, member: tx-sender }) ERR_NOT_MEMBER))
  )
    (asserts! (get active pool) ERR_POOL_NOT_FOUND)
    (asserts! (get active member-info) ERR_NOT_MEMBER)
    (asserts! (>= amount (get premium-amount pool)) ERR_INVALID_AMOUNT)
    
    ;; Transfer STX to contract
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    
    ;; Update member payment info
    (map-set pool-members
      { pool-id: pool-id, member: tx-sender }
      (merge member-info {
        premium-paid: (+ (get premium-paid member-info) amount),
        last-payment: stacks-block-height
      })
    )
    
    ;; Update pool total funds
    (map-set insurance-pools
      { pool-id: pool-id }
      (merge pool { total-funds: (+ (get total-funds pool) amount) })
    )
    
    (ok true)
  )
)

;; Read-only functions

;; Get pool information
(define-read-only (get-pool-info (pool-id uint))
  (map-get? insurance-pools { pool-id: pool-id })
)

;; Get member information for a pool
(define-read-only (get-member-info (pool-id uint) (member principal))
  (map-get? pool-members { pool-id: pool-id, member: member })
)

;; Check if user is member of pool
(define-read-only (is-pool-member (pool-id uint) (member principal))
  (is-some (map-get? pool-members { pool-id: pool-id, member: member }))
)

;; Get total number of pools
(define-read-only (get-pool-count)
  (var-get pool-counter)
)
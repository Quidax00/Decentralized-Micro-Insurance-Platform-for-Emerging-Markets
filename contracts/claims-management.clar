;; Claims Management Contract
;; Handles claim submission, validation, and payout processing

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_CLAIM_NOT_FOUND (err u201))
(define-constant ERR_INVALID_AMOUNT (err u202))
(define-constant ERR_CLAIM_ALREADY_EXISTS (err u203))
(define-constant ERR_INVALID_STATUS (err u204))
(define-constant ERR_INSUFFICIENT_POOL_FUNDS (err u205))
(define-constant ERR_NOT_POOL_MEMBER (err u206))

;; Claim Status Constants
(define-constant STATUS_PENDING u0)
(define-constant STATUS_APPROVED u1)
(define-constant STATUS_REJECTED u2)
(define-constant STATUS_PAID u3)

;; Data Variables
(define-data-var claim-counter uint u0)

;; Data Maps
(define-map claims
  { claim-id: uint }
  {
    pool-id: uint,
    claimant: principal,
    amount: uint,
    description: (string-ascii 500),
    evidence-hash: (string-ascii 64),
    status: uint,
    votes-for: uint,
    votes-against: uint,
    created-at: uint,
    processed-at: (optional uint)
  }
)

(define-map claim-votes
  { claim-id: uint, voter: principal }
  { vote: bool, voted-at: uint }
)

;; Public Functions

;; Submit a new claim
(define-public (submit-claim 
  (pool-id uint) 
  (amount uint) 
  (description (string-ascii 500)) 
  (evidence-hash (string-ascii 64))
  (pool-contract principal)
)
  (let ((claim-id (+ (var-get claim-counter) u1)))
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    
    ;; Verify claimant is pool member
    (asserts! (unwrap! (contract-call? pool-contract is-pool-member pool-id tx-sender) ERR_NOT_POOL_MEMBER) ERR_NOT_POOL_MEMBER)
    
    (map-set claims
      { claim-id: claim-id }
      {
        pool-id: pool-id,
        claimant: tx-sender,
        amount: amount,
        description: description,
        evidence-hash: evidence-hash,
        status: STATUS_PENDING,
        votes-for: u0,
        votes-against: u0,
        created-at: stacks-block-height,
        processed-at: none
      }
    )
    
    (var-set claim-counter claim-id)
    (ok claim-id)
  )
)

;; Vote on a claim (for governance members)
(define-public (vote-on-claim (claim-id uint) (vote bool) (pool-contract principal))
  (let (
    (claim (unwrap! (map-get? claims { claim-id: claim-id }) ERR_CLAIM_NOT_FOUND))
    (existing-vote (map-get? claim-votes { claim-id: claim-id, voter: tx-sender }))
  )
    (asserts! (is-eq (get status claim) STATUS_PENDING) ERR_INVALID_STATUS)
    
    ;; Verify voter is pool member
    (asserts! (unwrap! (contract-call? pool-contract is-pool-member (get pool-id claim) tx-sender) ERR_NOT_POOL_MEMBER) ERR_NOT_POOL_MEMBER)
    
    ;; Record vote if not already voted
    (asserts! (is-none existing-vote) ERR_UNAUTHORIZED)
    
    (map-set claim-votes
      { claim-id: claim-id, voter: tx-sender }
      { vote: vote, voted-at: stacks-block-height }
    )
    
    ;; Update vote counts
    (if vote
      (map-set claims
        { claim-id: claim-id }
        (merge claim { votes-for: (+ (get votes-for claim) u1) })
      )
      (map-set claims
        { claim-id: claim-id }
        (merge claim { votes-against: (+ (get votes-against claim) u1) })
      )
    )
    
    (ok true)
  )
)

;; Process claim (approve/reject based on votes)
(define-public (process-claim (claim-id uint) (pool-contract principal))
  (let (
    (claim (unwrap! (map-get? claims { claim-id: claim-id }) ERR_CLAIM_NOT_FOUND))
    (pool-info (unwrap! (contract-call? pool-contract get-pool-info (get pool-id claim)) ERR_CLAIM_NOT_FOUND))
  )
    (asserts! (is-eq (get status claim) STATUS_PENDING) ERR_INVALID_STATUS)
    
    ;; Simple majority voting (can be enhanced with quorum requirements)
    (let ((total-votes (+ (get votes-for claim) (get votes-against claim))))
      (asserts! (> total-votes u0) ERR_INVALID_STATUS)
      
      (if (> (get votes-for claim) (get votes-against claim))
        ;; Approve claim
        (begin
          (asserts! (>= (get total-funds pool-info) (get amount claim)) ERR_INSUFFICIENT_POOL_FUNDS)
          (map-set claims
            { claim-id: claim-id }
            (merge claim { 
              status: STATUS_APPROVED,
              processed-at: (some stacks-block-height)
            })
          )
          (ok true)
        )
        ;; Reject claim
        (begin
          (map-set claims
            { claim-id: claim-id }
            (merge claim { 
              status: STATUS_REJECTED,
              processed-at: (some stacks-block-height)
            })
          )
          (ok false)
        )
      )
    )
  )
)

;; Payout approved claim
(define-public (payout-claim (claim-id uint))
  (let ((claim (unwrap! (map-get? claims { claim-id: claim-id }) ERR_CLAIM_NOT_FOUND)))
    (asserts! (is-eq (get status claim) STATUS_APPROVED) ERR_INVALID_STATUS)
    (asserts! (is-eq tx-sender (get claimant claim)) ERR_UNAUTHORIZED)
    
    ;; Transfer funds to claimant
    (try! (as-contract (stx-transfer? (get amount claim) tx-sender (get claimant claim))))
    
    ;; Update claim status
    (map-set claims
      { claim-id: claim-id }
      (merge claim { status: STATUS_PAID })
    )
    
    (ok true)
  )
)

;; Read-only functions

;; Get claim information
(define-read-only (get-claim-info (claim-id uint))
  (map-get? claims { claim-id: claim-id })
)

;; Get vote information
(define-read-only (get-vote-info (claim-id uint) (voter principal))
  (map-get? claim-votes { claim-id: claim-id, voter: voter })
)

;; Get total number of claims
(define-read-only (get-claim-count)
  (var-get claim-counter)
)

;; Check claim status
(define-read-only (get-claim-status (claim-id uint))
  (match (map-get? claims { claim-id: claim-id })
    claim (ok (get status claim))
    ERR_CLAIM_NOT_FOUND
  )
)

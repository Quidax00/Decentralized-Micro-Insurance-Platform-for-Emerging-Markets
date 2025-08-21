;; Governance Contract
;; Manages community voting, multi-sig approvals, and governance decisions

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u300))
(define-constant ERR_PROPOSAL_NOT_FOUND (err u301))
(define-constant ERR_INVALID_VOTING_PERIOD (err u302))
(define-constant ERR_VOTING_ENDED (err u303))
(define-constant ERR_VOTING_ACTIVE (err u304))
(define-constant ERR_ALREADY_VOTED (err u305))
(define-constant ERR_NOT_COMMITTEE_MEMBER (err u306))
(define-constant ERR_INVALID_THRESHOLD (err u307))

;; Proposal Types
(define-constant PROPOSAL_TYPE_PARAMETER_CHANGE u0)
(define-constant PROPOSAL_TYPE_COMMITTEE_CHANGE u1)
(define-constant PROPOSAL_TYPE_EMERGENCY_ACTION u2)

;; Data Variables
(define-data-var proposal-counter uint u0)
(define-data-var voting-period uint u1440) ;; ~10 days in blocks (assuming 10 min blocks)
(define-data-var committee-threshold uint u3) ;; Minimum committee members for quorum

;; Data Maps
(define-map proposals
  { proposal-id: uint }
  {
    title: (string-ascii 100),
    description: (string-ascii 500),
    proposal-type: uint,
    proposer: principal,
    votes-for: uint,
    votes-against: uint,
    start-block: uint,
    end-block: uint,
    executed: bool,
    pool-id: (optional uint)
  }
)

(define-map proposal-votes
  { proposal-id: uint, voter: principal }
  { vote: bool, voting-power: uint, voted-at: uint }
)

(define-map committee-members
  { pool-id: uint, member: principal }
  { 
    active: bool,
    appointed-at: uint,
    voting-power: uint
  }
)

(define-map pool-committees
  { pool-id: uint }
  {
    member-count: uint,
    threshold: uint,
    active: bool
  }
)

;; Multi-signature data
(define-map multisig-transactions
  { tx-id: uint }
  {
    pool-id: uint,
    action: (string-ascii 100),
    target: principal,
    amount: uint,
    signatures: uint,
    required-signatures: uint,
    executed: bool,
    created-at: uint
  }
)

(define-map multisig-signatures
  { tx-id: uint, signer: principal }
  { signed-at: uint }
)

(define-data-var multisig-counter uint u0)

;; Public Functions

;; Initialize committee for a pool
(define-public (initialize-committee (pool-id uint) (threshold uint))
  (begin
    (asserts! (> threshold u0) ERR_INVALID_THRESHOLD)
    (map-set pool-committees
      { pool-id: pool-id }
      {
        member-count: u0,
        threshold: threshold,
        active: true
      }
    )
    (ok true)
  )
)

;; Add committee member
(define-public (add-committee-member (pool-id uint) (member principal) (voting-power uint))
  (let ((committee (unwrap! (map-get? pool-committees { pool-id: pool-id }) ERR_PROPOSAL_NOT_FOUND)))
    (asserts! (get active committee) ERR_UNAUTHORIZED)
    
    (map-set committee-members
      { pool-id: pool-id, member: member }
      {
        active: true,
        appointed-at: stacks-block-height,
        voting-power: voting-power
      }
    )
    
    (map-set pool-committees
      { pool-id: pool-id }
      (merge committee { member-count: (+ (get member-count committee) u1) })
    )
    
    (ok true)
  )
)

;; Create a governance proposal
(define-public (create-proposal 
  (title (string-ascii 100))
  (description (string-ascii 500))
  (proposal-type uint)
  (pool-id (optional uint))
)
  (let (
    (proposal-id (+ (var-get proposal-counter) u1))
    (end-block (+ stacks-block-height (var-get voting-period)))
  )
    (map-set proposals
      { proposal-id: proposal-id }
      {
        title: title,
        description: description,
        proposal-type: proposal-type,
        proposer: tx-sender,
        votes-for: u0,
        votes-against: u0,
        start-block: stacks-block-height,
        end-block: end-block,
        executed: false,
        pool-id: pool-id
      }
    )
    
    (var-set proposal-counter proposal-id)
    (ok proposal-id)
  )
)

;; Vote on a proposal
(define-public (vote-on-proposal (proposal-id uint) (vote bool) (pool-id uint))
  (let (
    (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR_PROPOSAL_NOT_FOUND))
    (committee-member (unwrap! (map-get? committee-members { pool-id: pool-id, member: tx-sender }) ERR_NOT_COMMITTEE_MEMBER))
    (existing-vote (map-get? proposal-votes { proposal-id: proposal-id, voter: tx-sender }))
  )
    (asserts! (get active committee-member) ERR_NOT_COMMITTEE_MEMBER)
    (asserts! (<= stacks-block-height (get end-block proposal)) ERR_VOTING_ENDED)
    (asserts! (is-none existing-vote) ERR_ALREADY_VOTED)
    
    (let ((voting-power (get voting-power committee-member)))
      (map-set proposal-votes
        { proposal-id: proposal-id, voter: tx-sender }
        { 
          vote: vote, 
          voting-power: voting-power,
          voted-at: stacks-block-height 
        }
      )
      
      ;; Update vote counts
      (if vote
        (map-set proposals
          { proposal-id: proposal-id }
          (merge proposal { votes-for: (+ (get votes-for proposal) voting-power) })
        )
        (map-set proposals
          { proposal-id: proposal-id }
          (merge proposal { votes-against: (+ (get votes-against proposal) voting-power) })
        )
      )
      
      (ok true)
    )
  )
)

;; Execute approved proposal
(define-public (execute-proposal (proposal-id uint))
  (let ((proposal (unwrap! (map-get? proposals { proposal-id: proposal-id }) ERR_PROPOSAL_NOT_FOUND)))
    (asserts! (> stacks-block-height (get end-block proposal)) ERR_VOTING_ACTIVE)
    (asserts! (not (get executed proposal)) ERR_UNAUTHORIZED)
    (asserts! (> (get votes-for proposal) (get votes-against proposal)) ERR_UNAUTHORIZED)
    
    ;; Mark as executed
    (map-set proposals
      { proposal-id: proposal-id }
      (merge proposal { executed: true })
    )
    
    (ok true)
  )
)

;; Create multisig transaction
(define-public (create-multisig-transaction 
  (pool-id uint)
  (action (string-ascii 100))
  (target principal)
  (amount uint)
)
  (let (
    (tx-id (+ (var-get multisig-counter) u1))
    (committee (unwrap! (map-get? pool-committees { pool-id: pool-id }) ERR_PROPOSAL_NOT_FOUND))
  )
    (asserts! (is-some (map-get? committee-members { pool-id: pool-id, member: tx-sender })) ERR_NOT_COMMITTEE_MEMBER)
    
    (map-set multisig-transactions
      { tx-id: tx-id }
      {
        pool-id: pool-id,
        action: action,
        target: target,
        amount: amount,
        signatures: u0,
        required-signatures: (get threshold committee),
        executed: false,
        created-at: stacks-block-height
      }
    )
    
    (var-set multisig-counter tx-id)
    (ok tx-id)
  )
)

;; Sign multisig transaction
(define-public (sign-multisig-transaction (tx-id uint))
  (let (
    (multisig-tx (unwrap! (map-get? multisig-transactions { tx-id: tx-id }) ERR_PROPOSAL_NOT_FOUND))
    (existing-signature (map-get? multisig-signatures { tx-id: tx-id, signer: tx-sender }))
  )
    (asserts! (not (get executed multisig-tx)) ERR_UNAUTHORIZED)
    (asserts! (is-some (map-get? committee-members { pool-id: (get pool-id multisig-tx), member: tx-sender })) ERR_NOT_COMMITTEE_MEMBER)
    (asserts! (is-none existing-signature) ERR_ALREADY_VOTED)
    
    (map-set multisig-signatures
      { tx-id: tx-id, signer: tx-sender }
      { signed-at: stacks-block-height }
    )
    
    (map-set multisig-transactions
      { tx-id: tx-id }
      (merge multisig-tx { signatures: (+ (get signatures multisig-tx) u1) })
    )
    
    (ok true)
  )
)

;; Read-only functions

;; Get proposal information
(define-read-only (get-proposal-info (proposal-id uint))
  (map-get? proposals { proposal-id: proposal-id })
)

;; Get committee member info
(define-read-only (get-committee-member-info (pool-id uint) (member principal))
  (map-get? committee-members { pool-id: pool-id, member: member })
)

;; Get multisig transaction info
(define-read-only (get-multisig-info (tx-id uint))
  (map-get? multisig-transactions { tx-id: tx-id })
)

;; Check if proposal can be executed
(define-read-only (can-execute-proposal (proposal-id uint))
  (match (map-get? proposals { proposal-id: proposal-id })
    proposal (and 
      (> stacks-block-height (get end-block proposal))
      (not (get executed proposal))
      (> (get votes-for proposal) (get votes-against proposal))
    )
    false
  )
)

;; Get proposal count
(define-read-only (get-proposal-count)
  (var-get proposal-counter)
)

;; Check if address is committee member
(define-read-only (is-committee-member (pool-id uint) (member principal))
  (is-some (map-get? committee-members { pool-id: pool-id, member: member }))
)

;; Get voting period
(define-read-only (get-voting-period)
  (var-get voting-period)
)
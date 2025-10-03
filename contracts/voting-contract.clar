;; voting-contract
;; Smart contract to manage proposals and shareholder votes in corporate governance

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_PROPOSAL_NOT_FOUND (err u201))
(define-constant ERR_ALREADY_VOTED (err u202))
(define-constant ERR_VOTING_CLOSED (err u203))
(define-constant ERR_INVALID_PROPOSAL (err u204))
(define-constant ERR_NOT_SHAREHOLDER (err u205))
(define-constant ERR_INACTIVE_SHAREHOLDER (err u206))
(define-constant ERR_INVALID_DURATION (err u207))
(define-constant ERR_EMPTY_DESCRIPTION (err u208))

;; Proposal status constants
(define-constant STATUS_ACTIVE u1)
(define-constant STATUS_PASSED u2)
(define-constant STATUS_FAILED u3)
(define-constant STATUS_CANCELLED u4)

;; Data maps and variables
(define-map proposals
  { proposal-id: uint }
  {
    title: (string-ascii 256),
    description: (string-ascii 1024),
    proposer: principal,
    created-at: uint,
    voting-end: uint,
    status: uint,
    yes-votes: uint,
    no-votes: uint,
    total-voting-power: uint,
    minimum-quorum: uint
  }
)

(define-map votes
  { proposal-id: uint, voter: principal }
  {
    vote: bool,
    voting-power: uint,
    voted-at: uint
  }
)

(define-map proposal-voters
  { proposal-id: uint }
  { voter-count: uint }
)

(define-data-var next-proposal-id uint u1)
(define-data-var voting-enabled bool true)
(define-data-var default-voting-period uint u1008) ;; ~1 week in blocks
(define-data-var default-minimum-quorum uint u5000) ;; 50% in basis points

;; Private functions
(define-private (is-contract-owner (sender principal))
  (is-eq sender CONTRACT_OWNER)
)

(define-private (is-valid-string (str (string-ascii 256)))
  (> (len str) u0)
)

(define-private (calculate-quorum-percentage (yes-votes uint) (no-votes uint) (total-power uint))
  (if (> total-power u0)
    (/ (* (+ yes-votes no-votes) u10000) total-power)
    u0
  )
)

(define-private (has-proposal-passed (proposal-id uint))
  (match (map-get? proposals { proposal-id: proposal-id })
    proposal-data
    (let
      (
        (yes-votes (get yes-votes proposal-data))
        (no-votes (get no-votes proposal-data))
        (total-power (get total-voting-power proposal-data))
        (min-quorum (get minimum-quorum proposal-data))
        (participation (calculate-quorum-percentage yes-votes no-votes total-power))
      )
      (and
        (>= participation min-quorum)
        (> yes-votes no-votes)
      )
    )
    false
  )
)

(define-private (get-shareholder-voting-power (address principal))
  ;; This would normally call the shareholder-registry contract
  ;; For this implementation, we'll use a simple check
  (if (is-eq address tx-sender)
    (some u100) ;; Default voting power for demonstration
    none
  )
)

(define-private (is-active-shareholder (address principal))
  ;; This would normally call the shareholder-registry contract
  ;; For this implementation, we'll assume all addresses are active shareholders
  true
)

(define-private (update-proposal-status (proposal-id uint))
  (match (map-get? proposals { proposal-id: proposal-id })
    proposal-data
    (let
      (
        (current-block stacks-block-height)
        (voting-end (get voting-end proposal-data))
        (current-status (get status proposal-data))
      )
      (if (and (is-eq current-status STATUS_ACTIVE) (>= current-block voting-end))
        (let
          (
            (new-status (if (has-proposal-passed proposal-id) STATUS_PASSED STATUS_FAILED))
          )
          (map-set proposals
            { proposal-id: proposal-id }
            (merge proposal-data { status: new-status })
          )
          new-status
        )
        current-status
      )
    )
    u0
  )
)

;; Public functions
(define-public (create-proposal (title (string-ascii 256)) (description (string-ascii 1024)) (voting-duration uint))
  (let
    (
      (proposal-id (var-get next-proposal-id))
      (current-block stacks-block-height)
      (proposer tx-sender)
      (voting-period (if (> voting-duration u0) voting-duration (var-get default-voting-period)))
      (voting-end (+ current-block voting-period))
    )
    (asserts! (var-get voting-enabled) ERR_UNAUTHORIZED)
    (asserts! (is-active-shareholder proposer) ERR_NOT_SHAREHOLDER)
    (asserts! (is-valid-string title) ERR_INVALID_PROPOSAL)
    (asserts! (> (len description) u0) ERR_EMPTY_DESCRIPTION)
    (asserts! (> voting-duration u0) ERR_INVALID_DURATION)
    
    (map-set proposals
      { proposal-id: proposal-id }
      {
        title: title,
        description: description,
        proposer: proposer,
        created-at: current-block,
        voting-end: voting-end,
        status: STATUS_ACTIVE,
        yes-votes: u0,
        no-votes: u0,
        total-voting-power: u0,
        minimum-quorum: (var-get default-minimum-quorum)
      }
    )
    
    (map-set proposal-voters
      { proposal-id: proposal-id }
      { voter-count: u0 }
    )
    
    (var-set next-proposal-id (+ proposal-id u1))
    
    (ok {
      proposal-id: proposal-id,
      title: title,
      voting-end: voting-end
    })
  )
)

(define-public (cast-vote (proposal-id uint) (vote bool))
  (let
    (
      (voter tx-sender)
      (current-block stacks-block-height)
    )
    (asserts! (var-get voting-enabled) ERR_UNAUTHORIZED)
    (asserts! (is-active-shareholder voter) ERR_INACTIVE_SHAREHOLDER)
    
    (match (get-shareholder-voting-power voter)
      voting-power
      (begin
        (asserts! (is-none (map-get? votes { proposal-id: proposal-id, voter: voter })) ERR_ALREADY_VOTED)
        
        (match (map-get? proposals { proposal-id: proposal-id })
          proposal-data
          (begin
            (asserts! (is-eq (get status proposal-data) STATUS_ACTIVE) ERR_VOTING_CLOSED)
            (asserts! (< current-block (get voting-end proposal-data)) ERR_VOTING_CLOSED)
            
            (let
              (
                (new-yes-votes (if vote (+ (get yes-votes proposal-data) voting-power) (get yes-votes proposal-data)))
                (new-no-votes (if vote (get no-votes proposal-data) (+ (get no-votes proposal-data) voting-power)))
                (new-total-power (+ (get total-voting-power proposal-data) voting-power))
              )
              
              ;; Record the vote
              (map-set votes
                { proposal-id: proposal-id, voter: voter }
                {
                  vote: vote,
                  voting-power: voting-power,
                  voted-at: current-block
                }
              )
              
              ;; Update proposal vote counts
              (map-set proposals
                { proposal-id: proposal-id }
                (merge proposal-data {
                  yes-votes: new-yes-votes,
                  no-votes: new-no-votes,
                  total-voting-power: new-total-power
                })
              )
              
              ;; Update voter count
              (match (map-get? proposal-voters { proposal-id: proposal-id })
                voter-data
                (map-set proposal-voters
                  { proposal-id: proposal-id }
                  { voter-count: (+ (get voter-count voter-data) u1) }
                )
                (map-set proposal-voters
                  { proposal-id: proposal-id }
                  { voter-count: u1 }
                )
              )
              
              (ok {
                proposal-id: proposal-id,
                voter: voter,
                vote: vote,
                voting-power: voting-power
              })
            )
          )
          ERR_PROPOSAL_NOT_FOUND
        )
      )
      ERR_NOT_SHAREHOLDER
    )
  )
)

(define-public (finalize-proposal (proposal-id uint))
  (match (map-get? proposals { proposal-id: proposal-id })
    proposal-data
    (let
      (
        (current-block stacks-block-height)
        (voting-end (get voting-end proposal-data))
        (current-status (get status proposal-data))
      )
      (asserts! (is-eq current-status STATUS_ACTIVE) ERR_VOTING_CLOSED)
      (asserts! (>= current-block voting-end) ERR_VOTING_CLOSED)
      
      (let
        (
          (final-status (update-proposal-status proposal-id))
        )
        (ok {
          proposal-id: proposal-id,
          final-status: final-status,
          passed: (is-eq final-status STATUS_PASSED)
        })
      )
    )
    ERR_PROPOSAL_NOT_FOUND
  )
)

(define-public (cancel-proposal (proposal-id uint))
  (match (map-get? proposals { proposal-id: proposal-id })
    proposal-data
    (begin
      (asserts! (or (is-contract-owner tx-sender) (is-eq tx-sender (get proposer proposal-data))) ERR_UNAUTHORIZED)
      (asserts! (is-eq (get status proposal-data) STATUS_ACTIVE) ERR_VOTING_CLOSED)
      
      (map-set proposals
        { proposal-id: proposal-id }
        (merge proposal-data { status: STATUS_CANCELLED })
      )
      
      (ok { proposal-id: proposal-id, status: "cancelled" })
    )
    ERR_PROPOSAL_NOT_FOUND
  )
)

(define-public (set-default-voting-period (new-period uint))
  (begin
    (asserts! (is-contract-owner tx-sender) ERR_UNAUTHORIZED)
    (asserts! (> new-period u0) ERR_INVALID_DURATION)
    (var-set default-voting-period new-period)
    (ok new-period)
  )
)

(define-public (set-default-quorum (new-quorum uint))
  (begin
    (asserts! (is-contract-owner tx-sender) ERR_UNAUTHORIZED)
    (asserts! (<= new-quorum u10000) ERR_INVALID_PROPOSAL)
    (var-set default-minimum-quorum new-quorum)
    (ok new-quorum)
  )
)

(define-public (toggle-voting)
  (begin
    (asserts! (is-contract-owner tx-sender) ERR_UNAUTHORIZED)
    (let
      (
        (current-status (var-get voting-enabled))
      )
      (var-set voting-enabled (not current-status))
      (ok (not current-status))
    )
  )
)

;; Read-only functions
(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals { proposal-id: proposal-id })
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? votes { proposal-id: proposal-id, voter: voter })
)

(define-read-only (has-voted (proposal-id uint) (voter principal))
  (is-some (map-get? votes { proposal-id: proposal-id, voter: voter }))
)

(define-read-only (get-proposal-results (proposal-id uint))
  (match (map-get? proposals { proposal-id: proposal-id })
    proposal-data
    (let
      (
        (yes-votes (get yes-votes proposal-data))
        (no-votes (get no-votes proposal-data))
        (total-power (get total-voting-power proposal-data))
        (min-quorum (get minimum-quorum proposal-data))
        (participation (calculate-quorum-percentage yes-votes no-votes total-power))
      )
      (some {
        proposal-id: proposal-id,
        yes-votes: yes-votes,
        no-votes: no-votes,
        total-voting-power: total-power,
        participation-rate: participation,
        minimum-quorum: min-quorum,
        quorum-reached: (>= participation min-quorum),
        passed: (has-proposal-passed proposal-id)
      })
    )
    none
  )
)

(define-read-only (get-active-proposals)
  ;; This is a simplified version - in a full implementation,
  ;; you'd want to iterate through proposals and filter active ones
  (var-get next-proposal-id)
)

(define-read-only (get-next-proposal-id)
  (var-get next-proposal-id)
)

(define-read-only (is-voting-enabled)
  (var-get voting-enabled)
)

(define-read-only (get-default-voting-period)
  (var-get default-voting-period)
)

(define-read-only (get-default-quorum)
  (var-get default-minimum-quorum)
)

(define-read-only (get-contract-owner)
  CONTRACT_OWNER
)

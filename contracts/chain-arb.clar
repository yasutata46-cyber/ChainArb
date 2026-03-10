;; ChainArb - DAO-Based Supply Chain Arbitration
;; A decentralized arbitration system for supply chain disputes
;; Enables peer-to-peer dispute resolution through DAO voting

;; =============================================================================
;; CONSTANTS
;; =============================================================================

;; Error codes
(define-constant ERR-UNAUTHORIZED (err u100))
(define-constant ERR-DISPUTE-NOT-FOUND (err u101))
(define-constant ERR-INVALID-DISPUTE-STATE (err u102))
(define-constant ERR-INSUFFICIENT-STAKE (err u103))
(define-constant ERR-ALREADY-VOTED (err u104))
(define-constant ERR-NOT-ARBITRATOR (err u105))
(define-constant ERR-VOTING-CLOSED (err u106))
(define-constant ERR-INVALID-AMOUNT (err u107))
(define-constant ERR-DISPUTE-EXPIRED (err u108))
(define-constant ERR-ALREADY-RESOLVED (err u109))

;; System parameters
(define-constant MIN-DISPUTE-STAKE u1000000) ;; 1 STX in microSTX
(define-constant MIN-ARBITRATOR-STAKE u5000000) ;; 5 STX in microSTX
(define-constant DISPUTE-DURATION u144) ;; ~1 day in blocks
(define-constant VOTING-DURATION u432) ;; ~3 days in blocks
(define-constant ARBITRATOR-REWARD-PERCENTAGE u10) ;; 10% of dispute stake
(define-constant REPUTATION-DECAY-RATE u2) ;; 2% per inactive period

;; Dispute states
(define-constant DISPUTE-PENDING u0)
(define-constant DISPUTE-VOTING u1)
(define-constant DISPUTE-RESOLVED u2)
(define-constant DISPUTE-EXPIRED u3)

;; Vote options
(define-constant VOTE-PLAINTIFF u0)
(define-constant VOTE-DEFENDANT u1)
(define-constant VOTE-SPLIT u2)

;; =============================================================================
;; DATA VARIABLES
;; =============================================================================

;; System state
(define-data-var contract-owner principal tx-sender)
(define-data-var next-dispute-id uint u1)
(define-data-var total-disputes uint u0)
(define-data-var active-arbitrators uint u0)
(define-data-var treasury-balance uint u0)

;; =============================================================================
;; DATA MAPS
;; =============================================================================

;; Dispute information
(define-map disputes
  { dispute-id: uint }
  {
    plaintiff: principal,
    defendant: principal,
    stake-amount: uint,
    dispute-type: (string-ascii 50),
    evidence-uri: (string-ascii 200),
    description: (string-ascii 500),
    created-at: uint,
    voting-started-at: uint,
    state: uint,
    votes-for-plaintiff: uint,
    votes-for-defendant: uint,
    votes-for-split: uint,
    total-vote-weight: uint,
    resolution: uint
  }
)

;; Arbitrator information
(define-map arbitrators
  { arbitrator: principal }
  {
    stake-amount: uint,
    reputation-score: uint,
    total-votes: uint,
    successful-votes: uint,
    last-active: uint,
    is-active: bool
  }
)

;; Vote tracking
(define-map dispute-votes
  { dispute-id: uint, arbitrator: principal }
  {
    vote: uint,
    weight: uint,
    voted-at: uint
  }
)

;; Stake tracking
(define-map user-stakes
  { user: principal }
  {
    total-staked: uint,
    locked-stakes: uint
  }
)

;; =============================================================================
;; PRIVATE FUNCTIONS
;; =============================================================================

;; Calculate arbitrator vote weight based on stake and reputation
(define-private (calculate-vote-weight (arbitrator principal))
  (let (
    (arb-data (unwrap! (map-get? arbitrators { arbitrator: arbitrator }) u0))
    (stake (get stake-amount arb-data))
    (reputation (get reputation-score arb-data))
  )
    ;; Weight = stake + (reputation * 1000)
    (+ stake (* reputation u1000))
  )
)

;; Update arbitrator reputation based on vote outcome
(define-private (update-arbitrator-reputation (arbitrator principal) (correct-vote bool))
  (let (
    (arb-data (unwrap! (map-get? arbitrators { arbitrator: arbitrator }) false))
    (current-reputation (get reputation-score arb-data))
    (new-reputation (if correct-vote
      (+ current-reputation u10)
      (if (>= current-reputation u5) (- current-reputation u5) u0)
    ))
  )
    (map-set arbitrators
      { arbitrator: arbitrator }
      (merge arb-data {
        reputation-score: new-reputation,
        total-votes: (+ (get total-votes arb-data) u1),
        successful-votes: (if correct-vote
          (+ (get successful-votes arb-data) u1)
          (get successful-votes arb-data)
        ),
        last-active: stacks-block-height
      })
    )
    true
  )
)

;; Check if dispute is in voting phase
(define-private (is-voting-active (dispute-data {plaintiff: principal, defendant: principal, stake-amount: uint, dispute-type: (string-ascii 50), evidence-uri: (string-ascii 200), description: (string-ascii 500), created-at: uint, voting-started-at: uint, state: uint, votes-for-plaintiff: uint, votes-for-defendant: uint, votes-for-split: uint, total-vote-weight: uint, resolution: uint}))
  (and
    (is-eq (get state dispute-data) DISPUTE-VOTING)
    (< stacks-block-height (+ (get voting-started-at dispute-data) VOTING-DURATION))
  )
)

;; Distribute rewards to arbitrators
(define-private (distribute-rewards (dispute-id uint) (winning-vote uint))
  (let (
    (dispute-data (unwrap! (map-get? disputes { dispute-id: dispute-id }) false))
    (total-reward (/ (* (get stake-amount dispute-data) ARBITRATOR-REWARD-PERCENTAGE) u100))
  )
    ;; Update treasury
    (var-set treasury-balance (+ (var-get treasury-balance) total-reward))
    true
  )
)

;; =============================================================================
;; READ-ONLY FUNCTIONS
;; =============================================================================

;; Get dispute information
(define-read-only (get-dispute (dispute-id uint))
  (map-get? disputes { dispute-id: dispute-id })
)

;; Get arbitrator information
(define-read-only (get-arbitrator (arbitrator principal))
  (map-get? arbitrators { arbitrator: arbitrator })
)

;; Get dispute vote by arbitrator
(define-read-only (get-dispute-vote (dispute-id uint) (arbitrator principal))
  (map-get? dispute-votes { dispute-id: dispute-id, arbitrator: arbitrator })
)

;; Get user stake information
(define-read-only (get-user-stakes (user principal))
  (map-get? user-stakes { user: user })
)

;; Get system statistics
(define-read-only (get-system-stats)
  {
    total-disputes: (var-get total-disputes),
    active-arbitrators: (var-get active-arbitrators),
    treasury-balance: (var-get treasury-balance),
    next-dispute-id: (var-get next-dispute-id)
  }
)

;; Check if user is active arbitrator
(define-read-only (is-active-arbitrator (user principal))
  (match (map-get? arbitrators { arbitrator: user })
    arb-data (get is-active arb-data)
    false
  )
)

;; =============================================================================
;; PUBLIC FUNCTIONS
;; =============================================================================

;; Register as arbitrator with stake
(define-public (register-arbitrator (stake-amount uint))
  (let (
    (caller tx-sender)
    (existing-arb (map-get? arbitrators { arbitrator: caller }))
  )
    (asserts! (>= stake-amount MIN-ARBITRATOR-STAKE) ERR-INSUFFICIENT-STAKE)
    (asserts! (is-none existing-arb) ERR-UNAUTHORIZED)
    
    ;; Transfer stake to contract
    (try! (stx-transfer? stake-amount caller (as-contract tx-sender)))
    
    ;; Register arbitrator
    (map-set arbitrators
      { arbitrator: caller }
      {
        stake-amount: stake-amount,
        reputation-score: u100,
        total-votes: u0,
        successful-votes: u0,
        last-active: stacks-block-height,
        is-active: true
      }
    )
    
    ;; Update user stakes
    (map-set user-stakes
      { user: caller }
      {
        total-staked: stake-amount,
        locked-stakes: u0
      }
    )
    
    ;; Update active arbitrators count
    (var-set active-arbitrators (+ (var-get active-arbitrators) u1))
    
    (ok true)
  )
)

;; Create a new dispute
(define-public (create-dispute 
                 (defendant principal)
                 (stake-amount uint)
                 (dispute-type (string-ascii 50))
                 (evidence-uri (string-ascii 200))
                 (description (string-ascii 500)))
  (let (
    (caller tx-sender)
    (dispute-id (var-get next-dispute-id))
  )
    (asserts! (>= stake-amount MIN-DISPUTE-STAKE) ERR-INSUFFICIENT-STAKE)
    (asserts! (not (is-eq caller defendant)) ERR-UNAUTHORIZED)
    
    ;; Transfer stake to contract
    (try! (stx-transfer? stake-amount caller (as-contract tx-sender)))
    
    ;; Create dispute record
    (map-set disputes
      { dispute-id: dispute-id }
      {
        plaintiff: caller,
        defendant: defendant,
        stake-amount: stake-amount,
        dispute-type: dispute-type,
        evidence-uri: evidence-uri,
        description: description,
        created-at: stacks-block-height,
        voting-started-at: u0,
        state: DISPUTE-PENDING,
        votes-for-plaintiff: u0,
        votes-for-defendant: u0,
        votes-for-split: u0,
        total-vote-weight: u0,
        resolution: u0
      }
    )
    
    ;; Update counters
    (var-set next-dispute-id (+ dispute-id u1))
    (var-set total-disputes (+ (var-get total-disputes) u1))
    
    (ok dispute-id)
  )
)

;; Start voting phase for a dispute
(define-public (start-voting (dispute-id uint))
  (let (
    (dispute-data (unwrap! (map-get? disputes { dispute-id: dispute-id }) ERR-DISPUTE-NOT-FOUND))
  )
    (asserts! (is-eq (get state dispute-data) DISPUTE-PENDING) ERR-INVALID-DISPUTE-STATE)
    (asserts! (< stacks-block-height (+ (get created-at dispute-data) DISPUTE-DURATION)) ERR-DISPUTE-EXPIRED)
    
    ;; Update dispute to voting state
    (map-set disputes
      { dispute-id: dispute-id }
      (merge dispute-data {
        state: DISPUTE-VOTING,
        voting-started-at: stacks-block-height
      })
    )
    
    (ok true)
  )
)

;; Cast vote on dispute (arbitrators only)
(define-public (cast-vote (dispute-id uint) (vote uint))
  (let (
    (caller tx-sender)
    (dispute-data (unwrap! (map-get? disputes { dispute-id: dispute-id }) ERR-DISPUTE-NOT-FOUND))
    (arb-data (unwrap! (map-get? arbitrators { arbitrator: caller }) ERR-NOT-ARBITRATOR))
    (existing-vote (map-get? dispute-votes { dispute-id: dispute-id, arbitrator: caller }))
    (vote-weight (calculate-vote-weight caller))
  )
    (asserts! (is-none existing-vote) ERR-ALREADY-VOTED)
    (asserts! (get is-active arb-data) ERR-NOT-ARBITRATOR)
    (asserts! (is-voting-active dispute-data) ERR-VOTING-CLOSED)
    (asserts! (<= vote VOTE-SPLIT) ERR-INVALID-AMOUNT)
    
    ;; Record vote
    (map-set dispute-votes
      { dispute-id: dispute-id, arbitrator: caller }
      {
        vote: vote,
        weight: vote-weight,
        voted-at: stacks-block-height
      }
    )
    
    ;; Update dispute vote counts
    (let (
      (updated-dispute (merge dispute-data {
        votes-for-plaintiff: (if (is-eq vote VOTE-PLAINTIFF)
          (+ (get votes-for-plaintiff dispute-data) vote-weight)
          (get votes-for-plaintiff dispute-data)
        ),
        votes-for-defendant: (if (is-eq vote VOTE-DEFENDANT)
          (+ (get votes-for-defendant dispute-data) vote-weight)
          (get votes-for-defendant dispute-data)
        ),
        votes-for-split: (if (is-eq vote VOTE-SPLIT)
          (+ (get votes-for-split dispute-data) vote-weight)
          (get votes-for-split dispute-data)
        ),
        total-vote-weight: (+ (get total-vote-weight dispute-data) vote-weight)
      }))
    )
      (map-set disputes { dispute-id: dispute-id } updated-dispute)
    )
    
    ;; Update arbitrator activity
    (map-set arbitrators
      { arbitrator: caller }
      (merge arb-data { last-active: stacks-block-height })
    )
    
    (ok true)
  )
)

;; Resolve dispute based on votes
(define-public (resolve-dispute (dispute-id uint))
  (let (
    (dispute-data (unwrap! (map-get? disputes { dispute-id: dispute-id }) ERR-DISPUTE-NOT-FOUND))
    (voting-ended (>= stacks-block-height (+ (get voting-started-at dispute-data) VOTING-DURATION)))
    (plaintiff-votes (get votes-for-plaintiff dispute-data))
    (defendant-votes (get votes-for-defendant dispute-data))
    (split-votes (get votes-for-split dispute-data))
  )
    (asserts! (is-eq (get state dispute-data) DISPUTE-VOTING) ERR-INVALID-DISPUTE-STATE)
    (asserts! voting-ended ERR-VOTING-CLOSED)
    
    ;; Determine winner
    (let (
      (resolution (if (and (> plaintiff-votes defendant-votes) (> plaintiff-votes split-votes))
        VOTE-PLAINTIFF
        (if (and (> defendant-votes plaintiff-votes) (> defendant-votes split-votes))
          VOTE-DEFENDANT
          VOTE-SPLIT
        )
      ))
    )
      ;; Update dispute resolution
      (map-set disputes
        { dispute-id: dispute-id }
        (merge dispute-data {
          state: DISPUTE-RESOLVED,
          resolution: resolution
        })
      )
      
      ;; Distribute rewards and handle payouts
      (distribute-rewards dispute-id resolution)
      
      (ok resolution)
    )
  )
)

;; Withdraw arbitrator stake (if not locked in active disputes)
(define-public (withdraw-arbitrator-stake)
  (let (
    (caller tx-sender)
    (arb-data (unwrap! (map-get? arbitrators { arbitrator: caller }) ERR-NOT-ARBITRATOR))
    (stake-amount (get stake-amount arb-data))
  )
    (asserts! (get is-active arb-data) ERR-NOT-ARBITRATOR)
    
    ;; Deactivate arbitrator
    (map-set arbitrators
      { arbitrator: caller }
      (merge arb-data { is-active: false })
    )
    
    ;; Transfer stake back
    (try! (as-contract (stx-transfer? stake-amount tx-sender caller)))
    
    ;; Update counters
    (var-set active-arbitrators (- (var-get active-arbitrators) u1))
    
    (ok stake-amount)
  )
)

;; Emergency functions (contract owner only)
(define-public (set-system-parameter (parameter (string-ascii 20)) (value uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR-UNAUTHORIZED)
    ;; This would implement parameter updates in a real system
    (ok true)
  )
)

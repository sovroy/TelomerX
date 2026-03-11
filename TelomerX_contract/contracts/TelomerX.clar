;; TelomerX
;; Synthetic access to longevity science, anti-aging therapeutics,
;; and life-extension research milestones on the Stacks blockchain.
;;
;; Users can:
;;   - Mint synthetic longevity research shares (TLMX tokens)
;;   - Stake TLMX to earn yield from protocol fees
;;   - Create and vote on research milestone proposals
;;   - Redeem milestone rewards when a proposal is finalized
;;   - Transfer and manage balances

;; ============================================================
;; Constants
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

(define-constant ERR-NOT-OWNER             (err u100))
(define-constant ERR-NOT-FOUND             (err u101))
(define-constant ERR-ALREADY-EXISTS        (err u102))
(define-constant ERR-INSUFFICIENT-BALANCE  (err u103))
(define-constant ERR-ZERO-AMOUNT           (err u104))
(define-constant ERR-NOT-AUTHORIZED        (err u105))
(define-constant ERR-INVALID-STATUS        (err u106))
(define-constant ERR-ALREADY-VOTED         (err u107))
(define-constant ERR-VOTING-CLOSED         (err u108))
(define-constant ERR-VOTING-OPEN           (err u109))
(define-constant ERR-PROPOSAL-EXPIRED      (err u110))
(define-constant ERR-REWARD-CLAIMED        (err u111))
(define-constant ERR-NOT-STAKED            (err u112))
(define-constant ERR-LOCK-ACTIVE           (err u113))
(define-constant ERR-PAUSED                (err u114))
(define-constant ERR-INVALID-TIER          (err u115))

;; Token supply constants
(define-constant MAX-SUPPLY         u1000000000000) ;; 1,000,000 TLMX (6 decimals)
(define-constant DECIMALS            u6)
(define-constant MINT-PRICE          u1000000)       ;; 1 STX per TLMX (in uSTX)
(define-constant BURN-RATE-BPS       u50)            ;; 0.5% burn on transfer
(define-constant PROTOCOL-FEE-BPS    u100)           ;; 1% protocol fee on mint
(define-constant STAKE-LOCK-BLOCKS   u1440)          ;; ~10 days lock
(define-constant VOTING-PERIOD       u2016)          ;; ~14 days in blocks
(define-constant MIN-PROPOSAL-STAKE  u1000000000)    ;; 1,000 TLMX to create proposal
(define-constant QUORUM-BPS          u1000)          ;; 10% quorum required
(define-constant BPS-DENOMINATOR     u10000)

;; Milestone tiers
(define-constant TIER-DISCOVERY   u1) ;; Early research finding
(define-constant TIER-PRECLINICAL u2) ;; Animal / in-vitro validation
(define-constant TIER-CLINICAL    u3) ;; Human trial phase
(define-constant TIER-APPROVED    u4) ;; Regulatory approval / commercialization

;; ============================================================
;; Data Variables
;; ============================================================

(define-data-var total-supply         uint u0)
(define-data-var total-staked         uint u0)
(define-data-var protocol-fee-pool    uint u0)  ;; accumulated fees (uSTX)
(define-data-var reward-index         uint u0)  ;; global reward index (scaled 1e12)
(define-data-var proposal-nonce       uint u0)
(define-data-var paused               bool false)
(define-data-var treasury-balance     uint u0)  ;; uSTX in treasury

;; ============================================================
;; Data Maps
;; ============================================================

;; TLMX balances
(define-map balances
  principal
  uint)

;; Staking positions
(define-map stakes
  principal
  {
    amount:        uint,
    unlock-block:  uint,
    reward-debt:   uint   ;; reward index at time of last claim (scaled 1e12)
  })

;; Milestone research proposals
(define-map proposals
  uint  ;; proposal-id
  {
    proposer:       principal,
    title:          (string-ascii 80),
    description:    (string-ascii 256),
    tier:           uint,
    reward-ustx:    uint,
    yes-votes:      uint,
    no-votes:       uint,
    status:         (string-ascii 16), ;; "active" | "passed" | "rejected" | "finalized"
    created-block:  uint,
    end-block:      uint,
    claimed:        bool
  })

;; Vote records: (voter, proposal-id) -> vote-power and direction
(define-map vote-records
  { voter: principal, proposal-id: uint }
  { power: uint, in-favor: bool })

;; Claimed rewards per proposal per user
(define-map reward-claims
  { claimant: principal, proposal-id: uint }
  bool)

;; Allowed research oracles that can finalize proposals
(define-map oracles
  principal
  bool)

;; ============================================================
;; Read-only helpers
;; ============================================================

(define-read-only (get-total-supply)
  (var-get total-supply))

(define-read-only (get-balance (account principal))
  (default-to u0 (map-get? balances account)))

(define-read-only (get-stake (account principal))
  (map-get? stakes account))

(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals proposal-id))

(define-read-only (get-proposal-nonce)
  (var-get proposal-nonce))

(define-read-only (get-protocol-fee-pool)
  (var-get protocol-fee-pool))

(define-read-only (get-treasury-balance)
  (var-get treasury-balance))

(define-read-only (get-reward-index)
  (var-get reward-index))

(define-read-only (get-total-staked)
  (var-get total-staked))

(define-read-only (is-oracle (account principal))
  (default-to false (map-get? oracles account)))

(define-read-only (is-paused)
  (var-get paused))

;; Compute pending stake rewards for an account
(define-read-only (pending-stake-reward (account principal))
  (match (map-get? stakes account)
    stake-info
      (let (
        (global-idx  (var-get reward-index))
        (debt        (get reward-debt stake-info))
        (amt         (get amount stake-info))
      )
        (if (> global-idx debt)
          (/ (* amt (- global-idx debt)) u1000000000000)
          u0))
    u0))

;; Validate that a tier value is within range
(define-read-only (valid-tier (tier uint))
  (and (>= tier TIER-DISCOVERY) (<= tier TIER-APPROVED)))

;; Tier display name
(define-read-only (tier-name (tier uint))
  (if (is-eq tier TIER-DISCOVERY)   "Discovery"
  (if (is-eq tier TIER-PRECLINICAL) "Preclinical"
  (if (is-eq tier TIER-CLINICAL)    "Clinical"
  (if (is-eq tier TIER-APPROVED)    "Approved"
  "Unknown")))))

;; Get a vote record for a given voter and proposal
(define-read-only (get-vote-record (voter principal) (proposal-id uint))
  (map-get? vote-records { voter: voter, proposal-id: proposal-id }))

;; Check whether a user has already claimed a milestone reward
(define-read-only (has-claimed-reward (claimant principal) (proposal-id uint))
  (default-to false
    (map-get? reward-claims { claimant: claimant, proposal-id: proposal-id })))

;; SIP-010 compatibility reads
(define-read-only (get-name)      (ok "TelomerX"))
(define-read-only (get-symbol)    (ok "TLMX"))
(define-read-only (get-decimals)  (ok DECIMALS))
(define-read-only (get-token-uri) (ok (some "https://telomerx.io/token-metadata.json")))

;; ============================================================
;; Private helpers
;; ============================================================

(define-private (assert-not-paused)
  (if (var-get paused) ERR-PAUSED (ok true)))

(define-private (assert-owner)
  (if (is-eq tx-sender CONTRACT-OWNER) (ok true) ERR-NOT-OWNER))

(define-private (apply-bps (amount uint) (bps uint))
  (/ (* amount bps) BPS-DENOMINATOR))

;; Update the global reward index given new fees distributed (in uSTX)
(define-private (accrue-rewards (fee-amount uint))
  (let ((staked (var-get total-staked)))
    (if (> staked u0)
      (let ((delta (/ (* fee-amount u1000000000000) staked)))
        (var-set reward-index (+ (var-get reward-index) delta))
        true)
      true)))

;; Settle pending reward for an account into its liquid balance.
;; Must be called before any change to stake amount.
(define-private (settle-stake-reward (account principal))
  (match (map-get? stakes account)
    stake-info
      (let (
        (pending  (pending-stake-reward account))
        (new-debt (var-get reward-index))
      )
        (if (> pending u0)
          (begin
            (map-set balances account
              (+ (get-balance account) pending))
            (var-set total-supply (+ (var-get total-supply) pending))
            true)
          true)
        (map-set stakes account
          (merge stake-info { reward-debt: new-debt }))
        true)
    true))

;; ============================================================
;; Admin functions
;; ============================================================

(define-public (set-paused (state bool))
  (begin
    (try! (assert-owner))
    (var-set paused state)
    (ok state)))

(define-public (add-oracle (oracle principal))
  (begin
    (try! (assert-owner))
    (map-set oracles oracle true)
    (ok true)))

(define-public (remove-oracle (oracle principal))
  (begin
    (try! (assert-owner))
    (map-delete oracles oracle)
    (ok true)))

;; Fund the treasury with STX to back milestone rewards
(define-public (fund-treasury (amount uint))
  (begin
    (try! (assert-owner))
    (asserts! (> amount u0) ERR-ZERO-AMOUNT)
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (var-set treasury-balance (+ (var-get treasury-balance) amount))
    (print { event: "treasury-funded", amount: amount })
    (ok amount)))

;; Withdraw accumulated protocol fees (uSTX) to the contract owner
(define-public (withdraw-protocol-fees (amount uint))
  (begin
    (try! (assert-owner))
    (asserts! (<= amount (var-get protocol-fee-pool)) ERR-INSUFFICIENT-BALANCE)
    (try! (as-contract (stx-transfer? amount tx-sender CONTRACT-OWNER)))
    (var-set protocol-fee-pool (- (var-get protocol-fee-pool) amount))
    (print { event: "fees-withdrawn", amount: amount })
    (ok amount)))

;; ============================================================
;; Token: Mint
;; Deposit STX to receive TLMX synthetic longevity tokens
;; ============================================================

(define-public (mint (tlmx-amount uint))
  (begin
    (try! (assert-not-paused))
    (asserts! (> tlmx-amount u0) ERR-ZERO-AMOUNT)
    (asserts! (<= (+ (var-get total-supply) tlmx-amount) MAX-SUPPLY)
              ERR-INSUFFICIENT-BALANCE)

    (let (
      ;; Cost in uSTX: 1 TLMX (1e6 units) = 1 STX = 1e6 uSTX
      (raw-cost     (/ (* tlmx-amount MINT-PRICE) u1000000))
      (protocol-fee (apply-bps raw-cost PROTOCOL-FEE-BPS))
      (net-cost     (+ raw-cost protocol-fee))
    )
      (try! (stx-transfer? net-cost tx-sender (as-contract tx-sender)))

      ;; Distribute protocol fee to stakers; remainder sits in fee pool
      (accrue-rewards protocol-fee)
      (var-set protocol-fee-pool (+ (var-get protocol-fee-pool) protocol-fee))

      ;; Credit TLMX to sender
      (map-set balances tx-sender
        (+ (get-balance tx-sender) tlmx-amount))
      (var-set total-supply (+ (var-get total-supply) tlmx-amount))

      (print { event: "mint", account: tx-sender,
               tlmx-amount: tlmx-amount, ustx-paid: net-cost })
      (ok tlmx-amount))))

;; ============================================================
;; Token: Burn
;; Burn TLMX to recover STX (subject to burn fee)
;; ============================================================

(define-public (burn (tlmx-amount uint))
  (begin
    (try! (assert-not-paused))
    (asserts! (> tlmx-amount u0) ERR-ZERO-AMOUNT)
    (asserts! (>= (get-balance tx-sender) tlmx-amount) ERR-INSUFFICIENT-BALANCE)

    (let (
      (burn-fee  (apply-bps tlmx-amount BURN-RATE-BPS))
      (net-tlmx  (- tlmx-amount burn-fee))
      ;; STX returned proportional to net TLMX redeemed
      (ustx-back (/ (* net-tlmx MINT-PRICE) u1000000))
    )
      (map-set balances tx-sender
        (- (get-balance tx-sender) tlmx-amount))
      (var-set total-supply (- (var-get total-supply) tlmx-amount))

      (try! (as-contract (stx-transfer? ustx-back tx-sender tx-sender)))

      (print { event: "burn", account: tx-sender,
               tlmx-burned: tlmx-amount, ustx-returned: ustx-back })
      (ok ustx-back))))

;; ============================================================
;; Token: Transfer
;; ============================================================

(define-public (transfer
    (amount    uint)
    (sender    principal)
    (recipient principal))
  (begin
    (try! (assert-not-paused))
    (asserts! (is-eq tx-sender sender)           ERR-NOT-AUTHORIZED)
    (asserts! (> amount u0)                      ERR-ZERO-AMOUNT)
    (asserts! (not (is-eq sender recipient))     ERR-ALREADY-EXISTS)
    (asserts! (>= (get-balance sender) amount)   ERR-INSUFFICIENT-BALANCE)

    (let (
      (burn-fee (apply-bps amount BURN-RATE-BPS))
      (net      (- amount burn-fee))
    )
      (map-set balances sender    (- (get-balance sender) amount))
      (map-set balances recipient (+ (get-balance recipient) net))
      ;; Burned portion permanently reduces total supply
      (var-set total-supply (- (var-get total-supply) burn-fee))

      (print { event: "transfer", sender: sender, recipient: recipient,
               amount: amount, burn-fee: burn-fee })
      (ok true))))

;; ============================================================
;; Staking
;; Stake TLMX to earn a proportional share of protocol fees
;; ============================================================

(define-public (stake (amount uint))
  (begin
    (try! (assert-not-paused))
    (asserts! (> amount u0)                        ERR-ZERO-AMOUNT)
    (asserts! (>= (get-balance tx-sender) amount)  ERR-INSUFFICIENT-BALANCE)

    ;; Settle any pending rewards before changing stake
    (settle-stake-reward tx-sender)

    (let (
      (existing (default-to
        { amount: u0, unlock-block: u0, reward-debt: (var-get reward-index) }
        (map-get? stakes tx-sender)))
      (new-amount (+ (get amount existing) amount))
      (unlock     (+ stacks-block-height STAKE-LOCK-BLOCKS))
    )
      (map-set balances tx-sender
        (- (get-balance tx-sender) amount))

      (map-set stakes tx-sender
        { amount:       new-amount,
          unlock-block: unlock,
          reward-debt:  (var-get reward-index) })

      (var-set total-staked (+ (var-get total-staked) amount))

      (print { event: "staked", account: tx-sender,
               amount: amount, unlock-block: unlock })
      (ok true))))

(define-public (unstake (amount uint))
  (begin
    (try! (assert-not-paused))
    (asserts! (> amount u0) ERR-ZERO-AMOUNT)

    (match (map-get? stakes tx-sender)
      stake-info
        (begin
          (asserts! (>= (get amount stake-info) amount) ERR-INSUFFICIENT-BALANCE)
          (asserts! (>= stacks-block-height (get unlock-block stake-info))
                    ERR-LOCK-ACTIVE)

          ;; Settle rewards before reducing stake
          (settle-stake-reward tx-sender)

          (let ((new-amount (- (get amount stake-info) amount)))
            (if (is-eq new-amount u0)
              (map-delete stakes tx-sender)
              (map-set stakes tx-sender
                (merge stake-info { amount:      new-amount,
                                    reward-debt: (var-get reward-index) })))

            (map-set balances tx-sender
              (+ (get-balance tx-sender) amount))
            (var-set total-staked (- (var-get total-staked) amount))

            (print { event: "unstaked", account: tx-sender, amount: amount })
            (ok true)))
      ERR-NOT-STAKED)))

;; Claim accrued staking rewards without unstaking
(define-public (claim-stake-rewards)
  (begin
    (try! (assert-not-paused))
    (asserts! (is-some (map-get? stakes tx-sender)) ERR-NOT-STAKED)

    (let ((before (get-balance tx-sender)))
      (settle-stake-reward tx-sender)
      (let ((reward (- (get-balance tx-sender) before)))
        (print { event: "claim-stake-rewards",
                 account: tx-sender, reward: reward })
        (ok reward)))))

;; ============================================================
;; Research Milestone Proposals
;; ============================================================

;; Create a new milestone proposal.
;; Proposer must hold at least MIN-PROPOSAL-STAKE TLMX.
(define-public (create-proposal
    (title       (string-ascii 80))
    (description (string-ascii 256))
    (tier        uint)
    (reward-ustx uint))
  (begin
    (try! (assert-not-paused))
    (asserts! (valid-tier tier)                                ERR-INVALID-TIER)
    (asserts! (>= (get-balance tx-sender) MIN-PROPOSAL-STAKE) ERR-INSUFFICIENT-BALANCE)
    (asserts! (> reward-ustx u0)                              ERR-ZERO-AMOUNT)
    (asserts! (<= reward-ustx (var-get treasury-balance))     ERR-INSUFFICIENT-BALANCE)

    (let (
      (pid       (+ (var-get proposal-nonce) u1))
      (end-block (+ stacks-block-height VOTING-PERIOD))
    )
      (var-set proposal-nonce pid)

      (map-set proposals pid
        { proposer:       tx-sender,
          title:          title,
          description:    description,
          tier:           tier,
          reward-ustx:    reward-ustx,
          yes-votes:      u0,
          no-votes:       u0,
          status:         "active",
          created-block:  stacks-block-height,
          end-block:      end-block,
          claimed:        false })

      (print { event: "proposal-created", proposal-id: pid,
               proposer: tx-sender, tier: tier,
               reward-ustx: reward-ustx, end-block: end-block })
      (ok pid))))

;; Cast a vote on an active proposal.
;; Voting power equals the caller's currently staked TLMX amount.
(define-public (vote (proposal-id uint) (in-favor bool))
  (begin
    (try! (assert-not-paused))

    (match (map-get? proposals proposal-id)
      prop
        (begin
          (asserts! (is-eq (get status prop) "active")           ERR-INVALID-STATUS)
          (asserts! (<= stacks-block-height (get end-block prop)) ERR-VOTING-CLOSED)
          (asserts!
            (is-none (map-get? vote-records
              { voter: tx-sender, proposal-id: proposal-id }))
            ERR-ALREADY-VOTED)

          (let ((power (match (map-get? stakes tx-sender)
                          s  (get amount s)
                          u0)))
            (asserts! (> power u0) ERR-INSUFFICIENT-BALANCE)

            (map-set vote-records
              { voter: tx-sender, proposal-id: proposal-id }
              { power: power, in-favor: in-favor })

            (if in-favor
              (map-set proposals proposal-id
                (merge prop { yes-votes: (+ (get yes-votes prop) power) }))
              (map-set proposals proposal-id
                (merge prop { no-votes: (+ (get no-votes prop) power) })))

            (print { event: "voted", proposal-id: proposal-id,
                     voter: tx-sender, power: power, in-favor: in-favor })
            (ok power)))
      ERR-NOT-FOUND)))

;; Finalize a proposal after its voting period ends.
;; Callable by the proposer, any registered oracle, or the contract owner.
(define-public (finalize-proposal (proposal-id uint))
  (begin
    (match (map-get? proposals proposal-id)
      prop
        (begin
          (asserts! (is-eq (get status prop) "active")           ERR-INVALID-STATUS)
          (asserts! (> stacks-block-height (get end-block prop))  ERR-VOTING-OPEN)
          (asserts!
            (or (is-eq tx-sender CONTRACT-OWNER)
                (is-eq tx-sender (get proposer prop))
                (is-oracle tx-sender))
            ERR-NOT-AUTHORIZED)

          (let (
            (total-votes       (+ (get yes-votes prop) (get no-votes prop)))
            (quorum-threshold  (apply-bps (var-get total-staked) QUORUM-BPS))
            (new-status
              (if (and (>= total-votes quorum-threshold)
                       (> (get yes-votes prop) (get no-votes prop)))
                "passed"
                "rejected"))
          )
            (map-set proposals proposal-id
              (merge prop { status: new-status }))

            (print { event: "proposal-finalized", proposal-id: proposal-id,
                     status: new-status,
                     yes-votes: (get yes-votes prop),
                     no-votes:  (get no-votes prop) })
            (ok new-status)))
      ERR-NOT-FOUND)))

;; Oracle or owner confirms that a real-world research milestone
;; corresponding to a "passed" proposal has been achieved.
(define-public (confirm-milestone (proposal-id uint))
  (begin
    (asserts!
      (or (is-eq tx-sender CONTRACT-OWNER) (is-oracle tx-sender))
      ERR-NOT-AUTHORIZED)

    (match (map-get? proposals proposal-id)
      prop
        (begin
          (asserts! (is-eq (get status prop) "passed") ERR-INVALID-STATUS)
          (map-set proposals proposal-id
            (merge prop { status: "finalized" }))
          (print { event: "milestone-confirmed", proposal-id: proposal-id,
                   tier: (get tier prop), reward-ustx: (get reward-ustx prop) })
          (ok true))
      ERR-NOT-FOUND)))

;; Claim proportional STX reward for voting yes on a finalized milestone.
(define-public (claim-milestone-reward (proposal-id uint))
  (begin
    (try! (assert-not-paused))

    (match (map-get? proposals proposal-id)
      prop
        (begin
          (asserts! (is-eq (get status prop) "finalized") ERR-INVALID-STATUS)
          (asserts!
            (is-none (map-get? reward-claims
              { claimant: tx-sender, proposal-id: proposal-id }))
            ERR-REWARD-CLAIMED)

          (match (map-get? vote-records
                    { voter: tx-sender, proposal-id: proposal-id })
            vote-rec
              (begin
                (asserts! (get in-favor vote-rec) ERR-NOT-AUTHORIZED)

                (let (
                  (share
                    (if (> (get yes-votes prop) u0)
                      (/ (* (get power vote-rec) (get reward-ustx prop))
                         (get yes-votes prop))
                      u0))
                )
                  (asserts! (> share u0)                             ERR-ZERO-AMOUNT)
                  (asserts! (<= share (var-get treasury-balance))    ERR-INSUFFICIENT-BALANCE)

                  (map-set reward-claims
                    { claimant: tx-sender, proposal-id: proposal-id }
                    true)

                  (var-set treasury-balance
                    (- (var-get treasury-balance) share))

                  (try! (as-contract
                    (stx-transfer? share tx-sender tx-sender)))

                  (print { event: "milestone-reward-claimed",
                           proposal-id: proposal-id,
                           claimant: tx-sender, share: share })
                  (ok share)))
            ERR-NOT-FOUND))
      ERR-NOT-FOUND)))

;; ============================================================
;; Emergency governance
;; Registered oracles can immediately reject a fraudulent proposal
;; before its voting window closes.
;; ============================================================

(define-public (emergency-reject (proposal-id uint))
  (begin
    (asserts! (is-oracle tx-sender) ERR-NOT-AUTHORIZED)

    (match (map-get? proposals proposal-id)
      prop
        (begin
          (asserts! (is-eq (get status prop) "active") ERR-INVALID-STATUS)
          (map-set proposals proposal-id
            (merge prop { status: "rejected" }))
          (print { event: "emergency-rejected", proposal-id: proposal-id,
                   oracle: tx-sender })
          (ok true))
      ERR-NOT-FOUND)))

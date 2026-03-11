# TelomerX

TelomerX is a Clarity smart contract deployed on the Stacks blockchain that provides synthetic access to longevity science, anti-aging therapeutics, and life-extension research milestones. Users mint TLMX tokens backed by STX, stake them to earn protocol fee yield, and govern a treasury that funds real-world research milestone rewards.

---

## Table of Contents

- [Features](#features)
- [Token Economics](#token-economics)
- [Contract Architecture](#contract-architecture)
- [Contract Functions](#contract-functions)
  - [Read-Only Functions](#read-only-functions)
  - [Token Functions](#token-functions)
  - [Staking Functions](#staking-functions)
  - [Governance Functions](#governance-functions)
  - [Admin Functions](#admin-functions)
- [Error Codes](#error-codes)
- [Installation](#installation)
- [Deployment](#deployment)
- [Usage Examples](#usage-examples)

---

## Features

- **Synthetic Token Minting** — Deposit STX to receive TLMX tokens at a fixed exchange rate with a 1% protocol fee.
- **Token Burning** — Redeem TLMX for STX at any time, subject to a 0.5% burn fee.
- **Deflationary Transfers** — Every TLMX transfer burns 0.5% of the transferred amount, permanently reducing supply.
- **Staking with Yield** — Stake TLMX to earn a proportional share of protocol fees distributed as TLMX rewards. A ~10-day lock applies on each stake action.
- **Research Milestone Proposals** — Token holders with at least 1,000 TLMX can create governance proposals tied to real-world longevity research milestones across four scientific tiers.
- **On-chain Voting** — Stakers vote with their staked TLMX weight. Proposals require 10% quorum and a simple majority to pass within a ~14-day voting window.
- **Oracle Finalization** — Trusted research oracles confirm that off-chain milestones have been achieved, elevating a passed proposal to finalized status.
- **Milestone Rewards** — Users who voted yes on a finalized proposal claim a proportional share of the proposal's STX reward from the protocol treasury.
- **Emergency Rejection** — Registered oracles can immediately reject a fraudulent active proposal before voting closes.
- **Pausable Protocol** — The contract owner can pause all user-facing operations during emergencies.

---

## Token Economics

| Parameter | Value |
|---|---|
| Token Name | TelomerX |
| Symbol | TLMX |
| Decimals | 6 |
| Max Supply | 1,000,000 TLMX (1,000,000,000,000 base units) |
| Mint Price | 1 STX per TLMX |
| Protocol Fee on Mint | 1% (distributed to stakers) |
| Burn Rate on Transfer/Burn | 0.5% |
| Stake Lock Period | 1,440 blocks (~10 days) |
| Voting Period | 2,016 blocks (~14 days) |
| Min Stake to Propose | 1,000 TLMX |
| Quorum Requirement | 10% of total staked TLMX |

### Milestone Tiers

| Tier | ID | Description |
|---|---|---|
| Discovery | 1 | Early research finding |
| Preclinical | 2 | Animal or in-vitro validation |
| Clinical | 3 | Human trial phase |
| Approved | 4 | Regulatory approval or commercialization |

---

## Contract Architecture

```
TelomerX
├── Token Layer       (mint, burn, transfer, SIP-010 reads)
├── Staking Layer     (stake, unstake, claim-stake-rewards, reward index)
├── Governance Layer  (create-proposal, vote, finalize-proposal,
│                      confirm-milestone, claim-milestone-reward,
│                      emergency-reject)
└── Admin Layer       (set-paused, add-oracle, remove-oracle,
                       fund-treasury, withdraw-protocol-fees)
```

**Key data stores:**

- `balances` — TLMX token balances per principal.
- `stakes` — Staking position per principal including amount, unlock block, and reward debt.
- `proposals` — Milestone proposals indexed by auto-incrementing ID.
- `vote-records` — Immutable record of each vote cast (voter + proposal ID).
- `reward-claims` — Tracks whether a user has claimed rewards for a finalized proposal.
- `oracles` — Whitelist of trusted research oracle principals.

---

## Contract Functions

### Read-Only Functions

| Function | Parameters | Returns | Description |
|---|---|---|---|
| `get-total-supply` | none | `uint` | Current total TLMX supply in base units. |
| `get-balance` | `account principal` | `uint` | TLMX balance of an account. |
| `get-stake` | `account principal` | `optional {amount, unlock-block, reward-debt}` | Full staking position for an account. |
| `get-proposal` | `proposal-id uint` | `optional proposal` | Full proposal data by ID. |
| `get-proposal-nonce` | none | `uint` | Total number of proposals created. |
| `get-protocol-fee-pool` | none | `uint` | Accumulated protocol fees in uSTX pending withdrawal. |
| `get-treasury-balance` | none | `uint` | Treasury STX balance in uSTX available for milestone rewards. |
| `get-reward-index` | none | `uint` | Global staking reward index (scaled 1e12). |
| `get-total-staked` | none | `uint` | Total TLMX currently staked across all accounts. |
| `is-oracle` | `account principal` | `bool` | Whether an account is a registered oracle. |
| `is-paused` | none | `bool` | Whether the contract is currently paused. |
| `pending-stake-reward` | `account principal` | `uint` | Unclaimed staking reward in TLMX for an account. |
| `valid-tier` | `tier uint` | `bool` | Whether a tier value is within the valid range (1–4). |
| `tier-name` | `tier uint` | `string-ascii` | Human-readable name for a milestone tier. |
| `get-vote-record` | `voter principal`, `proposal-id uint` | `optional {power, in-favor}` | Vote record for a given voter and proposal. |
| `has-claimed-reward` | `claimant principal`, `proposal-id uint` | `bool` | Whether a user has claimed their milestone reward for a proposal. |
| `get-name` | none | `(ok "TelomerX")` | SIP-010 token name. |
| `get-symbol` | none | `(ok "TLMX")` | SIP-010 token symbol. |
| `get-decimals` | none | `(ok u6)` | SIP-010 decimal precision. |
| `get-token-uri` | none | `(ok (some "..."))` | SIP-010 token metadata URI. |

---

### Token Functions

#### `mint`

```
(mint (tlmx-amount uint)) -> (ok uint) | err
```

Deposits STX to receive TLMX tokens. The caller pays `tlmx-amount` STX plus a 1% protocol fee. The fee is distributed to current stakers via the global reward index and added to the fee pool. Fails if the contract is paused, the amount is zero, or minting would exceed max supply.

**Parameters:**
- `tlmx-amount` — Number of TLMX tokens to mint (in base units, 6 decimals).

**Returns:** Number of TLMX minted on success.

---

#### `burn`

```
(burn (tlmx-amount uint)) -> (ok uint) | err
```

Burns TLMX and returns STX to the caller. A 0.5% burn fee is deducted from the TLMX amount before calculating the STX return. The burned tokens reduce total supply permanently. Fails if the contract is paused, the amount is zero, or the caller has insufficient balance.

**Parameters:**
- `tlmx-amount` — Number of TLMX tokens to burn (in base units).

**Returns:** uSTX amount returned to the caller on success.

---

#### `transfer`

```
(transfer (amount uint) (sender principal) (recipient principal)) -> (ok true) | err
```

Transfers TLMX from `sender` to `recipient`. A 0.5% burn fee is deducted from the transferred amount; the recipient receives the net amount and the burned portion reduces total supply. The transaction sender must equal `sender`. Self-transfers are rejected.

**Parameters:**
- `amount` — TLMX amount to transfer (in base units).
- `sender` — Source principal; must equal `tx-sender`.
- `recipient` — Destination principal; must differ from `sender`.

**Returns:** `true` on success.

---

### Staking Functions

#### `stake`

```
(stake (amount uint)) -> (ok true) | err
```

Stakes TLMX tokens to earn a share of protocol fees. Pending rewards are settled before the stake is updated. Each call to `stake` resets the lock period to the current block plus 1,440 blocks (~10 days). Additional staking before the lock expires extends the lock to 10 days from the current block.

**Parameters:**
- `amount` — TLMX amount to stake (in base units).

**Returns:** `true` on success.

---

#### `unstake`

```
(unstake (amount uint)) -> (ok true) | err
```

Withdraws staked TLMX back to the caller's liquid balance. Pending rewards are settled before reducing the stake. Fails if the lock period has not expired or if the requested amount exceeds the staked balance.

**Parameters:**
- `amount` — TLMX amount to unstake (in base units).

**Returns:** `true` on success.

---

#### `claim-stake-rewards`

```
(claim-stake-rewards) -> (ok uint) | err
```

Settles and credits any pending staking rewards to the caller's liquid TLMX balance without unstaking. Fails if the caller has no active staking position or if the contract is paused.

**Returns:** TLMX reward amount credited on success.

---

### Governance Functions

#### `create-proposal`

```
(create-proposal
  (title       (string-ascii 80))
  (description (string-ascii 256))
  (tier        uint)
  (reward-ustx uint))
-> (ok uint) | err
```

Creates a new research milestone proposal. The caller must hold at least 1,000 TLMX (liquid balance) and the requested reward must not exceed the current treasury balance. The voting window opens immediately and closes after 2,016 blocks (~14 days).

**Parameters:**
- `title` — Short title, max 80 characters.
- `description` — Proposal description, max 256 characters.
- `tier` — Milestone tier (1 = Discovery, 2 = Preclinical, 3 = Clinical, 4 = Approved).
- `reward-ustx` — STX reward (in uSTX) to distribute among yes-voters if the milestone is confirmed.

**Returns:** The new proposal ID on success.

---

#### `vote`

```
(vote (proposal-id uint) (in-favor bool)) -> (ok uint) | err
```

Casts a vote on an active proposal. Voting power equals the caller's currently staked TLMX amount. Each account may vote only once per proposal. Voting closes after the proposal's `end-block`.

**Parameters:**
- `proposal-id` — ID of the target proposal.
- `in-favor` — `true` for yes, `false` for no.

**Returns:** The caller's voting power applied on success.

---

#### `finalize-proposal`

```
(finalize-proposal (proposal-id uint)) -> (ok (string-ascii 16)) | err
```

Finalizes an active proposal after its voting window has closed. Callable by the proposer, any registered oracle, or the contract owner. A proposal passes if total votes meet the 10% quorum threshold and yes-votes exceed no-votes; otherwise it is rejected.

**Parameters:**
- `proposal-id` — ID of the proposal to finalize.

**Returns:** The resulting status string (`"passed"` or `"rejected"`) on success.

---

#### `confirm-milestone`

```
(confirm-milestone (proposal-id uint)) -> (ok true) | err
```

Elevates a `"passed"` proposal to `"finalized"` status after an oracle or the contract owner verifies that the corresponding real-world research milestone has been achieved. Only finalized proposals allow reward claims.

**Parameters:**
- `proposal-id` — ID of a passed proposal.

**Returns:** `true` on success.

---

#### `claim-milestone-reward`

```
(claim-milestone-reward (proposal-id uint)) -> (ok uint) | err
```

Claims a proportional STX reward from the treasury for voting yes on a finalized milestone. The share is calculated as `(voter-power / total-yes-votes) * reward-ustx`. Each account may claim once per proposal.

**Parameters:**
- `proposal-id` — ID of a finalized proposal.

**Returns:** uSTX amount transferred to the caller on success.

---

#### `emergency-reject`

```
(emergency-reject (proposal-id uint)) -> (ok true) | err
```

Immediately rejects an active proposal before its voting window closes. Restricted to registered oracles. Intended to neutralize fraudulent or malicious proposals without waiting for the voting period to expire.

**Parameters:**
- `proposal-id` — ID of an active proposal to reject.

**Returns:** `true` on success.

---

### Admin Functions

#### `set-paused`

```
(set-paused (state bool)) -> (ok bool) | err
```

Pauses or unpauses all user-facing operations. When paused, `mint`, `burn`, `transfer`, `stake`, `unstake`, `claim-stake-rewards`, `create-proposal`, `vote`, and `claim-milestone-reward` all fail. Restricted to the contract owner.

**Parameters:**
- `state` — `true` to pause, `false` to unpause.

---

#### `add-oracle`

```
(add-oracle (oracle principal)) -> (ok true) | err
```

Registers a principal as a trusted research oracle authorized to finalize proposals, confirm milestones, and emergency-reject proposals. Restricted to the contract owner.

**Parameters:**
- `oracle` — Principal to whitelist.

---

#### `remove-oracle`

```
(remove-oracle (oracle principal)) -> (ok true) | err
```

Removes a principal from the oracle whitelist. Restricted to the contract owner.

**Parameters:**
- `oracle` — Principal to de-register.

---

#### `fund-treasury`

```
(fund-treasury (amount uint)) -> (ok uint) | err
```

Transfers STX from the contract owner into the protocol treasury to back future milestone rewards. Restricted to the contract owner.

**Parameters:**
- `amount` — uSTX amount to deposit.

**Returns:** Amount deposited on success.

---

#### `withdraw-protocol-fees`

```
(withdraw-protocol-fees (amount uint)) -> (ok uint) | err
```

Withdraws accumulated protocol fees (collected from minting) from the fee pool to the contract owner's address. Cannot exceed the current fee pool balance. Restricted to the contract owner.

**Parameters:**
- `amount` — uSTX amount to withdraw.

**Returns:** Amount withdrawn on success.

---

## Error Codes

| Code | Constant | Description |
|---|---|---|
| u100 | ERR-NOT-OWNER | Caller is not the contract owner. |
| u101 | ERR-NOT-FOUND | Proposal or vote record does not exist. |
| u102 | ERR-ALREADY-EXISTS | Self-transfer attempted; sender equals recipient. |
| u103 | ERR-INSUFFICIENT-BALANCE | Insufficient token or treasury balance. |
| u104 | ERR-ZERO-AMOUNT | Amount parameter must be greater than zero. |
| u105 | ERR-NOT-AUTHORIZED | Caller lacks permission for this operation. |
| u106 | ERR-INVALID-STATUS | Proposal is not in the required status for this action. |
| u107 | ERR-ALREADY-VOTED | Caller has already voted on this proposal. |
| u108 | ERR-VOTING-CLOSED | Voting window has ended. |
| u109 | ERR-VOTING-OPEN | Voting window is still open; cannot finalize yet. |
| u110 | ERR-PROPOSAL-EXPIRED | Reserved for future expiry logic. |
| u111 | ERR-REWARD-CLAIMED | Caller has already claimed the reward for this proposal. |
| u112 | ERR-NOT-STAKED | Caller has no active staking position. |
| u113 | ERR-LOCK-ACTIVE | Stake lock period has not yet expired. |
| u114 | ERR-PAUSED | Contract is currently paused. |
| u115 | ERR-INVALID-TIER | Tier value is outside the valid range (1–4). |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) v2.x or later
- [Node.js](https://nodejs.org/) v18 or later (optional, for client scripts)
- A Stacks wallet with STX for deployment (mainnet/testnet)

### Install Clarinet

```bash
# macOS / Linux via Homebrew
brew install clarinet

# Or via cargo
cargo install clarinet
```

### Clone and Set Up

```bash
git clone https://github.com/your-org/telomerx
cd telomerx
```

### Initialize a Clarinet Project (if starting fresh)

```bash
clarinet new telomerx
cd telomerx
# Copy telomerx.clar into contracts/
cp ../telomerx.clar contracts/telomerx.clar
```

### Run Tests

```bash
clarinet test
```

### Check the Contract

```bash
clarinet check
```

### Launch the REPL

```bash
clarinet console
```

---

## Deployment

### Testnet Deployment

1. Configure your deployer wallet in `settings/Devnet.toml` and `settings/Testnet.toml`.

2. Add the contract to `Clarinet.toml`:

```toml
[contracts.telomerx]
path = "contracts/telomerx.clar"
clarity_version = 2
epoch = "2.5"
```

3. Deploy to testnet using the Stacks CLI:

```bash
stacks-cli deploy \
  --contract-name telomerx \
  --contract-file contracts/telomerx.clar \
  --network testnet \
  --fee 10000
```

Or with Clarinet's deployment plans:

```bash
clarinet deployments generate --testnet
clarinet deployments apply --testnet
```

4. Verify deployment by checking the contract on the [Stacks Testnet Explorer](https://explorer.stacks.co/?chain=testnet).

### Mainnet Deployment

1. Ensure your `settings/Mainnet.toml` deployer account is funded with sufficient STX to cover the deployment fee.

2. Generate and review the mainnet deployment plan:

```bash
clarinet deployments generate --mainnet
```

3. Apply the deployment:

```bash
clarinet deployments apply --mainnet
```

4. After deployment, fund the treasury before creating any proposals:

```clarity
(contract-call? .telomerx fund-treasury u10000000000)
```

5. Register at least one oracle before enabling governance:

```clarity
(contract-call? .telomerx add-oracle 'SP...<oracle-principal>)
```

---

## Usage Examples

### Mint TLMX

```clarity
;; Mint 100 TLMX (100_000_000 base units)
;; Cost: 100 STX + 1% fee = 101 STX
(contract-call? .telomerx mint u100000000)
```

### Stake TLMX

```clarity
;; Stake 50 TLMX
(contract-call? .telomerx stake u50000000)
```

### Create a Research Milestone Proposal

```clarity
;; Propose a Clinical trial milestone with a 500 STX reward
(contract-call? .telomerx create-proposal
  "Phase II Trial: Telomere Elongation Compound X"
  "Clinical validation of Compound X in extending telomere length in adults over 60."
  u3         ;; TIER-CLINICAL
  u500000000 ;; 500 STX in uSTX
)
```

### Vote on a Proposal

```clarity
;; Vote yes on proposal ID 1
(contract-call? .telomerx vote u1 true)
```

### Finalize and Confirm a Milestone

```clarity
;; Finalize after voting window closes
(contract-call? .telomerx finalize-proposal u1)

;; Oracle confirms real-world milestone achieved
(contract-call? .telomerx confirm-milestone u1)
```

### Claim a Milestone Reward

```clarity
;; Claim proportional STX reward for voting yes on proposal 1
(contract-call? .telomerx claim-milestone-reward u1)
```

### Claim Staking Rewards

```clarity
(contract-call? .telomerx claim-stake-rewards)
```

### Unstake TLMX

```clarity
;; Unstake 50 TLMX after lock period expires
(contract-call? .telomerx unstake u50000000)
```

---

## License

MIT
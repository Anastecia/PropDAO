# Property DAO Smart Contract

A decentralized autonomous organization (DAO) for managing property maintenance through community-driven proposals, contractor bidding, and secure escrow payments.

## Overview

The Property DAO smart contract enables property owners and stakeholders to collectively manage maintenance projects through a governance token system. The contract facilitates the entire lifecycle of property maintenance projects, from proposal creation to contractor payment.

## Features

- **Governance Token System**: Stakeholders receive governance tokens for voting rights
- **Proposal Management**: Token holders can create and vote on maintenance proposals
- **Contractor Registration**: Vetted contractors can register to bid on approved projects
- **Competitive Bidding**: Registered contractors submit bids for approved proposals
- **Secure Escrow**: Funds are held in escrow until project completion
- **Multi-Stage Workflow**: Proposals progress through voting, bidding, funding, and completion stages

## Contract Architecture

### Token System

The contract uses a fungible token (`prop-gov-token`) for governance:
- Token holders can create proposals
- Voting power is proportional to token balance
- 25% quorum required for proposal approval

### Proposal Lifecycle

```
1. VOTING → Token holders vote on proposal
2. BIDDING → Approved proposals accept contractor bids
3. FUNDED → Winning bid selected, funds held in escrow
4. COMPLETE → Work verified, payment released to contractor
5. FAILED → Proposal didn't meet quorum
```

## Core Functions

### Administrative Functions

#### `register-contractor`
```clarity
(register-contractor (who principal))
```
Registers a contractor to bid on projects. Only callable by contract owner.

**Parameters:**
- `who`: Principal address of the contractor

**Requirements:**
- Caller must be contract owner
- Principal must be valid (not contract owner or DAO treasury)

#### `mint-gov-tokens`
```clarity
(mint-gov-tokens (recipient principal) (amount uint))
```
Mints governance tokens to stakeholders. Only callable by contract owner.

**Parameters:**
- `recipient`: Principal to receive tokens
- `amount`: Number of tokens to mint (max 1,000,000,000,000 per mint)

**Requirements:**
- Caller must be contract owner
- Amount must be positive and within limits
- Recipient must be valid principal

### Proposal Functions

#### `create-proposal`
```clarity
(create-proposal (description (string-utf8 256)))
```
Creates a new maintenance proposal.

**Parameters:**
- `description`: Description of the maintenance work (minimum 10 characters)

**Returns:** Proposal ID

**Requirements:**
- Caller must hold governance tokens
- Description must meet minimum length requirement

#### `vote-on-proposal`
```clarity
(vote-on-proposal (proposal-id uint))
```
Vote on an active proposal. Voting weight equals token balance.

**Parameters:**
- `proposal-id`: ID of the proposal to vote on

**Requirements:**
- Proposal must be in "voting" status
- Caller must hold governance tokens
- Caller hasn't already voted on this proposal

#### `tally-proposal-votes`
```clarity
(tally-proposal-votes (proposal-id uint))
```
Tallies votes and determines if proposal passes. Only callable by contract owner.

**Parameters:**
- `proposal-id`: ID of the proposal to tally

**Requirements:**
- Caller must be contract owner
- Proposal must be in "voting" status
- Moves to "bidding" if 25% quorum met, otherwise "failed"

### Bidding Functions

#### `submit-bid`
```clarity
(submit-bid (proposal-id uint) (amount uint) (details (string-utf8 128)))
```
Registered contractors submit bids for approved proposals.

**Parameters:**
- `proposal-id`: ID of the proposal
- `amount`: Bid amount in microSTX
- `details`: Description of bid approach (non-empty)

**Requirements:**
- Proposal must be in "bidding" status
- Caller must be registered contractor
- Amount must be positive
- Details must not be empty

#### `select-winning-bid`
```clarity
(select-winning-bid (proposal-id uint) (contractor principal))
```
Selects winning bid and moves to escrow. Only callable by contract owner.

**Parameters:**
- `proposal-id`: ID of the proposal
- `contractor`: Principal of the winning contractor

**Requirements:**
- Caller must be contract owner
- Proposal must be in "bidding" status
- No winning bid already selected
- Contractor must be valid principal

### Payment Functions

#### `fund-job-escrow`
```clarity
(fund-job-escrow (proposal-id uint))
```
Transfers funds to escrow for the selected bid. Only callable by contract owner.

**Parameters:**
- `proposal-id`: ID of the funded proposal

**Requirements:**
- Caller must be contract owner
- Proposal must be in "funded" status
- Escrow amount must be positive

#### `release-escrow-payment`
```clarity
(release-escrow-payment (proposal-id uint))
```
Releases escrow payment to contractor upon work completion. Only callable by contract owner.

**Parameters:**
- `proposal-id`: ID of the completed proposal

**Requirements:**
- Caller must be contract owner
- Proposal must be in "funded" status
- Escrow amount must be positive
- Marks proposal as "complete" and cleans up escrow

### Read-Only Functions

#### `get-proposal-details`
```clarity
(get-proposal-details (proposal-id uint))
```
Returns full details of a proposal.

#### `is-contractor-registered`
```clarity
(is-contractor-registered (who principal))
```
Checks if a principal is a registered contractor.

#### `get-bid`
```clarity
(get-bid (proposal-id uint) (contractor principal))
```
Returns bid details for a specific contractor and proposal.

#### `get-job-escrow-amount`
```clarity
(get-job-escrow-amount (proposal-id uint))
```
Returns the escrow amount for a proposal.

#### `has-voted`
```clarity
(has-voted (proposal-id uint) (voter principal))
```
Checks if a principal has voted on a specific proposal.

#### `get-gov-token-balance`
```clarity
(get-gov-token-balance (who principal))
```
Returns governance token balance for a principal.

#### `get-total-supply`
```clarity
(get-total-supply)
```
Returns total supply of governance tokens.

#### `get-next-proposal-id`
```clarity
(get-next-proposal-id)
```
Returns the next available proposal ID.

## Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| 401 | ERR_NOT_AUTHORIZED | Caller lacks required permissions |
| 402 | ERR_PROPOSAL_NOT_FOUND | Proposal ID doesn't exist |
| 403 | ERR_VOTING_NOT_OPEN | Proposal not in voting status |
| 404 | ERR_ALREADY_VOTED | Caller has already voted |
| 405 | ERR_CONTRACTOR_NOT_REGISTERED | Contractor not registered |
| 406 | ERR_PROPOSAL_NOT_APPROVED | Proposal not approved/funded |
| 407 | ERR_JOB_ALREADY_FUNDED | Job already has escrow |
| 408 | ERR_JOB_NOT_FUNDED | No escrow found for job |
| 409 | ERR_BIDDING_NOT_OPEN | Proposal not accepting bids |
| 410 | ERR_BID_NOT_FOUND | Bid doesn't exist |
| 411 | ERR_WINNING_BID_ALREADY_SELECTED | Winning bid already chosen |
| 412 | ERR_INSUFFICIENT_TOKENS | Caller lacks required tokens |
| 413 | ERR_INVALID_STATUS | Proposal in wrong status |
| 414 | ERR_INVALID_AMOUNT | Amount is zero or exceeds limits |
| 415 | ERR_INVALID_PRINCIPAL | Principal address is invalid |
| 416 | ERR_EMPTY_DESCRIPTION | Description too short or empty |

## Usage Example

### 1. Setup Phase
```clarity
;; Contract owner mints tokens to stakeholders
(contract-call? .prop-dao mint-gov-tokens 'SP1... u1000)
(contract-call? .prop-dao mint-gov-tokens 'SP2... u2000)

;; Register contractors
(contract-call? .prop-dao register-contractor 'SP3...)
(contract-call? .prop-dao register-contractor 'SP4...)
```

### 2. Proposal Phase
```clarity
;; Stakeholder creates proposal
(contract-call? .prop-dao create-proposal u"Repair roof damage from storm")
;; Returns: (ok u0) - proposal ID 0

;; Stakeholders vote
(contract-call? .prop-dao vote-on-proposal u0)

;; Owner tallies votes
(contract-call? .prop-dao tally-proposal-votes u0)
```

### 3. Bidding Phase
```clarity
;; Contractors submit bids
(contract-call? .prop-dao submit-bid u0 u50000 u"Complete roof repair with 5-year warranty")
(contract-call? .prop-dao submit-bid u0 u45000 u"Quick repair with premium materials")

;; Owner selects winning bid
(contract-call? .prop-dao select-winning-bid u0 'SP3...)
```

### 4. Payment Phase
```clarity
;; Owner funds escrow
(contract-call? .prop-dao fund-job-escrow u0)

;; After work completion, owner releases payment
(contract-call? .prop-dao release-escrow-payment u0)
```

## Security Features

- **Input Validation**: All inputs are validated before processing
- **Authorization Checks**: Critical functions restricted to contract owner
- **State Machine**: Proposals follow strict status progression
- **Double-Vote Prevention**: Users cannot vote twice on same proposal
- **Escrow Protection**: Funds locked until work verified
- **Principal Validation**: Prevents invalid addresses from participation
- **Amount Limits**: Prevents excessive token minting or invalid bids

## Development

### Requirements
- Clarinet 0.31.1 or compatible version
- Stacks blockchain development environment

### Testing
```bash
# Check contract syntax and analysis
clarinet check

# Run unit tests
clarinet test

# Deploy to testnet
clarinet deploy --testnet
```

## License

This contract is provided as-is for educational and development purposes.

## Contributing

Contributions are welcome! Please ensure all changes pass `clarinet check` without errors or warnings.

## Support

For issues or questions, please refer to the Stacks documentation at https://docs.stacks.co
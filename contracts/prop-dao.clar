;; prop-dao.clar
;; A DAO for managing property maintenance with proposals, bidding, and escrow.

(define-constant CONTRACT_OWNER tx-sender)
(define-constant DAO_TREASURY (as-contract tx-sender))

;; --- Errors
(define-constant ERR_NOT_AUTHORIZED (err u401))
(define-constant ERR_PROPOSAL_NOT_FOUND (err u402))
(define-constant ERR_VOTING_NOT_OPEN (err u403))
(define-constant ERR_ALREADY_VOTED (err u404))
(define-constant ERR_CONTRACTOR_NOT_REGISTERED (err u405))
(define-constant ERR_PROPOSAL_NOT_APPROVED (err u406))
(define-constant ERR_JOB_ALREADY_FUNDED (err u407))
(define-constant ERR_JOB_NOT_FUNDED (err u408))
(define-constant ERR_BIDDING_NOT_OPEN (err u409))
(define-constant ERR_BID_NOT_FOUND (err u410))
(define-constant ERR_WINNING_BID_ALREADY_SELECTED (err u411))
(define-constant ERR_INSUFFICIENT_TOKENS (err u412))
(define-constant ERR_INVALID_STATUS (err u413))
(define-constant ERR_INVALID_AMOUNT (err u414))
(define-constant ERR_INVALID_PRINCIPAL (err u415))
(define-constant ERR_EMPTY_DESCRIPTION (err u416))

;; --- Tokens and Data
(define-fungible-token prop-gov-token)
(define-data-var next-proposal-id uint u0)

;; --- Constants for validation
(define-constant MAX_MINT_AMOUNT u1000000000000) ;; 1 million tokens max per mint
(define-constant MIN_DESCRIPTION_LENGTH u10)

;; --- Maps
(define-map registered-contractors principal bool)

(define-map proposals uint {
    proposer: principal,
    description: (string-utf8 256),
    status: (string-ascii 16),
    votes-for: uint,
    winning-bid-id: (optional uint),
    selected-contractor: (optional principal)
})

(define-map proposal-votes 
    {proposal-id: uint, voter: principal} 
    bool
)

(define-map bids 
    {proposal-id: uint, contractor: principal} 
    {amount: uint, details: (string-utf8 128)}
)

(define-map job-escrow uint uint)

;; --- Helper Functions ---
(define-private (is-valid-principal (who principal))
    (not (is-eq who CONTRACT_OWNER))
)

(define-private (is-valid-description (desc (string-utf8 256)))
    (>= (len desc) MIN_DESCRIPTION_LENGTH)
)

(define-private (is-valid-bid-details (details (string-utf8 128)))
    (> (len details) u0)
)

;; --- Admin & Setup ---
(define-public (register-contractor (who principal))
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
        (asserts! (is-valid-principal who) ERR_INVALID_PRINCIPAL)
        (asserts! (not (is-eq who DAO_TREASURY)) ERR_INVALID_PRINCIPAL)
        (ok (map-set registered-contractors who true))
    )
)

(define-public (mint-gov-tokens (recipient principal) (amount uint))
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
        (asserts! (> amount u0) ERR_INVALID_AMOUNT)
        (asserts! (<= amount MAX_MINT_AMOUNT) ERR_INVALID_AMOUNT)
        (asserts! (is-valid-principal recipient) ERR_INVALID_PRINCIPAL)
        (ft-mint? prop-gov-token amount recipient)
    )
)

;; --- Proposal and Voting ---
(define-public (create-proposal (description (string-utf8 256)))
    (let (
        (proposer tx-sender) 
        (proposal-id (var-get next-proposal-id))
        (token-balance (ft-get-balance prop-gov-token proposer))
    )
        (asserts! (> token-balance u0) ERR_INSUFFICIENT_TOKENS)
        (asserts! (is-valid-description description) ERR_EMPTY_DESCRIPTION)
        (map-set proposals proposal-id {
            proposer: proposer,
            description: description,
            status: "voting",
            votes-for: u0,
            winning-bid-id: none,
            selected-contractor: none
        })
        (var-set next-proposal-id (+ proposal-id u1))
        (ok proposal-id)
    )
)

(define-public (vote-on-proposal (proposal-id uint))
    (let (
        (voter tx-sender)
        (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
        (vote-weight (ft-get-balance prop-gov-token voter))
    )
        (asserts! (is-eq (get status proposal) "voting") ERR_VOTING_NOT_OPEN)
        (asserts! (> vote-weight u0) ERR_INSUFFICIENT_TOKENS)
        (asserts! (is-none (map-get? proposal-votes {proposal-id: proposal-id, voter: voter})) ERR_ALREADY_VOTED)
        (map-set proposal-votes {proposal-id: proposal-id, voter: voter} true)
        (map-set proposals proposal-id (merge proposal {votes-for: (+ (get votes-for proposal) vote-weight)}))
        (ok true)
    )
)

(define-public (tally-proposal-votes (proposal-id uint))
    (let (
        (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
        (total-supply (ft-get-supply prop-gov-token))
        (quorum (/ total-supply u4))
    )
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
        (asserts! (is-eq (get status proposal) "voting") ERR_VOTING_NOT_OPEN)
        (asserts! (> total-supply u0) ERR_INSUFFICIENT_TOKENS)
        (if (>= (get votes-for proposal) quorum)
            (begin
                (map-set proposals proposal-id (merge proposal {status: "bidding"}))
                (ok true)
            )
            (begin
                (map-set proposals proposal-id (merge proposal {status: "failed"}))
                (ok false)
            )
        )
    )
)

;; --- Bidding and Job Management ---
(define-public (submit-bid (proposal-id uint) (amount uint) (details (string-utf8 128)))
    (let (
        (contractor tx-sender)
        (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
        (is-registered (default-to false (map-get? registered-contractors contractor)))
    )
        (asserts! (is-eq (get status proposal) "bidding") ERR_BIDDING_NOT_OPEN)
        (asserts! is-registered ERR_CONTRACTOR_NOT_REGISTERED)
        (asserts! (> amount u0) ERR_INVALID_AMOUNT)
        (asserts! (is-valid-bid-details details) ERR_EMPTY_DESCRIPTION)
        (map-set bids {proposal-id: proposal-id, contractor: contractor} {amount: amount, details: details})
        (ok true)
    )
)

(define-public (select-winning-bid (proposal-id uint) (contractor principal))
    (let (
        (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
        (bid (unwrap! (map-get? bids {proposal-id: proposal-id, contractor: contractor}) ERR_BID_NOT_FOUND))
    )
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
        (asserts! (is-eq (get status proposal) "bidding") ERR_BIDDING_NOT_OPEN)
        (asserts! (is-none (get winning-bid-id proposal)) ERR_WINNING_BID_ALREADY_SELECTED)
        (asserts! (is-valid-principal contractor) ERR_INVALID_PRINCIPAL)
        (map-set proposals proposal-id (merge proposal {
            status: "funded", 
            winning-bid-id: (some u1), 
            selected-contractor: (some contractor)
        }))
        (map-set job-escrow proposal-id (get amount bid))
        (ok true)
    )
)

(define-public (fund-job-escrow (proposal-id uint))
    (let (
        (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
        (escrow-amount (unwrap! (map-get? job-escrow proposal-id) ERR_JOB_NOT_FUNDED))
    )
        (asserts! (is-eq (get status proposal) "funded") ERR_INVALID_STATUS)
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
        (asserts! (> escrow-amount u0) ERR_INVALID_AMOUNT)
        (try! (stx-transfer? escrow-amount tx-sender DAO_TREASURY))
        (ok true)
    )
)

(define-public (release-escrow-payment (proposal-id uint))
    (let (
        (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
        (contractor (unwrap! (get selected-contractor proposal) ERR_PROPOSAL_NOT_APPROVED))
        (escrow-amount (unwrap! (map-get? job-escrow proposal-id) ERR_JOB_NOT_FUNDED))
    )
        (asserts! (is-eq (get status proposal) "funded") ERR_INVALID_STATUS)
        (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_NOT_AUTHORIZED)
        (asserts! (> escrow-amount u0) ERR_INVALID_AMOUNT)
        (try! (as-contract (stx-transfer? escrow-amount tx-sender contractor)))
        (map-set proposals proposal-id (merge proposal {status: "complete"}))
        (map-delete job-escrow proposal-id)
        (ok true)
    )
)

;; --- Read-Only Functions ---
(define-read-only (get-proposal-details (proposal-id uint)) 
    (map-get? proposals proposal-id)
)

(define-read-only (is-contractor-registered (who principal)) 
    (default-to false (map-get? registered-contractors who))
)

(define-read-only (get-bid (proposal-id uint) (contractor principal)) 
    (map-get? bids {proposal-id: proposal-id, contractor: contractor})
)

(define-read-only (get-job-escrow-amount (proposal-id uint)) 
    (map-get? job-escrow proposal-id)
)

(define-read-only (has-voted (proposal-id uint) (voter principal))
    (default-to false (map-get? proposal-votes {proposal-id: proposal-id, voter: voter}))
)

(define-read-only (get-gov-token-balance (who principal))
    (ft-get-balance prop-gov-token who)
)

(define-read-only (get-total-supply)
    (ft-get-supply prop-gov-token)
)

(define-read-only (get-next-proposal-id)
    (var-get next-proposal-id)
)
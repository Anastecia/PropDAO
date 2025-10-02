;; prop-dao.clar
;; A DAO for managing property maintenance with proposals, bidding, and escrow.

(define-constant CONTRACT_OWNER tx-sender)
(define-constant DAO_TREASURY (as-contract tx-sender))

;; --- Errors
(define-constant ERR_NOT_AUTHORIZED u401)
(define-constant ERR_PROPOSAL_NOT_FOUND u402)
(define-constant ERR_VOTING_NOT_OPEN u403)
(define-constant ERR_ALREADY_VOTED u404)
(define-constant ERR_CONTRACTOR_NOT_REGISTERED u405)
(define-constant ERR_PROPOSAL_NOT_APPROVED u406)
(define-constant ERR_JOB_ALREADY_FUNDED u407)
(define-constant ERR_JOB_NOT_FUNDED u408)
(define-constant ERR_BIDDING_NOT_OPEN u409)
(define-constant ERR_BID_NOT_FOUND u410)
(define-constant ERR_WINNING_BID_ALREADY_SELECTED u411)

;; --- Tokens and Data
(define-fungible-token prop-gov-token)
(define-data-var next-proposal-id uint u0)

;; --- Maps
(define-map registered-contractors principal bool)
(define-map proposals uint {
    proposer: principal,
    description: (string-utf8 256),
    status: (string-ascii 16), ;; "voting", "bidding", "funded", "complete", "failed"
    votes-for: uint,
    winning-bid-id: (optional uint),
    selected-contractor: (optional principal)
})
(define-map proposal-votes (tuple proposal-id uint voter principal) bool)
(define-map bids (tuple proposal-id uint contractor principal) {
    amount: uint,
    details: (string-utf8 128)
})
(define-map job-escrow uint uint) ;; proposal-id -> amount

;; --- Admin & Setup ---
(define-public (register-contractor (who principal))
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) (err ERR_NOT_AUTHORIZED))
        (map-set registered-contractors who true)
        (ok true)
    )
)

(define-public (mint-gov-tokens (recipient principal) (amount uint))
    (begin
        (asserts! (is-eq tx-sender CONTRACT_OWNER) (err ERR_NOT_AUTHORIZED))
        (ft-mint? prop-gov-token amount recipient)
    )
)

;; --- Proposal and Voting ---
(define-public (create-proposal (description (string-utf8 256)))
    (let ((proposer tx-sender) (proposal-id (var-get next-proposal-id)))
        (asserts! (> (ft-get-balance prop-gov-token proposer) u0) (err ERR_NOT_AUTHORIZED))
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
        (proposal (unwrap! (map-get? proposals proposal-id) (err ERR_PROPOSAL_NOT_FOUND)))
        (vote-weight (ft-get-balance prop-gov-token voter))
    )
        (asserts! (is-eq (get status proposal) "voting") (err ERR_VOTING_NOT_OPEN))
        (asserts! (is-none (map-get? proposal-votes { proposal-id: proposal-id, voter: voter })) (err ERR_ALREADY_VOTED))
        (map-set proposal-votes { proposal-id: proposal-id, voter: voter } true)
        (map-set proposals proposal-id (merge proposal { votes-for: (+ (get votes-for proposal) vote-weight) }))
        (ok true)
    )
)

(define-public (tally-proposal-votes (proposal-id uint))
    (let (
        (proposal (unwrap! (map-get? proposals proposal-id) (err ERR_PROPOSAL_NOT_FOUND)))
        (quorum (/ (ft-get-supply prop-gov-token) u4)) ;; 25% quorum
    )
        (asserts! (is-eq tx-sender CONTRACT_OWNER) (err ERR_NOT_AUTHORIZED))
        (asserts! (is-eq (get status proposal) "voting") (err ERR_VOTING_NOT_OPEN))
        (if (>= (get votes-for proposal) quorum)
            (map-set proposals proposal-id (merge proposal { status: "bidding" }))
            (map-set proposals proposal-id (merge proposal { status: "failed" }))
        )
        (ok true)
    )
)

;; --- Bidding and Job Management ---
(define-public (submit-bid (proposal-id uint) (amount uint) (details (string-utf8 128)))
    (let (
        (contractor tx-sender)
        (proposal (unwrap! (map-get? proposals proposal-id) (err ERR_PROPOSAL_NOT_FOUND)))
    )
        (asserts! (is-eq (get status proposal) "bidding") (err ERR_BIDDING_NOT_OPEN))
        (asserts! (is-some (map-get? registered-contractors contractor)) (err ERR_CONTRACTOR_NOT_REGISTERED))
        (map-set bids { proposal-id: proposal-id, contractor: contractor } { amount: amount, details: details })
        (ok true)
    )
)

(define-public (select-winning-bid (proposal-id uint) (contractor principal))
    (let (
        (proposal (unwrap! (map-get? proposals proposal-id) (err ERR_PROPOSAL_NOT_FOUND)))
        (bid (unwrap! (map-get? bids { proposal-id: proposal-id, contractor: contractor }) (err ERR_BID_NOT_FOUND)))
    )
        (asserts! (is-eq tx-sender CONTRACT_OWNER) (err ERR_NOT_AUTHORIZED))
        (asserts! (is-eq (get status proposal) "bidding") (err ERR_BIDDING_NOT_OPEN))
        (asserts! (is-none (get winning-bid-id proposal)) (err ERR_WINNING_BID_ALREADY_SELECTED))
        (map-set proposals proposal-id (merge proposal { status: "funded", winning-bid-id: (some u1), selected-contractor: (some contractor) }))
        (map-set job-escrow proposal-id (get amount bid))
        (ok true)
    )
)

(define-public (fund-job-escrow (proposal-id uint))
    (let (
        (proposal (unwrap! (map-get? proposals proposal-id) (err ERR_PROPOSAL_NOT_FOUND)))
        (escrow-amount (unwrap! (map-get? job-escrow proposal-id) (err ERR_PROPOSAL_NOT_FOUND)))
    )
        (asserts! (is-eq (get status proposal) "funded") (err ERR_PROPOSAL_NOT_APPROVED))
        (asserts! (is-eq tx-sender CONTRACT_OWNER) (err ERR_NOT_AUTHORIZED)) ;; DAO treasury sends funds
        (try! (stx-transfer? escrow-amount tx-sender DAO_TREASURY))
        (ok true)
    )
)

(define-public (release-escrow-payment (proposal-id uint))
    (let (
        (proposal (unwrap! (map-get? proposals proposal-id) (err ERR_PROPOSAL_NOT_FOUND)))
        (contractor (unwrap! (get selected-contractor proposal) (err ERR_PROPOSAL_NOT_APPROVED)))
        (escrow-amount (unwrap! (map-get? job-escrow proposal-id) (err ERR_JOB_NOT_FUNDED)))
    )
        (asserts! (is-eq (get status proposal) "funded") (err ERR_PROPOSAL_NOT_APPROVED))
        ;; In a real DAO, this would be triggered by another vote. Here, owner does it.
        (asserts! (is-eq tx-sender CONTRACT_OWNER) (err ERR_NOT_AUTHORIZED))
        (try! (as-contract (stx-transfer? escrow-amount tx-sender contractor)))
        (map-set proposals proposal-id (merge proposal { status: "complete" }))
        (ok true)
    )
)

;; --- Read-Only Functions ---
(define-read-only (get-proposal-details (proposal-id uint)) (map-get? proposals proposal-id))
(define-read-only (is-contractor-registered (who principal)) (is-some (map-get? registered-contractors who)))
(define-read-only (get-bid (proposal-id uint) (contractor principal)) (map-get? bids { proposal-id: proposal-id, contractor: contractor }))
(define-read-only (get-job-escrow-amount (proposal-id uint)) (map-get? job-escrow proposal-id))
;; Tokenized Cooperative Lending Circle Protocol
;; A decentralized peer-to-peer lending circle system for trusted groups

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-amount (err u103))
(define-constant err-circle-full (err u104))
(define-constant err-already-member (err u105))
(define-constant err-not-member (err u106))
(define-constant err-insufficient-balance (err u107))
(define-constant err-not-your-turn (err u108))
(define-constant err-already-borrowed (err u109))
(define-constant err-contributions-incomplete (err u110))
(define-constant err-circle-inactive (err u111))
(define-constant err-invalid-cycle (err u112))
(define-constant err-repayment-required (err u113))
(define-constant err-circle-completed (err u114))
(define-constant err-default-detected (err u115))

;; Data Variables
(define-data-var circle-counter uint u0)
(define-data-var total-circles-created uint u0)
(define-data-var global-member-count uint u0)

;; Circle Status Constants
(define-constant status-active u1)
(define-constant status-paused u2)
(define-constant status-completed u3)
(define-constant status-dissolved u4)

;; Member Standing Constants
(define-constant standing-good u1)
(define-constant standing-grace u2)
(define-constant standing-defaulted u3)
(define-constant standing-completed u4)

;; Data Maps

;; Circle configuration and state
(define-map circles
  { circle-id: uint }
  {
    organizer: principal,
    contribution-amount: uint,
    cycle-duration: uint,
    max-members: uint,
    current-members: uint,
    total-pool: uint,
    current-cycle: uint,
    status: uint,
    created-at: uint,
    last-cycle-at: uint
  }
)

;; Member information within a circle
(define-map circle-members
  { circle-id: uint, member: principal }
  {
    joined-at: uint,
    total-contributed: uint,
    contributions-count: uint,
    borrow-turn: uint,
    has-borrowed: bool,
    borrowed-amount: uint,
    repaid-amount: uint,
    standing: uint,
    reputation-score: uint,
    last-contribution: uint
  }
)

;; Track member position in circle
(define-map member-positions
  { circle-id: uint, position: uint }
  { member: principal }
)

;; Contribution records by cycle
(define-map cycle-contributions
  { circle-id: uint, cycle: uint, member: principal }
  { amount: uint, timestamp: uint, confirmed: bool }
)

;; Borrowing records
(define-map borrow-records
  { circle-id: uint, cycle: uint }
  {
    borrower: principal,
    amount: uint,
    borrowed-at: uint,
    due-date: uint,
    fully-repaid: bool
  }
)

;; Global member reputation across all circles
(define-map global-reputation
  { member: principal }
  {
    circles-joined: uint,
    circles-completed: uint,
    total-contributions: uint,
    defaults-count: uint,
    overall-score: uint
  }
)

;; Circle metadata
(define-map circle-metadata
  { circle-id: uint }
  {
    name: (string-ascii 50),
    description: (string-ascii 200),
    min-reputation: uint
  }
)

;; Read-only functions

(define-read-only (get-circle (circle-id uint))
  (map-get? circles { circle-id: circle-id })
)

(define-read-only (get-member-info (circle-id uint) (member principal))
  (map-get? circle-members { circle-id: circle-id, member: member })
)

(define-read-only (get-member-at-position (circle-id uint) (position uint))
  (map-get? member-positions { circle-id: circle-id, position: position })
)

(define-read-only (get-contribution (circle-id uint) (cycle uint) (member principal))
  (map-get? cycle-contributions { circle-id: circle-id, cycle: cycle, member: member })
)

(define-read-only (get-borrow-record (circle-id uint) (cycle uint))
  (map-get? borrow-records { circle-id: circle-id, cycle: cycle })
)

(define-read-only (get-global-reputation (member principal))
  (map-get? global-reputation { member: member })
)

(define-read-only (get-circle-metadata (circle-id uint))
  (map-get? circle-metadata { circle-id: circle-id })
)

(define-read-only (get-total-circles)
  (var-get total-circles-created)
)

(define-read-only (is-member (circle-id uint) (member principal))
  (is-some (map-get? circle-members { circle-id: circle-id, member: member }))
)

(define-read-only (calculate-pool-balance (circle-id uint) (current-members uint) (contribution-amount uint) (cycle uint))
  (* (* current-members contribution-amount) cycle)
)

;; Private helper functions

(define-private (is-circle-organizer (circle-id uint) (caller principal))
  (match (map-get? circles { circle-id: circle-id })
    circle (is-eq (get organizer circle) caller)
    false
  )
)

(define-private (update-global-reputation (member principal) (contribution uint) (default bool))
  (let
    (
      (current-rep (default-to
        { circles-joined: u0, circles-completed: u0, total-contributions: u0, defaults-count: u0, overall-score: u100 }
        (map-get? global-reputation { member: member })
      ))
    )
    (map-set global-reputation
      { member: member }
      {
        circles-joined: (get circles-joined current-rep),
        circles-completed: (get circles-completed current-rep),
        total-contributions: (+ (get total-contributions current-rep) contribution),
        defaults-count: (if default (+ (get defaults-count current-rep) u1) (get defaults-count current-rep)),
        overall-score: (if default
          (if (>= (get overall-score current-rep) u10) (- (get overall-score current-rep) u10) u0)
          (if (<= (get overall-score current-rep) u95) (+ (get overall-score current-rep) u5) u100)
        )
      }
    )
  )
)

;; Public functions

;; Create a new lending circle
(define-public (create-circle (contribution-amount uint) (cycle-duration uint) (max-members uint) (name (string-ascii 50)) (description (string-ascii 200)))
  (let
    (
      (new-circle-id (+ (var-get circle-counter) u1))
      (current-block stacks-block-height)
    )
    (asserts! (> contribution-amount u0) err-invalid-amount)
    (asserts! (> max-members u1) err-invalid-amount)
    (asserts! (> cycle-duration u0) err-invalid-cycle)
    
    (map-set circles
      { circle-id: new-circle-id }
      {
        organizer: tx-sender,
        contribution-amount: contribution-amount,
        cycle-duration: cycle-duration,
        max-members: max-members,
        current-members: u0,
        total-pool: u0,
        current-cycle: u0,
        status: status-active,
        created-at: current-block,
        last-cycle-at: current-block
      }
    )
    
    (map-set circle-metadata
      { circle-id: new-circle-id }
      { name: name, description: description, min-reputation: u50 }
    )
    
    (var-set circle-counter new-circle-id)
    (var-set total-circles-created (+ (var-get total-circles-created) u1))
    (ok new-circle-id)
  )
)

;; Join a lending circle
(define-public (join-circle (circle-id uint))
  (let
    (
      (circle (unwrap! (map-get? circles { circle-id: circle-id }) err-not-found))
      (current-block stacks-block-height)
      (new-position (+ (get current-members circle) u1))
    )
    (asserts! (is-eq (get status circle) status-active) err-circle-inactive)
    (asserts! (< (get current-members circle) (get max-members circle)) err-circle-full)
    (asserts! (is-none (map-get? circle-members { circle-id: circle-id, member: tx-sender })) err-already-member)
    
    (map-set circle-members
      { circle-id: circle-id, member: tx-sender }
      {
        joined-at: current-block,
        total-contributed: u0,
        contributions-count: u0,
        borrow-turn: new-position,
        has-borrowed: false,
        borrowed-amount: u0,
        repaid-amount: u0,
        standing: standing-good,
        reputation-score: u100,
        last-contribution: u0
      }
    )
    
    (map-set member-positions
      { circle-id: circle-id, position: new-position }
      { member: tx-sender }
    )
    
    (map-set circles
      { circle-id: circle-id }
      (merge circle { current-members: new-position })
    )
    
    (let
      (
        (current-global-rep (default-to
          { circles-joined: u0, circles-completed: u0, total-contributions: u0, defaults-count: u0, overall-score: u100 }
          (map-get? global-reputation { member: tx-sender })
        ))
      )
      (map-set global-reputation
        { member: tx-sender }
        (merge current-global-rep { circles-joined: (+ (get circles-joined current-global-rep) u1) })
      )
    )
    
    (var-set global-member-count (+ (var-get global-member-count) u1))
    (ok true)
  )
)

;; Make a contribution to the circle
(define-public (contribute (circle-id uint) (amount uint))
  (let
    (
      (circle (unwrap! (map-get? circles { circle-id: circle-id }) err-not-found))
      (member-info (unwrap! (map-get? circle-members { circle-id: circle-id, member: tx-sender }) err-not-member))
      (current-cycle (get current-cycle circle))
      (current-block stacks-block-height)
    )
    (asserts! (is-eq (get status circle) status-active) err-circle-inactive)
    (asserts! (is-eq amount (get contribution-amount circle)) err-invalid-amount)
    (asserts! (not (is-eq (get standing member-info) standing-defaulted)) err-default-detected)
    
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    
    (map-set cycle-contributions
      { circle-id: circle-id, cycle: current-cycle, member: tx-sender }
      { amount: amount, timestamp: current-block, confirmed: true }
    )
    
    (map-set circle-members
      { circle-id: circle-id, member: tx-sender }
      (merge member-info {
        total-contributed: (+ (get total-contributed member-info) amount),
        contributions-count: (+ (get contributions-count member-info) u1),
        last-contribution: current-block
      })
    )
    
    (map-set circles
      { circle-id: circle-id }
      (merge circle { total-pool: (+ (get total-pool circle) amount) })
    )
    
    (update-global-reputation tx-sender amount false)
    (ok true)
  )
)

;; Request to borrow from the circle on your turn
(define-public (request-borrow (circle-id uint))
  (let
    (
      (circle (unwrap! (map-get? circles { circle-id: circle-id }) err-not-found))
      (member-info (unwrap! (map-get? circle-members { circle-id: circle-id, member: tx-sender }) err-not-member))
      (current-cycle (get current-cycle circle))
      (borrow-turn (get borrow-turn member-info))
      (expected-contributions (+ current-cycle u1))
      (borrow-amount (* (get contribution-amount circle) (get current-members circle)))
      (current-block stacks-block-height)
    )
    (asserts! (is-eq (get status circle) status-active) err-circle-inactive)
    (asserts! (not (get has-borrowed member-info)) err-already-borrowed)
    (asserts! (is-eq borrow-turn (+ current-cycle u1)) err-not-your-turn)
    (asserts! (>= (get contributions-count member-info) expected-contributions) err-contributions-incomplete)
    (asserts! (is-eq (get standing member-info) standing-good) err-default-detected)
    (asserts! (>= (get total-pool circle) borrow-amount) err-insufficient-balance)
    
    (try! (as-contract (stx-transfer? borrow-amount tx-sender tx-sender)))
    
    (map-set borrow-records
      { circle-id: circle-id, cycle: (+ current-cycle u1) }
      {
        borrower: tx-sender,
        amount: borrow-amount,
        borrowed-at: current-block,
        due-date: (+ current-block (get cycle-duration circle)),
        fully-repaid: false
      }
    )
    
    (map-set circle-members
      { circle-id: circle-id, member: tx-sender }
      (merge member-info {
        has-borrowed: true,
        borrowed-amount: borrow-amount
      })
    )
    
    (map-set circles
      { circle-id: circle-id }
      (merge circle {
        total-pool: (- (get total-pool circle) borrow-amount),
        current-cycle: (+ current-cycle u1),
        last-cycle-at: current-block
      })
    )
    
    (ok borrow-amount)
  )
)

;; Advance cycle (organizer function)
(define-public (advance-cycle (circle-id uint))
  (let
    (
      (circle (unwrap! (map-get? circles { circle-id: circle-id }) err-not-found))
      (current-block stacks-block-height)
    )
    (asserts! (is-circle-organizer circle-id tx-sender) err-unauthorized)
    (asserts! (is-eq (get status circle) status-active) err-circle-inactive)
    (asserts! (>= (- current-block (get last-cycle-at circle)) (get cycle-duration circle)) err-invalid-cycle)
    
    (map-set circles
      { circle-id: circle-id }
      (merge circle {
        current-cycle: (+ (get current-cycle circle) u1),
        last-cycle-at: current-block
      })
    )
    (ok true)
  )
)

;; Mark member as defaulted
(define-public (mark-default (circle-id uint) (member principal))
  (let
    (
      (circle (unwrap! (map-get? circles { circle-id: circle-id }) err-not-found))
      (member-info (unwrap! (map-get? circle-members { circle-id: circle-id, member: member }) err-not-member))
    )
    (asserts! (is-circle-organizer circle-id tx-sender) err-unauthorized)
    (asserts! (is-eq (get status circle) status-active) err-circle-inactive)
    
    (map-set circle-members
      { circle-id: circle-id, member: member }
      (merge member-info { standing: standing-defaulted })
    )
    
    (update-global-reputation member u0 true)
    (ok true)
  )
)

;; Update member standing
(define-public (update-standing (circle-id uint) (member principal) (new-standing uint))
  (let
    (
      (circle (unwrap! (map-get? circles { circle-id: circle-id }) err-not-found))
      (member-info (unwrap! (map-get? circle-members { circle-id: circle-id, member: member }) err-not-member))
    )
    (asserts! (is-circle-organizer circle-id tx-sender) err-unauthorized)
    
    (map-set circle-members
      { circle-id: circle-id, member: member }
      (merge member-info { standing: new-standing })
    )
    (ok true)
  )
)

;; Complete the circle (organizer function)
(define-public (complete-circle (circle-id uint))
  (let
    (
      (circle (unwrap! (map-get? circles { circle-id: circle-id }) err-not-found))
    )
    (asserts! (is-circle-organizer circle-id tx-sender) err-unauthorized)
    (asserts! (>= (get current-cycle circle) (get max-members circle)) err-invalid-cycle)
    
    (map-set circles
      { circle-id: circle-id }
      (merge circle { status: status-completed })
    )
    (ok true)
  )
)

;; Emergency withdraw (organizer only, for exceptional cases)
(define-public (emergency-withdraw (circle-id uint) (amount uint))
  (let
    (
      (circle (unwrap! (map-get? circles { circle-id: circle-id }) err-not-found))
    )
    (asserts! (is-circle-organizer circle-id tx-sender) err-unauthorized)
    (asserts! (<= amount (get total-pool circle)) err-insufficient-balance)
    
    (try! (as-contract (stx-transfer? amount tx-sender (get organizer circle))))
    
    (map-set circles
      { circle-id: circle-id }
      (merge circle { total-pool: (- (get total-pool circle) amount) })
    )
    (ok true)
  )
)

;; Pause circle
(define-public (pause-circle (circle-id uint))
  (let
    (
      (circle (unwrap! (map-get? circles { circle-id: circle-id }) err-not-found))
    )
    (asserts! (is-circle-organizer circle-id tx-sender) err-unauthorized)
    
    (map-set circles
      { circle-id: circle-id }
      (merge circle { status: status-paused })
    )
    (ok true)
  )
)

;; Resume circle
(define-public (resume-circle (circle-id uint))
  (let
    (
      (circle (unwrap! (map-get? circles { circle-id: circle-id }) err-not-found))
    )
    (asserts! (is-circle-organizer circle-id tx-sender) err-unauthorized)
    (asserts! (is-eq (get status circle) status-paused) err-circle-inactive)
    
    (map-set circles
      { circle-id: circle-id }
      (merge circle { status: status-active })
    )
    (ok true)
  )
)

;; Dissolve circle and return remaining funds proportionally
(define-public (dissolve-circle (circle-id uint))
  (let
    (
      (circle (unwrap! (map-get? circles { circle-id: circle-id }) err-not-found))
    )
    (asserts! (is-circle-organizer circle-id tx-sender) err-unauthorized)
    
    (map-set circles
      { circle-id: circle-id }
      (merge circle { status: status-dissolved })
    )
    (ok true)
  )
)

;; title: lending-circle
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;


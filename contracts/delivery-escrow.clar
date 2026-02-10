;; Delivery Escrow Smart Contract
;; Secure escrow system for e-commerce transactions with delivery verification

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-status (err u103))
(define-constant err-insufficient-funds (err u104))
(define-constant err-already-exists (err u105))
(define-constant err-invalid-amount (err u106))
(define-constant err-order-disputed (err u107))
(define-constant err-not-agent (err u108))
(define-constant err-contract-paused (err u109))
(define-constant err-already-delivered (err u110))
(define-constant err-cannot-cancel (err u111))
(define-constant err-no-dispute (err u112))
(define-constant err-invalid-resolution (err u113))

;; Order status constants
(define-constant status-created "created")
(define-constant status-paid "paid")
(define-constant status-shipped "shipped")
(define-constant status-in-transit "in-transit")
(define-constant status-delivered "delivered")
(define-constant status-completed "completed")
(define-constant status-cancelled "cancelled")
(define-constant status-disputed "disputed")
(define-constant status-refunded "refunded")

;; Data Variables
(define-data-var order-nonce uint u0)
(define-data-var contract-admin principal contract-owner)
(define-data-var contract-paused bool false)
(define-data-var platform-fee-percentage uint u2)
(define-data-var total-fees-collected uint u0)

;; Data Maps
(define-map orders
  { order-id: uint }
  {
    buyer: principal,
    seller: principal,
    amount: uint,
    status: (string-ascii 20),
    delivery-address: (string-utf8 256),
    created-at: uint,
    shipped-at: (optional uint),
    delivered-at: (optional uint),
    disputed: bool,
    dispute-reason: (optional (string-utf8 500)),
    evidence-hash: (optional (string-ascii 64))
  }
)

(define-map escrow-balances
  { order-id: uint }
  {
    amount: uint,
    locked: bool,
    released-at: (optional uint),
    released-to: (optional principal)
  }
)

(define-map delivery-agents
  { agent: principal }
  { active: bool, total-deliveries: uint }
)

(define-map order-tracking
  { order-id: uint }
  {
    tracking-number: (string-ascii 50),
    carrier: (string-ascii 50),
    current-location: (optional (string-utf8 200)),
    estimated-delivery: (optional uint)
  }
)

(define-map dispute-details
  { order-id: uint }
  {
    opened-by: principal,
    opened-at: uint,
    resolution: (optional (string-ascii 20)),
    resolved-at: (optional uint),
    resolver: (optional principal)
  }
)

(define-map buyer-stats
  { buyer: principal }
  { total-orders: uint, total-spent: uint, disputes-filed: uint }
)

(define-map seller-stats
  { seller: principal }
  { total-sales: uint, total-earned: uint, disputes-against: uint }
)

;; Private Functions
(define-private (calculate-platform-fee (amount uint))
  (/ (* amount (var-get platform-fee-percentage)) u100)
)

(define-private (update-buyer-stats (buyer principal) (amount uint))
  (let
    (
      (current-stats (default-to 
        { total-orders: u0, total-spent: u0, disputes-filed: u0 }
        (map-get? buyer-stats { buyer: buyer })
      ))
    )
    (map-set buyer-stats
      { buyer: buyer }
      {
        total-orders: (+ (get total-orders current-stats) u1),
        total-spent: (+ (get total-spent current-stats) amount),
        disputes-filed: (get disputes-filed current-stats)
      }
    )
  )
)

(define-private (update-seller-stats (seller principal) (amount uint))
  (let
    (
      (current-stats (default-to 
        { total-sales: u0, total-earned: u0, disputes-against: u0 }
        (map-get? seller-stats { seller: seller })
      ))
    )
    (map-set seller-stats
      { seller: seller }
      {
        total-sales: (+ (get total-sales current-stats) u1),
        total-earned: (+ (get total-earned current-stats) amount),
        disputes-against: (get disputes-against current-stats)
      }
    )
  )
)

(define-private (increment-buyer-disputes (buyer principal))
  (let
    (
      (current-stats (default-to 
        { total-orders: u0, total-spent: u0, disputes-filed: u0 }
        (map-get? buyer-stats { buyer: buyer })
      ))
    )
    (map-set buyer-stats
      { buyer: buyer }
      {
        total-orders: (get total-orders current-stats),
        total-spent: (get total-spent current-stats),
        disputes-filed: (+ (get disputes-filed current-stats) u1)
      }
    )
  )
)

(define-private (increment-seller-disputes (seller principal))
  (let
    (
      (current-stats (default-to 
        { total-sales: u0, total-earned: u0, disputes-against: u0 }
        (map-get? seller-stats { seller: seller })
      ))
    )
    (map-set seller-stats
      { seller: seller }
      {
        total-sales: (get total-sales current-stats),
        total-earned: (get total-earned current-stats),
        disputes-against: (+ (get disputes-against current-stats) u1)
      }
    )
  )
)

;; Public Functions

;; Create a new order with escrow
(define-public (create-order (seller principal) (amount uint) (delivery-address (string-utf8 256)))
  (let
    (
      (order-id (+ (var-get order-nonce) u1))
    )
    (asserts! (not (var-get contract-paused)) err-contract-paused)
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (not (is-eq tx-sender seller)) err-unauthorized)
    
    ;; Transfer funds to contract
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    
    ;; Create order record
    (map-set orders
      { order-id: order-id }
      {
        buyer: tx-sender,
        seller: seller,
        amount: amount,
        status: status-paid,
        delivery-address: delivery-address,
        created-at: stacks-block-height,
        shipped-at: none,
        delivered-at: none,
        disputed: false,
        dispute-reason: none,
        evidence-hash: none
      }
    )
    
    ;; Lock funds in escrow
    (map-set escrow-balances
      { order-id: order-id }
      {
        amount: amount,
        locked: true,
        released-at: none,
        released-to: none
      }
    )
    
    ;; Update buyer statistics
    (update-buyer-stats tx-sender amount)
    
    ;; Increment order nonce
    (var-set order-nonce order-id)
    
    (ok order-id)
  )
)

;; Seller marks order as shipped
(define-public (mark-shipped (order-id uint) (tracking-number (string-ascii 50)) (carrier (string-ascii 50)))
  (let
    (
      (order (unwrap! (map-get? orders { order-id: order-id }) err-not-found))
    )
    (asserts! (not (var-get contract-paused)) err-contract-paused)
    (asserts! (is-eq tx-sender (get seller order)) err-unauthorized)
    (asserts! (is-eq (get status order) status-paid) err-invalid-status)
    (asserts! (not (get disputed order)) err-order-disputed)
    
    ;; Update order status
    (map-set orders
      { order-id: order-id }
      (merge order { 
        status: status-shipped,
        shipped-at: (some stacks-block-height)
      })
    )
    
    ;; Set tracking information
    (map-set order-tracking
      { order-id: order-id }
      {
        tracking-number: tracking-number,
        carrier: carrier,
        current-location: none,
        estimated-delivery: none
      }
    )
    
    (ok true)
  )
)

;; Update tracking location
(define-public (update-tracking (order-id uint) (location (string-utf8 200)) (estimated-delivery (optional uint)))
  (let
    (
      (order (unwrap! (map-get? orders { order-id: order-id }) err-not-found))
      (tracking (unwrap! (map-get? order-tracking { order-id: order-id }) err-not-found))
      (is-agent (default-to false (get active (map-get? delivery-agents { agent: tx-sender }))))
    )
    (asserts! (not (var-get contract-paused)) err-contract-paused)
    (asserts! (or (is-eq tx-sender (get seller order)) is-agent) err-unauthorized)
    
    (map-set order-tracking
      { order-id: order-id }
      (merge tracking {
        current-location: (some location),
        estimated-delivery: estimated-delivery
      })
    )
    
    ;; Update order status to in-transit if shipped
    (if (is-eq (get status order) status-shipped)
      (map-set orders
        { order-id: order-id }
        (merge order { status: status-in-transit })
      )
      true
    )
    
    (ok true)
  )
)

;; Delivery agent confirms delivery
(define-public (confirm-delivery (order-id uint) (proof-hash (string-ascii 64)))
  (let
    (
      (order (unwrap! (map-get? orders { order-id: order-id }) err-not-found))
      (is-agent (default-to false (get active (map-get? delivery-agents { agent: tx-sender }))))
      (agent-data (unwrap! (map-get? delivery-agents { agent: tx-sender }) err-not-agent))
    )
    (asserts! (not (var-get contract-paused)) err-contract-paused)
    (asserts! is-agent err-not-agent)
    (asserts! (or 
      (is-eq (get status order) status-shipped)
      (is-eq (get status order) status-in-transit)
    ) err-invalid-status)
    (asserts! (not (get disputed order)) err-order-disputed)
    
    ;; Update order with delivery confirmation
    (map-set orders
      { order-id: order-id }
      (merge order { 
        status: status-delivered,
        delivered-at: (some stacks-block-height),
        evidence-hash: (some proof-hash)
      })
    )
    
    ;; Update agent stats
    (map-set delivery-agents
      { agent: tx-sender }
      (merge agent-data { total-deliveries: (+ (get total-deliveries agent-data) u1) })
    )
    
    (ok true)
  )
)

;; Release payment to seller after delivery
(define-public (release-payment (order-id uint))
  (let
    (
      (order (unwrap! (map-get? orders { order-id: order-id }) err-not-found))
      (escrow (unwrap! (map-get? escrow-balances { order-id: order-id }) err-not-found))
      (platform-fee (calculate-platform-fee (get amount escrow)))
      (seller-amount (- (get amount escrow) platform-fee))
    )
    (asserts! (not (var-get contract-paused)) err-contract-paused)
    (asserts! (is-eq (get status order) status-delivered) err-invalid-status)
    (asserts! (get locked escrow) err-invalid-status)
    (asserts! (not (get disputed order)) err-order-disputed)
    (asserts! (or 
      (is-eq tx-sender (get buyer order))
      (is-eq tx-sender (var-get contract-admin))
    ) err-unauthorized)
    
    ;; Transfer funds to seller
    (try! (as-contract (stx-transfer? seller-amount tx-sender (get seller order))))
    
    ;; Update escrow status
    (map-set escrow-balances
      { order-id: order-id }
      (merge escrow {
        locked: false,
        released-at: (some stacks-block-height),
        released-to: (some (get seller order))
      })
    )
    
    ;; Update order status
    (map-set orders
      { order-id: order-id }
      (merge order { status: status-completed })
    )
    
    ;; Update seller stats
    (update-seller-stats (get seller order) seller-amount)
    
    ;; Update platform fees
    (var-set total-fees-collected (+ (var-get total-fees-collected) platform-fee))
    
    (ok true)
  )
)

;; Buyer cancels order before shipment
(define-public (cancel-order (order-id uint))
  (let
    (
      (order (unwrap! (map-get? orders { order-id: order-id }) err-not-found))
      (escrow (unwrap! (map-get? escrow-balances { order-id: order-id }) err-not-found))
    )
    (asserts! (not (var-get contract-paused)) err-contract-paused)
    (asserts! (is-eq tx-sender (get buyer order)) err-unauthorized)
    (asserts! (is-eq (get status order) status-paid) err-cannot-cancel)
    (asserts! (get locked escrow) err-invalid-status)
    
    ;; Refund buyer
    (try! (as-contract (stx-transfer? (get amount escrow) tx-sender (get buyer order))))
    
    ;; Update escrow
    (map-set escrow-balances
      { order-id: order-id }
      (merge escrow {
        locked: false,
        released-at: (some stacks-block-height),
        released-to: (some (get buyer order))
      })
    )
    
    ;; Update order status
    (map-set orders
      { order-id: order-id }
      (merge order { status: status-cancelled })
    )
    
    (ok true)
  )
)

;; Open a dispute on an order
(define-public (open-dispute (order-id uint) (reason (string-utf8 500)))
  (let
    (
      (order (unwrap! (map-get? orders { order-id: order-id }) err-not-found))
    )
    (asserts! (not (var-get contract-paused)) err-contract-paused)
    (asserts! (or 
      (is-eq tx-sender (get buyer order))
      (is-eq tx-sender (get seller order))
    ) err-unauthorized)
    (asserts! (not (get disputed order)) err-already-exists)
    (asserts! (not (is-eq (get status order) status-completed)) err-invalid-status)
    (asserts! (not (is-eq (get status order) status-cancelled)) err-invalid-status)
    
    ;; Mark order as disputed
    (map-set orders
      { order-id: order-id }
      (merge order { 
        disputed: true,
        dispute-reason: (some reason),
        status: status-disputed
      })
    )
    
    ;; Create dispute record
    (map-set dispute-details
      { order-id: order-id }
      {
      opened-by: tx-sender,
        opened-at: stacks-block-height,
        resolution: none,
        resolved-at: none,
        resolver: none
      }
    )
    
    ;; Update statistics
    (if (is-eq tx-sender (get buyer order))
      (begin
        (increment-buyer-disputes tx-sender)
        (increment-seller-disputes (get seller order))
      )
      (increment-seller-disputes tx-sender)
    )
    
    (ok true)
  )
)

;; Admin resolves dispute
(define-public (resolve-dispute (order-id uint) (resolution (string-ascii 20)) (refund-buyer bool))
  (let
    (
      (order (unwrap! (map-get? orders { order-id: order-id }) err-not-found))
      (escrow (unwrap! (map-get? escrow-balances { order-id: order-id }) err-not-found))
      (dispute (unwrap! (map-get? dispute-details { order-id: order-id }) err-no-dispute))
    )
    (asserts! (is-eq tx-sender (var-get contract-admin)) err-owner-only)
    (asserts! (get disputed order) err-no-dispute)
    (asserts! (get locked escrow) err-invalid-status)
    
    ;; Process refund or release based on resolution
    (if refund-buyer
      (try! (as-contract (stx-transfer? (get amount escrow) tx-sender (get buyer order))))
      (try! (as-contract (stx-transfer? (get amount escrow) tx-sender (get seller order))))
    )
    
    ;; Update escrow
    (map-set escrow-balances
      { order-id: order-id }
      (merge escrow {
        locked: false,
        released-at: (some stacks-block-height),
        released-to: (some (if refund-buyer (get buyer order) (get seller order)))
      })
    )
    
    ;; Update order
    (map-set orders
      { order-id: order-id }
      (merge order { 
        status: (if refund-buyer status-refunded status-completed),
        disputed: false
      })
    )
    
    ;; Update dispute record
    (map-set dispute-details
      { order-id: order-id }
      (merge dispute {
        resolution: (some resolution),
        resolved-at: (some stacks-block-height),
        resolver: (some tx-sender)
      })
    )
    
    (ok true)
  )
)

;; Add or update delivery agent
(define-public (set-delivery-agent (agent principal) (active bool))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) err-owner-only)
    
    (map-set delivery-agents
      { agent: agent }
      {
        active: active,
        total-deliveries: (default-to u0 (get total-deliveries (map-get? delivery-agents { agent: agent })))
      }
    )
    
    (ok true)
  )
)

;; Update contract admin
(define-public (set-admin (new-admin principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) err-owner-only)
    (var-set contract-admin new-admin)
    (ok true)
  )
)

;; Emergency pause contract
(define-public (pause-contract)
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) err-owner-only)
    (var-set contract-paused true)
    (ok true)
  )
)

;; Resume contract operations
(define-public (resume-contract)
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) err-owner-only)
    (var-set contract-paused false)
    (ok true)
  )
)

;; Update platform fee percentage
(define-public (set-platform-fee (new-fee uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) err-owner-only)
    (asserts! (<= new-fee u10) err-invalid-amount)
    (var-set platform-fee-percentage new-fee)
    (ok true)
  )
)

;; Withdraw collected fees
(define-public (withdraw-fees (recipient principal))
  (let
    (
      (fees (var-get total-fees-collected))
    )
    (asserts! (is-eq tx-sender (var-get contract-admin)) err-owner-only)
    (asserts! (> fees u0) err-invalid-amount)
    
    (try! (as-contract (stx-transfer? fees tx-sender recipient)))
    (var-set total-fees-collected u0)
    
    (ok fees)
  )
)

;; Read-Only Functions

(define-read-only (get-order (order-id uint))
  (ok (map-get? orders { order-id: order-id }))
)

(define-read-only (get-order-status (order-id uint))
  (ok (get status (unwrap! (map-get? orders { order-id: order-id }) err-not-found)))
)

(define-read-only (get-escrow-balance (order-id uint))
  (ok (map-get? escrow-balances { order-id: order-id }))
)

(define-read-only (get-tracking (order-id uint))
  (ok (map-get? order-tracking { order-id: order-id }))
)

(define-read-only (get-dispute (order-id uint))
  (ok (map-get? dispute-details { order-id: order-id }))
)

(define-read-only (get-total-orders)
  (ok (var-get order-nonce))
)

(define-read-only (is-delivery-agent (agent principal))
  (ok (default-to false (get active (map-get? delivery-agents { agent: agent }))))
)

(define-read-only (get-buyer-stats (buyer principal))
  (ok (map-get? buyer-stats { buyer: buyer }))
)

(define-read-only (get-seller-stats (seller principal))
  (ok (map-get? seller-stats { seller: seller }))
)

(define-read-only (get-contract-admin)
  (ok (var-get contract-admin))
)

(define-read-only (is-contract-paused)
  (ok (var-get contract-paused))
)

(define-read-only (get-platform-fee-percentage)
  (ok (var-get platform-fee-percentage))
)

(define-read-only (get-total-fees-collected)
  (ok (var-get total-fees-collected))
)

;; title: delivery-escrow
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


;; Supplier Coordination System Contract
;; Manages automated procurement, supplier relationships, and purchase order processing
;; for decentralized retail inventory optimization

;; Error constants
(define-constant ERR-NOT-AUTHORIZED (err u401))
(define-constant ERR-SUPPLIER-NOT-FOUND (err u404))
(define-constant ERR-PURCHASE-ORDER-NOT-FOUND (err u405))
(define-constant ERR-INVALID-DATA (err u400))
(define-constant ERR-INSUFFICIENT-FUNDS (err u406))
(define-constant ERR-ORDER-ALREADY-FULFILLED (err u409))
(define-constant ERR-SUPPLIER-SUSPENDED (err u403))
(define-constant ERR-INVALID-STATUS (err u422))
(define-constant ERR-CONTRACT-EXPIRED (err u410))
(define-constant ERR-MINIMUM-ORDER-NOT-MET (err u412))

;; Status constants
(define-constant SUPPLIER-STATUS-ACTIVE u0)
(define-constant SUPPLIER-STATUS-SUSPENDED u1)
(define-constant SUPPLIER-STATUS-PROBATION u2)

(define-constant ORDER-STATUS-PENDING u0)
(define-constant ORDER-STATUS-CONFIRMED u1)
(define-constant ORDER-STATUS-SHIPPED u2)
(define-constant ORDER-STATUS-DELIVERED u3)
(define-constant ORDER-STATUS-CANCELLED u4)
(define-constant ORDER-STATUS-DISPUTED u5)

(define-constant BID-STATUS-OPEN u0)
(define-constant BID-STATUS-AWARDED u1)
(define-constant BID-STATUS-CLOSED u2)

;; Data variables
(define-data-var contract-owner principal tx-sender)
(define-data-var supplier-id-nonce uint u0)
(define-data-var purchase-order-id-nonce uint u0)
(define-data-var bid-request-id-nonce uint u0)
(define-data-var contract-id-nonce uint u0)

;; Supplier registry
(define-map suppliers
  { supplier-id: uint }
  {
    supplier-address: principal,
    company-name: (string-ascii 64),
    contact-info: (string-ascii 128),
    specialties: (list 5 (string-ascii 32)),
    quality-rating: uint, ;; 0-100 scale
    delivery-rating: uint, ;; 0-100 scale
    price-competitiveness: uint, ;; 0-100 scale
    total-orders-fulfilled: uint,
    average-delivery-time: uint,
    status: uint,
    registration-date: uint,
    last-performance-update: uint
  }
)

;; Purchase orders
(define-map purchase-orders
  { order-id: uint }
  {
    buyer: principal,
    supplier-id: uint,
    product-category: (string-ascii 32),
    product-description: (string-ascii 256),
    quantity: uint,
    unit-price: uint,
    total-amount: uint,
    delivery-deadline: uint,
    quality-requirements: (string-ascii 256),
    status: uint,
    created-at: uint,
    confirmed-at: (optional uint),
    shipped-at: (optional uint),
    delivered-at: (optional uint)
  }
)

;; Bid requests for competitive pricing
(define-map bid-requests
  { bid-id: uint }
  {
    requester: principal,
    product-category: (string-ascii 32),
    quantity-needed: uint,
    max-budget: uint,
    delivery-deadline: uint,
    quality-specifications: (string-ascii 256),
    bid-deadline: uint,
    status: uint,
    winning-supplier: (optional uint),
    winning-bid-amount: (optional uint),
    created-at: uint
  }
)

;; Supplier bids
(define-map supplier-bids
  { bid-id: uint, supplier-id: uint }
  {
    unit-price: uint,
    total-amount: uint,
    delivery-time: uint,
    quality-guarantee: (string-ascii 128),
    additional-terms: (string-ascii 256),
    submitted-at: uint
  }
)

;; Supplier contracts and agreements
(define-map supplier-contracts
  { contract-id: uint }
  {
    supplier-id: uint,
    buyer: principal,
    product-category: (string-ascii 32),
    contract-terms: (string-ascii 512),
    duration-blocks: uint,
    minimum-order-quantity: uint,
    maximum-order-quantity: uint,
    agreed-price-range: { min-price: uint, max-price: uint },
    quality-standards: (string-ascii 256),
    penalty-clauses: (string-ascii 256),
    active: bool,
    created-at: uint,
    expires-at: uint
  }
)

;; Supplier performance metrics
(define-map supplier-performance
  { supplier-id: uint }
  {
    total-orders: uint,
    completed-orders: uint,
    on-time-deliveries: uint,
    quality-complaints: uint,
    average-rating: uint,
    total-value-delivered: uint,
    last-order-date: uint,
    performance-score: uint
  }
)

;; Payment escrow for orders
(define-map order-escrow
  { order-id: uint }
  {
    total-escrowed: uint,
    released-to-supplier: uint,
    dispute-amount: uint
  }
)

;; Register a new supplier
(define-public (register-supplier
  (company-name (string-ascii 64))
  (contact-info (string-ascii 128))
  (specialties (list 5 (string-ascii 32))))
  (let ((supplier-id (+ (var-get supplier-id-nonce) u1)))
    (asserts! (> (len company-name) u0) ERR-INVALID-DATA)
    
    (map-set suppliers
      { supplier-id: supplier-id }
      {
        supplier-address: tx-sender,
        company-name: company-name,
        contact-info: contact-info,
        specialties: specialties,
        quality-rating: u50, ;; Start with neutral rating
        delivery-rating: u50,
        price-competitiveness: u50,
        total-orders-fulfilled: u0,
        average-delivery-time: u0,
        status: SUPPLIER-STATUS-ACTIVE,
        registration-date: stacks-block-height,
        last-performance-update: stacks-block-height
      }
    )
    
    ;; Initialize performance tracking
    (map-set supplier-performance
      { supplier-id: supplier-id }
      {
        total-orders: u0,
        completed-orders: u0,
        on-time-deliveries: u0,
        quality-complaints: u0,
        average-rating: u50,
        total-value-delivered: u0,
        last-order-date: u0,
        performance-score: u50
      }
    )
    
    (var-set supplier-id-nonce supplier-id)
    (ok supplier-id)
  )
)

;; Create a purchase order
(define-public (create-purchase-order
  (supplier-id uint)
  (product-category (string-ascii 32))
  (product-description (string-ascii 256))
  (quantity uint)
  (unit-price uint)
  (delivery-deadline uint)
  (quality-requirements (string-ascii 256)))
  (let 
    (
      (order-id (+ (var-get purchase-order-id-nonce) u1))
      (supplier-data (unwrap! (map-get? suppliers { supplier-id: supplier-id }) ERR-SUPPLIER-NOT-FOUND))
      (total-amount (* quantity unit-price))
    )
    ;; Verify supplier is active
    (asserts! (is-eq (get status supplier-data) SUPPLIER-STATUS-ACTIVE) ERR-SUPPLIER-SUSPENDED)
    (asserts! (> quantity u0) ERR-INVALID-DATA)
    (asserts! (> unit-price u0) ERR-INVALID-DATA)
    (asserts! (> delivery-deadline stacks-block-height) ERR-INVALID-DATA)
    
    ;; Create purchase order
    (map-set purchase-orders
      { order-id: order-id }
      {
        buyer: tx-sender,
        supplier-id: supplier-id,
        product-category: product-category,
        product-description: product-description,
        quantity: quantity,
        unit-price: unit-price,
        total-amount: total-amount,
        delivery-deadline: delivery-deadline,
        quality-requirements: quality-requirements,
        status: ORDER-STATUS-PENDING,
        created-at: stacks-block-height,
        confirmed-at: none,
        shipped-at: none,
        delivered-at: none
      }
    )
    
    ;; Initialize escrow
    (map-set order-escrow
      { order-id: order-id }
      {
        total-escrowed: u0,
        released-to-supplier: u0,
        dispute-amount: u0
      }
    )
    
    (var-set purchase-order-id-nonce order-id)
    (ok order-id)
  )
)

;; Deposit payment to escrow
(define-public (deposit-order-payment (order-id uint) (amount uint))
  (let 
    (
      (order-data (unwrap! (map-get? purchase-orders { order-id: order-id }) ERR-PURCHASE-ORDER-NOT-FOUND))
      (escrow-data (unwrap! (map-get? order-escrow { order-id: order-id }) ERR-PURCHASE-ORDER-NOT-FOUND))
    )
    ;; Only buyer can deposit payment
    (asserts! (is-eq tx-sender (get buyer order-data)) ERR-NOT-AUTHORIZED)
    (asserts! (> amount u0) ERR-INVALID-DATA)
    
    ;; Transfer payment to contract
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    
    ;; Update escrow record
    (map-set order-escrow
      { order-id: order-id }
      {
        total-escrowed: (+ (get total-escrowed escrow-data) amount),
        released-to-supplier: (get released-to-supplier escrow-data),
        dispute-amount: (get dispute-amount escrow-data)
      }
    )
    
    (ok true)
  )
)

;; Confirm order (supplier acceptance)
(define-public (confirm-order (order-id uint))
  (let 
    (
      (order-data (unwrap! (map-get? purchase-orders { order-id: order-id }) ERR-PURCHASE-ORDER-NOT-FOUND))
      (supplier-data (unwrap! (map-get? suppliers { supplier-id: (get supplier-id order-data) }) ERR-SUPPLIER-NOT-FOUND))
    )
    ;; Only supplier can confirm their orders
    (asserts! (is-eq tx-sender (get supplier-address supplier-data)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status order-data) ORDER-STATUS-PENDING) ERR-INVALID-STATUS)
    
    ;; Update order status
    (map-set purchase-orders
      { order-id: order-id }
      (merge order-data {
        status: ORDER-STATUS-CONFIRMED,
        confirmed-at: (some stacks-block-height)
      })
    )
    
    ;; Update supplier performance tracking
    (update-supplier-order-count (get supplier-id order-data))
    
    (ok true)
  )
)

;; Mark order as shipped
(define-public (mark-order-shipped (order-id uint))
  (let 
    (
      (order-data (unwrap! (map-get? purchase-orders { order-id: order-id }) ERR-PURCHASE-ORDER-NOT-FOUND))
      (supplier-data (unwrap! (map-get? suppliers { supplier-id: (get supplier-id order-data) }) ERR-SUPPLIER-NOT-FOUND))
    )
    ;; Only supplier can mark as shipped
    (asserts! (is-eq tx-sender (get supplier-address supplier-data)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status order-data) ORDER-STATUS-CONFIRMED) ERR-INVALID-STATUS)
    
    ;; Update order status
    (map-set purchase-orders
      { order-id: order-id }
      (merge order-data {
        status: ORDER-STATUS-SHIPPED,
        shipped-at: (some stacks-block-height)
      })
    )
    
    (ok true)
  )
)

;; Confirm delivery and release payment
(define-public (confirm-delivery (order-id uint) (quality-rating uint))
  (let 
    (
      (order-data (unwrap! (map-get? purchase-orders { order-id: order-id }) ERR-PURCHASE-ORDER-NOT-FOUND))
      (supplier-data (unwrap! (map-get? suppliers { supplier-id: (get supplier-id order-data) }) ERR-SUPPLIER-NOT-FOUND))
      (escrow-data (unwrap! (map-get? order-escrow { order-id: order-id }) ERR-PURCHASE-ORDER-NOT-FOUND))
      (available-funds (- (get total-escrowed escrow-data) (get released-to-supplier escrow-data)))
    )
    ;; Only buyer can confirm delivery
    (asserts! (is-eq tx-sender (get buyer order-data)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status order-data) ORDER-STATUS-SHIPPED) ERR-INVALID-STATUS)
    (asserts! (and (>= quality-rating u1) (<= quality-rating u100)) ERR-INVALID-DATA)
    
    ;; Update order status
    (map-set purchase-orders
      { order-id: order-id }
      (merge order-data {
        status: ORDER-STATUS-DELIVERED,
        delivered-at: (some stacks-block-height)
      })
    )
    
    ;; Release payment to supplier
    (if (> available-funds u0)
      (begin
        (try! (as-contract (stx-transfer? available-funds tx-sender (get supplier-address supplier-data))))
        (map-set order-escrow
          { order-id: order-id }
          (merge escrow-data {
            released-to-supplier: (+ (get released-to-supplier escrow-data) available-funds)
          })
        )
      )
      true
    )
    
    ;; Update supplier performance
    (update-supplier-performance (get supplier-id order-data) quality-rating)
    
    (ok true)
  )
)

;; Create bid request for competitive pricing
(define-public (create-bid-request
  (product-category (string-ascii 32))
  (quantity-needed uint)
  (max-budget uint)
  (delivery-deadline uint)
  (quality-specifications (string-ascii 256))
  (bid-duration-blocks uint))
  (let ((bid-id (+ (var-get bid-request-id-nonce) u1)))
    (asserts! (> quantity-needed u0) ERR-INVALID-DATA)
    (asserts! (> max-budget u0) ERR-INVALID-DATA)
    (asserts! (> delivery-deadline stacks-block-height) ERR-INVALID-DATA)
    (asserts! (> bid-duration-blocks u0) ERR-INVALID-DATA)
    
    (map-set bid-requests
      { bid-id: bid-id }
      {
        requester: tx-sender,
        product-category: product-category,
        quantity-needed: quantity-needed,
        max-budget: max-budget,
        delivery-deadline: delivery-deadline,
        quality-specifications: quality-specifications,
        bid-deadline: (+ stacks-block-height bid-duration-blocks),
        status: BID-STATUS-OPEN,
        winning-supplier: none,
        winning-bid-amount: none,
        created-at: stacks-block-height
      }
    )
    
    (var-set bid-request-id-nonce bid-id)
    (ok bid-id)
  )
)

;; Submit bid for a request
(define-public (submit-bid
  (bid-id uint)
  (supplier-id uint)
  (unit-price uint)
  (delivery-time uint)
  (quality-guarantee (string-ascii 128))
  (additional-terms (string-ascii 256)))
  (let 
    (
      (bid-request (unwrap! (map-get? bid-requests { bid-id: bid-id }) ERR-PURCHASE-ORDER-NOT-FOUND))
      (supplier-data (unwrap! (map-get? suppliers { supplier-id: supplier-id }) ERR-SUPPLIER-NOT-FOUND))
      (total-amount (* unit-price (get quantity-needed bid-request)))
    )
    ;; Only supplier owner can submit bids
    (asserts! (is-eq tx-sender (get supplier-address supplier-data)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status bid-request) BID-STATUS-OPEN) ERR-INVALID-STATUS)
    (asserts! (> (get bid-deadline bid-request) stacks-block-height) ERR-CONTRACT-EXPIRED)
    (asserts! (<= total-amount (get max-budget bid-request)) ERR-INVALID-DATA)
    (asserts! (is-eq (get status supplier-data) SUPPLIER-STATUS-ACTIVE) ERR-SUPPLIER-SUSPENDED)
    
    ;; Submit bid
    (map-set supplier-bids
      { bid-id: bid-id, supplier-id: supplier-id }
      {
        unit-price: unit-price,
        total-amount: total-amount,
        delivery-time: delivery-time,
        quality-guarantee: quality-guarantee,
        additional-terms: additional-terms,
        submitted-at: stacks-block-height
      }
    )
    
    (ok true)
  )
)

;; Award bid to winning supplier
(define-public (award-bid (bid-id uint) (winning-supplier-id uint))
  (let 
    (
      (bid-request (unwrap! (map-get? bid-requests { bid-id: bid-id }) ERR-PURCHASE-ORDER-NOT-FOUND))
      (winning-bid (unwrap! (map-get? supplier-bids { bid-id: bid-id, supplier-id: winning-supplier-id }) ERR-PURCHASE-ORDER-NOT-FOUND))
    )
    ;; Only bid requester can award
    (asserts! (is-eq tx-sender (get requester bid-request)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status bid-request) BID-STATUS-OPEN) ERR-INVALID-STATUS)
    
    ;; Award the bid
    (map-set bid-requests
      { bid-id: bid-id }
      (merge bid-request {
        status: BID-STATUS-AWARDED,
        winning-supplier: (some winning-supplier-id),
        winning-bid-amount: (some (get total-amount winning-bid))
      })
    )
    
    (ok true)
  )
)

;; Read-only functions
(define-read-only (get-supplier-info (supplier-id uint))
  (map-get? suppliers { supplier-id: supplier-id })
)

(define-read-only (get-purchase-order (order-id uint))
  (map-get? purchase-orders { order-id: order-id })
)

(define-read-only (get-bid-request (bid-id uint))
  (map-get? bid-requests { bid-id: bid-id })
)

(define-read-only (get-supplier-bid (bid-id uint) (supplier-id uint))
  (map-get? supplier-bids { bid-id: bid-id, supplier-id: supplier-id })
)

(define-read-only (get-supplier-performance (supplier-id uint))
  (map-get? supplier-performance { supplier-id: supplier-id })
)

(define-read-only (get-order-escrow (order-id uint))
  (map-get? order-escrow { order-id: order-id })
)

;; Private helper functions
(define-private (update-supplier-order-count (supplier-id uint))
  (let ((perf-data (default-to 
                     { total-orders: u0, completed-orders: u0, on-time-deliveries: u0, 
                       quality-complaints: u0, average-rating: u50, total-value-delivered: u0,
                       last-order-date: u0, performance-score: u50 }
                     (map-get? supplier-performance { supplier-id: supplier-id }))))
    (map-set supplier-performance
      { supplier-id: supplier-id }
      (merge perf-data {
        total-orders: (+ (get total-orders perf-data) u1),
        last-order-date: stacks-block-height
      })
    )
    true
  )
)

(define-private (update-supplier-performance (supplier-id uint) (quality-rating uint))
  (let 
    (
      (perf-data (unwrap! (map-get? supplier-performance { supplier-id: supplier-id }) false))
      (new-completed (+ (get completed-orders perf-data) u1))
      (new-avg-rating (/ (+ (* (get average-rating perf-data) (get completed-orders perf-data)) quality-rating) 
                         new-completed))
    )
    (map-set supplier-performance
      { supplier-id: supplier-id }
      (merge perf-data {
        completed-orders: new-completed,
        average-rating: new-avg-rating,
        performance-score: new-avg-rating ;; Simplified performance calculation
      })
    )
    
    ;; Update supplier ratings
    (let ((supplier-data (unwrap! (map-get? suppliers { supplier-id: supplier-id }) false)))
      (map-set suppliers
        { supplier-id: supplier-id }
        (merge supplier-data {
          quality-rating: new-avg-rating,
          last-performance-update: stacks-block-height
        })
      )
    )
    true
  )
)


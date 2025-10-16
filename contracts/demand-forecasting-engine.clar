;; Demand Forecasting Engine Contract
;; Manages predictive analytics, inventory optimization, and demand forecasting
;; for decentralized retail inventory management

;; Error constants
(define-constant ERR-NOT-AUTHORIZED (err u401))
(define-constant ERR-PRODUCT-NOT-FOUND (err u404))
(define-constant ERR-INVALID-DATA (err u400))
(define-constant ERR-INSUFFICIENT-HISTORY (err u406))
(define-constant ERR-FORECAST-EXISTS (err u409))
(define-constant ERR-THRESHOLD-EXCEEDED (err u413))
(define-constant ERR-INVALID-PERIOD (err u414))
(define-constant ERR-CALCULATION-ERROR (err u500))

;; Status constants
(define-constant FORECAST-STATUS-ACTIVE u0)
(define-constant FORECAST-STATUS-OUTDATED u1)
(define-constant FORECAST-STATUS-MANUAL-OVERRIDE u2)

(define-constant ALERT-LEVEL-LOW u0)
(define-constant ALERT-LEVEL-MEDIUM u1)
(define-constant ALERT-LEVEL-HIGH u2)
(define-constant ALERT-LEVEL-CRITICAL u3)

;; Data variables
(define-data-var contract-owner principal tx-sender)
(define-data-var product-id-nonce uint u0)
(define-data-var forecast-id-nonce uint u0)
(define-data-var sales-record-id uint u0)

;; Product catalog with inventory tracking
(define-map products
  { product-id: uint }
  {
    owner: principal,
    product-name: (string-ascii 64),
    category: (string-ascii 32),
    unit-cost: uint,
    selling-price: uint,
    current-stock: uint,
    reorder-point: uint,
    max-stock-level: uint,
    lead-time-days: uint,
    seasonal-factor: uint,
    created-at: uint
  }
)

;; Historical sales data
(define-map sales-history
  { record-id: uint }
  {
    product-id: uint,
    sales-date: uint,
    quantity-sold: uint,
    revenue: uint,
    promotions-active: bool,
    external-factors: (string-ascii 128),
    day-of-week: uint,
    month: uint
  }
)

;; Demand forecasts
(define-map demand-forecasts
  { forecast-id: uint }
  {
    product-id: uint,
    forecast-period: uint,
    predicted-demand: uint,
    confidence-level: uint,
    seasonal-adjustment: uint,
    trend-factor: uint,
    status: uint,
    created-at: uint,
    expires-at: uint
  }
)

;; Inventory alerts
(define-map inventory-alerts
  { product-id: uint }
  {
    alert-level: uint,
    message: (string-ascii 256),
    recommended-action: (string-ascii 128),
    urgency-score: uint,
    created-at: uint
  }
)

;; Market trend analysis
(define-map market-trends
  { category: (string-ascii 32) }
  {
    trend-direction: uint, ;; 0=declining, 1=stable, 2=growing
    growth-rate: uint,
    market-volatility: uint,
    competitive-pressure: uint,
    last-updated: uint
  }
)

;; Seasonal patterns
(define-map seasonal-patterns
  { product-id: uint, month: uint }
  {
    seasonal-multiplier: uint, ;; Multiplier * 100 (e.g., 150 = 1.5x)
    historical-variance: uint,
    pattern-confidence: uint
  }
)

;; Register a new product for inventory tracking
(define-public (register-product
  (product-name (string-ascii 64))
  (category (string-ascii 32))
  (unit-cost uint)
  (selling-price uint)
  (initial-stock uint)
  (reorder-point uint)
  (max-stock-level uint)
  (lead-time-days uint))
  (let ((product-id (+ (var-get product-id-nonce) u1)))
    (asserts! (> selling-price unit-cost) ERR-INVALID-DATA)
    (asserts! (< reorder-point max-stock-level) ERR-INVALID-DATA)
    
    (map-set products
      { product-id: product-id }
      {
        owner: tx-sender,
        product-name: product-name,
        category: category,
        unit-cost: unit-cost,
        selling-price: selling-price,
        current-stock: initial-stock,
        reorder-point: reorder-point,
        max-stock-level: max-stock-level,
        lead-time-days: lead-time-days,
        seasonal-factor: u100, ;; Default 1.0x
        created-at: stacks-block-height
      }
    )
    
    (var-set product-id-nonce product-id)
    (ok product-id)
  )
)

;; Record sales transaction for demand analysis
(define-public (record-sales-data
  (product-id uint)
  (quantity-sold uint)
  (revenue uint)
  (promotions-active bool)
  (external-factors (string-ascii 128)))
  (let 
    (
      (product-data (unwrap! (map-get? products { product-id: product-id }) ERR-PRODUCT-NOT-FOUND))
      (record-id (+ (var-get sales-record-id) u1))
      (current-block stacks-block-height)
      (day-of-week (mod current-block u7))
      (month (mod (/ current-block u30) u12))
    )
    ;; Only product owner can record sales
    (asserts! (is-eq tx-sender (get owner product-data)) ERR-NOT-AUTHORIZED)
    (asserts! (> quantity-sold u0) ERR-INVALID-DATA)
    
    ;; Record sales data
    (map-set sales-history
      { record-id: record-id }
      {
        product-id: product-id,
        sales-date: current-block,
        quantity-sold: quantity-sold,
        revenue: revenue,
        promotions-active: promotions-active,
        external-factors: external-factors,
        day-of-week: day-of-week,
        month: month
      }
    )
    
    ;; Update current stock
    (map-set products
      { product-id: product-id }
      (merge product-data { 
        current-stock: (if (>= (get current-stock product-data) quantity-sold)
                         (- (get current-stock product-data) quantity-sold)
                         u0)
      })
    )
    
    ;; Check for reorder alerts
    (check-reorder-threshold product-id)
    
    (var-set sales-record-id record-id)
    (ok record-id)
  )
)

;; Generate demand forecast based on historical data
(define-public (generate-demand-forecast
  (product-id uint)
  (forecast-period uint))
  (let 
    (
      (product-data (unwrap! (map-get? products { product-id: product-id }) ERR-PRODUCT-NOT-FOUND))
      (forecast-id (+ (var-get forecast-id-nonce) u1))
      (base-demand (calculate-base-demand product-id))
      (seasonal-adj (get-seasonal-adjustment product-id))
      (trend-factor (calculate-trend-factor product-id))
      (predicted-demand (* base-demand (/ (+ seasonal-adj trend-factor) u2)))
    )
    ;; Only product owner can generate forecasts
    (asserts! (is-eq tx-sender (get owner product-data)) ERR-NOT-AUTHORIZED)
    (asserts! (and (> forecast-period u0) (<= forecast-period u365)) ERR-INVALID-PERIOD)
    
    ;; Create forecast record
    (map-set demand-forecasts
      { forecast-id: forecast-id }
      {
        product-id: product-id,
        forecast-period: forecast-period,
        predicted-demand: predicted-demand,
        confidence-level: (calculate-confidence-level product-id),
        seasonal-adjustment: seasonal-adj,
        trend-factor: trend-factor,
        status: FORECAST-STATUS-ACTIVE,
        created-at: stacks-block-height,
        expires-at: (+ stacks-block-height forecast-period)
      }
    )
    
    ;; Generate recommendations based on forecast
    (generate-inventory-recommendations product-id predicted-demand)
    
    (var-set forecast-id-nonce forecast-id)
    (ok forecast-id)
  )
)

;; Update inventory levels (stock receipts)
(define-public (update-inventory
  (product-id uint)
  (quantity-received uint)
  (unit-cost uint))
  (let 
    (
      (product-data (unwrap! (map-get? products { product-id: product-id }) ERR-PRODUCT-NOT-FOUND))
      (new-stock-level (+ (get current-stock product-data) quantity-received))
    )
    ;; Only product owner can update inventory
    (asserts! (is-eq tx-sender (get owner product-data)) ERR-NOT-AUTHORIZED)
    (asserts! (> quantity-received u0) ERR-INVALID-DATA)
    
    ;; Update product inventory and cost
    (map-set products
      { product-id: product-id }
      (merge product-data {
        current-stock: new-stock-level,
        unit-cost: unit-cost
      })
    )
    
    ;; Clear low stock alerts if applicable
    (if (<= (get current-stock product-data) (get reorder-point product-data))
      (clear-inventory-alert product-id)
      true
    )
    
    (ok new-stock-level)
  )
)

;; Set seasonal patterns for better forecasting
(define-public (set-seasonal-pattern
  (product-id uint)
  (month uint)
  (seasonal-multiplier uint)
  (pattern-confidence uint))
  (let ((product-data (unwrap! (map-get? products { product-id: product-id }) ERR-PRODUCT-NOT-FOUND)))
    ;; Only product owner can set patterns
    (asserts! (is-eq tx-sender (get owner product-data)) ERR-NOT-AUTHORIZED)
    (asserts! (and (>= month u1) (<= month u12)) ERR-INVALID-DATA)
    (asserts! (and (>= seasonal-multiplier u1) (<= seasonal-multiplier u500)) ERR-INVALID-DATA)
    
    (map-set seasonal-patterns
      { product-id: product-id, month: month }
      {
        seasonal-multiplier: seasonal-multiplier,
        historical-variance: u10, ;; Default 10% variance
        pattern-confidence: pattern-confidence
      }
    )
    
    (ok true)
  )
)

;; Override reorder point based on forecast insights
(define-public (adjust-reorder-point
  (product-id uint)
  (new-reorder-point uint))
  (let ((product-data (unwrap! (map-get? products { product-id: product-id }) ERR-PRODUCT-NOT-FOUND)))
    ;; Only product owner can adjust reorder points
    (asserts! (is-eq tx-sender (get owner product-data)) ERR-NOT-AUTHORIZED)
    (asserts! (< new-reorder-point (get max-stock-level product-data)) ERR-INVALID-DATA)
    
    (map-set products
      { product-id: product-id }
      (merge product-data { reorder-point: new-reorder-point })
    )
    
    (ok true)
  )
)

;; Read-only functions
(define-read-only (get-product-info (product-id uint))
  (map-get? products { product-id: product-id })
)

(define-read-only (get-demand-forecast (forecast-id uint))
  (map-get? demand-forecasts { forecast-id: forecast-id })
)

(define-read-only (get-inventory-alert (product-id uint))
  (map-get? inventory-alerts { product-id: product-id })
)

(define-read-only (get-sales-history (record-id uint))
  (map-get? sales-history { record-id: record-id })
)

(define-read-only (get-seasonal-pattern (product-id uint) (month uint))
  (map-get? seasonal-patterns { product-id: product-id, month: month })
)

(define-read-only (get-current-stock-level (product-id uint))
  (let ((product-data (map-get? products { product-id: product-id })))
    (match product-data
      data (some (get current-stock data))
      none
    )
  )
)

;; Private helper functions
(define-private (calculate-base-demand (product-id uint))
  ;; Simplified calculation - in production would analyze historical sales
  (let ((recent-avg u50)) ;; Placeholder for complex calculation
    recent-avg
  )
)

(define-private (get-seasonal-adjustment (product-id uint))
  ;; Current month seasonal factor
  (let 
    (
      (current-month (mod (/ stacks-block-height u30) u12))
      (seasonal-data (map-get? seasonal-patterns { product-id: product-id, month: current-month }))
    )
    (match seasonal-data
      data (get seasonal-multiplier data)
      u100 ;; Default 1.0x if no seasonal pattern
    )
  )
)

(define-private (calculate-trend-factor (product-id uint))
  ;; Simplified trend calculation
  u100 ;; Default neutral trend
)

(define-private (calculate-confidence-level (product-id uint))
  ;; Based on data availability and consistency
  u75 ;; Default 75% confidence
)

(define-private (check-reorder-threshold (product-id uint))
  (let ((product-data (unwrap! (map-get? products { product-id: product-id }) (err "Product not found"))))
    (if (<= (get current-stock product-data) (get reorder-point product-data))
      (create-inventory-alert 
        product-id
        ALERT-LEVEL-HIGH
        "Stock level below reorder point"
        "Place purchase order immediately"
        u85)
      (ok true)
    )
  )
)

(define-private (create-inventory-alert
  (product-id uint)
  (alert-level uint)
  (message (string-ascii 256))
  (recommended-action (string-ascii 128))
  (urgency-score uint))
  (map-set inventory-alerts
    { product-id: product-id }
    {
      alert-level: alert-level,
      message: message,
      recommended-action: recommended-action,
      urgency-score: urgency-score,
      created-at: stacks-block-height
    }
  )
  (ok true)
)

(define-private (clear-inventory-alert (product-id uint))
  (map-delete inventory-alerts { product-id: product-id })
)

(define-private (generate-inventory-recommendations (product-id uint) (predicted-demand uint))
  (let ((product-data (unwrap! (map-get? products { product-id: product-id }) (err "Product not found"))))
    (let 
      (
        (recommended-order (+ predicted-demand (get reorder-point product-data)))
        (current-stock (get current-stock product-data))
      )
      (if (< current-stock recommended-order)
        (create-inventory-alert
          product-id
          ALERT-LEVEL-MEDIUM
          "Consider increasing stock based on demand forecast"
          "Review forecast and adjust inventory levels"
          u60)
        (ok true)
      )
    )
  )
)


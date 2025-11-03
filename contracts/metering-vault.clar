;; title: metering-vault
;; version: 1.0.0
;; summary: Secure vault for holding and releasing assets related to metering
;; description: Manages policy-bound vaults with metering events and conditional releases

;; constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-vault-not-found (err u102))
(define-constant err-insufficient-balance (err u103))
(define-constant err-invalid-amount (err u104))
(define-constant err-policy-not-found (err u105))
(define-constant err-release-not-approved (err u106))
(define-constant err-vault-locked (err u107))
(define-constant err-policy-expired (err u108))

(define-constant min-deposit u1000)

;; data vars
(define-data-var vault-nonce uint u0)
(define-data-var policy-nonce uint u0)
(define-data-var total-vaults uint u0)
(define-data-var total-deposits uint u0)
(define-data-var total-releases uint u0)
(define-data-var protocol-paused bool false)

;; data maps
(define-map vaults
  { vault-id: uint }
  {
    policy-id: uint,
    owner: principal,
    balance: uint,
    created-at: uint,
    locked: bool,
    release-count: uint
  }
)

(define-map policies
  { policy-id: uint }
  {
    name: (string-ascii 50),
    admin: principal,
    created-at: uint,
    expiry: uint,
    active: bool,
    vault-count: uint
  }
)

(define-map metering-events
  { vault-id: uint, event-id: uint }
  {
    event-type: (string-ascii 30),
    value: uint,
    timestamp: uint,
    reporter: principal
  }
)

(define-map release-approvals
  { vault-id: uint, release-id: uint }
  {
    amount: uint,
    approver: principal,
    approved-at: uint,
    executed: bool
  }
)

(define-map policy-admins
  { policy-id: uint, admin: principal }
  { granted: bool }
)

(define-map vault-event-count
  { vault-id: uint }
  { count: uint }
)

;; private functions
(define-private (is-policy-admin (policy-id uint) (user principal))
  (let
    (
      (policy (unwrap! (map-get? policies { policy-id: policy-id }) false))
    )
    (or
      (is-eq user (get admin policy))
      (default-to false (get granted (map-get? policy-admins { policy-id: policy-id, admin: user })))
    )
  )
)

(define-private (is-policy-active (policy-id uint))
  (match (map-get? policies { policy-id: policy-id })
    policy (and (get active policy) (< stacks-block-height (get expiry policy)))
    false
  )
)

;; public functions
(define-public (create-policy (name (string-ascii 50)) (expiry uint))
  (let
    (
      (policy-id (var-get policy-nonce))
    )
    (asserts! (not (var-get protocol-paused)) (err u109))
    (asserts! (> expiry stacks-block-height) err-policy-expired)
    
    (map-set policies
      { policy-id: policy-id }
      {
        name: name,
        admin: tx-sender,
        created-at: stacks-block-height,
        expiry: expiry,
        active: true,
        vault-count: u0
      }
    )
    
    (var-set policy-nonce (+ policy-id u1))
    (ok policy-id)
  )
)

(define-public (create-vault (policy-id uint))
  (let
    (
      (vault-id (var-get vault-nonce))
      (policy (unwrap! (map-get? policies { policy-id: policy-id }) err-policy-not-found))
    )
    (asserts! (is-policy-active policy-id) err-policy-expired)
    
    (map-set vaults
      { vault-id: vault-id }
      {
        policy-id: policy-id,
        owner: tx-sender,
        balance: u0,
        created-at: stacks-block-height,
        locked: false,
        release-count: u0
      }
    )
    
    (map-set policies
      { policy-id: policy-id }
      (merge policy { vault-count: (+ (get vault-count policy) u1) })
    )
    
    (var-set vault-nonce (+ vault-id u1))
    (var-set total-vaults (+ (var-get total-vaults) u1))
    
    (ok vault-id)
  )
)

(define-public (deposit (vault-id uint) (amount uint))
  (let
    (
      (vault (unwrap! (map-get? vaults { vault-id: vault-id }) err-vault-not-found))
    )
    (asserts! (>= amount min-deposit) err-invalid-amount)
    (asserts! (not (get locked vault)) err-vault-locked)
    
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    
    (map-set vaults
      { vault-id: vault-id }
      (merge vault { balance: (+ (get balance vault) amount) })
    )
    
    (var-set total-deposits (+ (var-get total-deposits) amount))
    (ok true)
  )
)

(define-public (log-metering-event 
    (vault-id uint)
    (event-type (string-ascii 30))
    (value uint)
  )
  (let
    (
      (vault (unwrap! (map-get? vaults { vault-id: vault-id }) err-vault-not-found))
      (event-count (default-to u0 (get count (map-get? vault-event-count { vault-id: vault-id }))))
    )
    (asserts! (is-policy-admin (get policy-id vault) tx-sender) err-not-authorized)
    
    (map-set metering-events
      { vault-id: vault-id, event-id: event-count }
      {
        event-type: event-type,
        value: value,
        timestamp: stacks-block-height,
        reporter: tx-sender
      }
    )
    
    (map-set vault-event-count
      { vault-id: vault-id }
      { count: (+ event-count u1) }
    )
    
    (ok event-count)
  )
)

(define-public (approve-release (vault-id uint) (amount uint))
  (let
    (
      (vault (unwrap! (map-get? vaults { vault-id: vault-id }) err-vault-not-found))
      (release-id (get release-count vault))
    )
    (asserts! (is-policy-admin (get policy-id vault) tx-sender) err-not-authorized)
    (asserts! (<= amount (get balance vault)) err-insufficient-balance)
    
    (map-set release-approvals
      { vault-id: vault-id, release-id: release-id }
      {
        amount: amount,
        approver: tx-sender,
        approved-at: stacks-block-height,
        executed: false
      }
    )
    
    (map-set vaults
      { vault-id: vault-id }
      (merge vault { release-count: (+ release-id u1) })
    )
    
    (ok release-id)
  )
)

(define-public (execute-release (vault-id uint) (release-id uint))
  (let
    (
      (vault (unwrap! (map-get? vaults { vault-id: vault-id }) err-vault-not-found))
      (release (unwrap! (map-get? release-approvals { vault-id: vault-id, release-id: release-id }) err-release-not-approved))
    )
    (asserts! (not (get executed release)) err-release-not-approved)
    (asserts! (is-eq tx-sender (get owner vault)) err-not-authorized)
    
    (try! (as-contract (stx-transfer? (get amount release) tx-sender (get owner vault))))
    
    (map-set vaults
      { vault-id: vault-id }
      (merge vault { balance: (- (get balance vault) (get amount release)) })
    )
    
    (map-set release-approvals
      { vault-id: vault-id, release-id: release-id }
      (merge release { executed: true })
    )
    
    (var-set total-releases (+ (var-get total-releases) (get amount release)))
    (ok true)
  )
)

(define-public (lock-vault (vault-id uint))
  (let
    (
      (vault (unwrap! (map-get? vaults { vault-id: vault-id }) err-vault-not-found))
    )
    (asserts! (is-policy-admin (get policy-id vault) tx-sender) err-not-authorized)
    
    (map-set vaults
      { vault-id: vault-id }
      (merge vault { locked: true })
    )
    
    (ok true)
  )
)

(define-public (unlock-vault (vault-id uint))
  (let
    (
      (vault (unwrap! (map-get? vaults { vault-id: vault-id }) err-vault-not-found))
    )
    (asserts! (is-policy-admin (get policy-id vault) tx-sender) err-not-authorized)
    
    (map-set vaults
      { vault-id: vault-id }
      (merge vault { locked: false })
    )
    
    (ok true)
  )
)

(define-public (grant-policy-admin (policy-id uint) (new-admin principal))
  (begin
    (asserts! (is-policy-admin policy-id tx-sender) err-not-authorized)
    
    (map-set policy-admins
      { policy-id: policy-id, admin: new-admin }
      { granted: true }
    )
    
    (ok true)
  )
)

(define-public (toggle-protocol-pause)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set protocol-paused (not (var-get protocol-paused)))
    (ok true)
  )
)

;; read only functions
(define-read-only (get-vault (vault-id uint))
  (map-get? vaults { vault-id: vault-id })
)

(define-read-only (get-policy (policy-id uint))
  (map-get? policies { policy-id: policy-id })
)

(define-read-only (get-metering-event (vault-id uint) (event-id uint))
  (map-get? metering-events { vault-id: vault-id, event-id: event-id })
)

(define-read-only (get-release-approval (vault-id uint) (release-id uint))
  (map-get? release-approvals { vault-id: vault-id, release-id: release-id })
)

(define-read-only (get-total-vaults)
  (var-get total-vaults)
)

(define-read-only (get-total-deposits)
  (var-get total-deposits)
)

(define-read-only (get-total-releases)
  (var-get total-releases)
)

(define-read-only (is-protocol-paused)
  (var-get protocol-paused)
)

(define-read-only (check-policy-admin (policy-id uint) (user principal))
  (is-policy-admin policy-id user)
)

(define-read-only (get-event-count (vault-id uint))
  (default-to u0 (get count (map-get? vault-event-count { vault-id: vault-id })))
)

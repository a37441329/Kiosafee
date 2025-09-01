(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_USER_NOT_FOUND (err u101))
(define-constant ERR_USER_EXISTS (err u102))
(define-constant ERR_INVALID_SESSION (err u103))
(define-constant ERR_SESSION_EXPIRED (err u104))
(define-constant ERR_KIOSK_NOT_FOUND (err u105))
(define-constant ERR_INVALID_AUTH (err u106))
(define-constant ERR_ALREADY_AUTHENTICATED (err u107))

(define-data-var next-user-id uint u1)
(define-data-var next-session-id uint u1)
(define-data-var next-kiosk-id uint u1)
(define-data-var session-timeout uint u144)

(define-map users 
  { user-id: uint }
  { 
    owner: principal,
    fingerprint-hash: (buff 64),
    qr-code: (string-ascii 256),
    created-at: uint,
    active: bool
  })

(define-map user-lookup
  { owner: principal }
  { user-id: uint })

(define-map kiosks
  { kiosk-id: uint }
  {
    owner: principal,
    name: (string-ascii 50),
    location: (string-ascii 100),
    active: bool,
    created-at: uint
  })

(define-map kiosk-lookup
  { owner: principal }
  { kiosk-id: uint })

(define-map sessions
  { session-id: uint }
  {
    user-id: uint,
    kiosk-id: uint,
    started-at: uint,
    expires-at: uint,
    active: bool,
    auth-method: (string-ascii 20)
  })

(define-map active-sessions
  { user-id: uint, kiosk-id: uint }
  { session-id: uint })

(define-map user-sessions
  { user-id: uint }
  { session-count: uint, last-session: uint })

(define-map kiosk-stats
  { kiosk-id: uint }
  { total-sessions: uint, active-sessions: uint })

(define-public (register-user (fingerprint-hash (buff 64)) (qr-code (string-ascii 256)))
  (let 
    (
      (current-user-id (var-get next-user-id))
      (current-block stacks-block-height)
    )
    (asserts! (is-none (map-get? user-lookup { owner: tx-sender })) ERR_USER_EXISTS)
    (map-set users 
      { user-id: current-user-id }
      {
        owner: tx-sender,
        fingerprint-hash: fingerprint-hash,
        qr-code: qr-code,
        created-at: current-block,
        active: true
      })
    (map-set user-lookup { owner: tx-sender } { user-id: current-user-id })
    (var-set next-user-id (+ current-user-id u1))
    (ok current-user-id)))

(define-public (register-kiosk (name (string-ascii 50)) (location (string-ascii 100)))
  (let 
    (
      (current-kiosk-id (var-get next-kiosk-id))
      (current-block stacks-block-height)
    )
    (asserts! (is-none (map-get? kiosk-lookup { owner: tx-sender })) ERR_USER_EXISTS)
    (map-set kiosks
      { kiosk-id: current-kiosk-id }
      {
        owner: tx-sender,
        name: name,
        location: location,
        active: true,
        created-at: current-block
      })
    (map-set kiosk-lookup { owner: tx-sender } { kiosk-id: current-kiosk-id })
    (map-set kiosk-stats { kiosk-id: current-kiosk-id } { total-sessions: u0, active-sessions: u0 })
    (var-set next-kiosk-id (+ current-kiosk-id u1))
    (ok current-kiosk-id)))

(define-public (authenticate-fingerprint (user-id uint) (kiosk-id uint) (fingerprint-hash (buff 64)))
  (let 
    (
      (user-data (unwrap! (map-get? users { user-id: user-id }) ERR_USER_NOT_FOUND))
      (kiosk-data (unwrap! (map-get? kiosks { kiosk-id: kiosk-id }) ERR_KIOSK_NOT_FOUND))
      (current-block stacks-block-height)
      (session-id (var-get next-session-id))
      (expires-at (+ current-block (var-get session-timeout)))
    )
    (asserts! (get active user-data) ERR_UNAUTHORIZED)
    (asserts! (get active kiosk-data) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get fingerprint-hash user-data) fingerprint-hash) ERR_INVALID_AUTH)
    (asserts! (is-none (map-get? active-sessions { user-id: user-id, kiosk-id: kiosk-id })) ERR_ALREADY_AUTHENTICATED)
    
    (map-set sessions
      { session-id: session-id }
      {
        user-id: user-id,
        kiosk-id: kiosk-id,
        started-at: current-block,
        expires-at: expires-at,
        active: true,
        auth-method: "fingerprint"
      })
    
    (map-set active-sessions { user-id: user-id, kiosk-id: kiosk-id } { session-id: session-id })
    (update-user-sessions user-id session-id)
    (update-kiosk-stats kiosk-id true)
    (var-set next-session-id (+ session-id u1))
    (ok session-id)))

(define-public (authenticate-qr (user-id uint) (kiosk-id uint) (qr-code (string-ascii 256)))
  (let 
    (
      (user-data (unwrap! (map-get? users { user-id: user-id }) ERR_USER_NOT_FOUND))
      (kiosk-data (unwrap! (map-get? kiosks { kiosk-id: kiosk-id }) ERR_KIOSK_NOT_FOUND))
      (current-block stacks-block-height)
      (session-id (var-get next-session-id))
      (expires-at (+ current-block (var-get session-timeout)))
    )
    (asserts! (get active user-data) ERR_UNAUTHORIZED)
    (asserts! (get active kiosk-data) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get qr-code user-data) qr-code) ERR_INVALID_AUTH)
    (asserts! (is-none (map-get? active-sessions { user-id: user-id, kiosk-id: kiosk-id })) ERR_ALREADY_AUTHENTICATED)
    
    (map-set sessions
      { session-id: session-id }
      {
        user-id: user-id,
        kiosk-id: kiosk-id,
        started-at: current-block,
        expires-at: expires-at,
        active: true,
        auth-method: "qr-code"
      })
    
    (map-set active-sessions { user-id: user-id, kiosk-id: kiosk-id } { session-id: session-id })
    (update-user-sessions user-id session-id)
    (update-kiosk-stats kiosk-id true)
    (var-set next-session-id (+ session-id u1))
    (ok session-id)))

(define-public (end-session (session-id uint))
  (let 
    (
      (session-data (unwrap! (map-get? sessions { session-id: session-id }) ERR_INVALID_SESSION))
      (user-id (get user-id session-data))
      (kiosk-id (get kiosk-id session-data))
    )
    (asserts! (get active session-data) ERR_INVALID_SESSION)
    (map-set sessions { session-id: session-id } (merge session-data { active: false }))
    (map-delete active-sessions { user-id: user-id, kiosk-id: kiosk-id })
    (update-kiosk-stats kiosk-id false)
    (ok true)))

(define-public (update-user-credentials (fingerprint-hash (buff 64)) (qr-code (string-ascii 256)))
  (let 
    (
      (user-lookup-data (unwrap! (map-get? user-lookup { owner: tx-sender }) ERR_USER_NOT_FOUND))
      (user-id (get user-id user-lookup-data))
      (user-data (unwrap! (map-get? users { user-id: user-id }) ERR_USER_NOT_FOUND))
    )
    (asserts! (get active user-data) ERR_UNAUTHORIZED)
    (map-set users 
      { user-id: user-id } 
      (merge user-data { fingerprint-hash: fingerprint-hash, qr-code: qr-code }))
    (ok true)))

(define-public (toggle-user-status (user-id uint))
  (let 
    (
      (user-data (unwrap! (map-get? users { user-id: user-id }) ERR_USER_NOT_FOUND))
    )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (map-set users { user-id: user-id } (merge user-data { active: (not (get active user-data)) }))
    (ok (not (get active user-data)))))

(define-public (toggle-kiosk-status (kiosk-id uint))
  (let 
    (
      (kiosk-data (unwrap! (map-get? kiosks { kiosk-id: kiosk-id }) ERR_KIOSK_NOT_FOUND))
    )
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (map-set kiosks { kiosk-id: kiosk-id } (merge kiosk-data { active: (not (get active kiosk-data)) }))
    (ok (not (get active kiosk-data)))))

(define-public (set-session-timeout (new-timeout uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (var-set session-timeout new-timeout)
    (ok new-timeout)))

(define-read-only (get-user-info (user-id uint))
  (map-get? users { user-id: user-id }))

(define-read-only (get-user-by-principal (owner principal))
  (match (map-get? user-lookup { owner: owner })
    user-lookup-data (map-get? users { user-id: (get user-id user-lookup-data) })
    none))

(define-read-only (get-kiosk-info (kiosk-id uint))
  (map-get? kiosks { kiosk-id: kiosk-id }))

(define-read-only (get-kiosk-by-principal (owner principal))
  (match (map-get? kiosk-lookup { owner: owner })
    kiosk-lookup-data (map-get? kiosks { kiosk-id: (get kiosk-id kiosk-lookup-data) })
    none))

(define-read-only (get-session-info (session-id uint))
  (map-get? sessions { session-id: session-id }))

(define-read-only (is-session-valid (session-id uint))
  (match (map-get? sessions { session-id: session-id })
    session-data (and 
                   (get active session-data)
                   (> (get expires-at session-data) stacks-block-height))
    false))

(define-read-only (get-active-session (user-id uint) (kiosk-id uint))
  (map-get? active-sessions { user-id: user-id, kiosk-id: kiosk-id }))

(define-read-only (get-user-session-stats (user-id uint))
  (map-get? user-sessions { user-id: user-id }))

(define-read-only (get-kiosk-stats (kiosk-id uint))
  (map-get? kiosk-stats { kiosk-id: kiosk-id }))

(define-read-only (get-session-timeout)
  (var-get session-timeout))

(define-read-only (get-contract-stats)
  {
    total-users: (- (var-get next-user-id) u1),
    total-kiosks: (- (var-get next-kiosk-id) u1),
    total-sessions: (- (var-get next-session-id) u1),
    current-block: stacks-block-height
  })

(define-private (update-user-sessions (user-id uint) (session-id uint))
  (match (map-get? user-sessions { user-id: user-id })
    existing-stats 
      (map-set user-sessions 
        { user-id: user-id } 
        { 
          session-count: (+ (get session-count existing-stats) u1),
          last-session: session-id 
        })
    (map-set user-sessions 
      { user-id: user-id } 
      { session-count: u1, last-session: session-id })))

(define-private (update-kiosk-stats (kiosk-id uint) (is-new-session bool))
  (match (map-get? kiosk-stats { kiosk-id: kiosk-id })
    existing-stats
      (map-set kiosk-stats
        { kiosk-id: kiosk-id }
        {
          total-sessions: (if is-new-session 
                            (+ (get total-sessions existing-stats) u1)
                            (get total-sessions existing-stats)),
          active-sessions: (if is-new-session
                             (+ (get active-sessions existing-stats) u1)
                             (- (get active-sessions existing-stats) u1))
        })
    (map-set kiosk-stats 
      { kiosk-id: kiosk-id } 
      { total-sessions: u1, active-sessions: u1 })))

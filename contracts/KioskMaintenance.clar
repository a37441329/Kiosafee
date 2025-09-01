;; KioskMaintenance - Kiosk maintenance scheduling, incident reporting, and reputation management
;; Integrates with main Kiosafe contract to provide operational intelligence

;; Error constants
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_KIOSK_NOT_FOUND (err u201))
(define-constant ERR_MAINTENANCE_NOT_FOUND (err u202))
(define-constant ERR_INCIDENT_NOT_FOUND (err u203))
(define-constant ERR_INVALID_STATUS (err u204))
(define-constant ERR_INVALID_PRIORITY (err u205))
(define-constant ERR_MAINTENANCE_OVERDUE (err u206))
(define-constant ERR_KIOSK_UNDER_MAINTENANCE (err u207))

;; Contract owner
(define-constant CONTRACT_OWNER tx-sender)

;; Status constants
(define-constant STATUS_OPERATIONAL u1)
(define-constant STATUS_MAINTENANCE u2)
(define-constant STATUS_OUT_OF_SERVICE u3)
(define-constant STATUS_NEEDS_ATTENTION u4)

;; Priority constants
(define-constant PRIORITY_LOW u1)
(define-constant PRIORITY_MEDIUM u2)
(define-constant PRIORITY_HIGH u3)
(define-constant PRIORITY_CRITICAL u4)

;; Maintenance type constants
(define-constant MAINTENANCE_PREVENTIVE u1)
(define-constant MAINTENANCE_CORRECTIVE u2)
(define-constant MAINTENANCE_EMERGENCY u3)

;; Data variables
(define-data-var next-maintenance-id uint u1)
(define-data-var next-incident-id uint u1)
(define-data-var maintenance-interval uint u1008) ;; Default: ~1 week in blocks
(define-data-var reputation-threshold uint u700) ;; Min reputation for operational status

;; Kiosk health and reputation tracking
(define-map kiosk-health
  { kiosk-id: uint }
  {
    status: uint,
    reputation-score: uint,
    last-maintenance: uint,
    next-maintenance-due: uint,
    total-incidents: uint,
    uptime-percentage: uint,
    maintenance-technician: (optional principal)
  })

;; Maintenance records
(define-map maintenance-records
  { maintenance-id: uint }
  {
    kiosk-id: uint,
    maintenance-type: uint,
    scheduled-date: uint,
    completed-date: (optional uint),
    technician: principal,
    description: (string-ascii 500),
    status: (string-ascii 20),
    priority: uint,
    estimated-duration: uint,
    actual-duration: (optional uint)
  })

;; Incident reports
(define-map incident-reports
  { incident-id: uint }
  {
    kiosk-id: uint,
    reporter: principal,
    reported-at: uint,
    resolved-at: (optional uint),
    incident-type: (string-ascii 100),
    description: (string-ascii 500),
    severity: uint,
    resolution-notes: (optional (string-ascii 500)),
    resolved-by: (optional principal)
  })

;; Kiosk maintenance schedules
(define-map maintenance-schedule
  { kiosk-id: uint }
  { next-maintenance: uint, maintenance-frequency: uint })

;; Technician assignments
(define-map authorized-technicians
  { technician: principal }
  { active: bool, specializations: (list 10 (string-ascii 50)) })

;; Public functions for kiosk owners and admins

;; Initialize kiosk health tracking
(define-public (initialize-kiosk-health (kiosk-id uint))
  (let
    ((current-block stacks-block-height))
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (map-set kiosk-health
      { kiosk-id: kiosk-id }
      {
        status: STATUS_OPERATIONAL,
        reputation-score: u1000, ;; Start with perfect reputation
        last-maintenance: current-block,
        next-maintenance-due: (+ current-block (var-get maintenance-interval)),
        total-incidents: u0,
        uptime-percentage: u100,
        maintenance-technician: none
      })
    (map-set maintenance-schedule
      { kiosk-id: kiosk-id }
      { next-maintenance: (+ current-block (var-get maintenance-interval)), maintenance-frequency: (var-get maintenance-interval) })
    (ok true)))

;; Schedule maintenance
(define-public (schedule-maintenance (kiosk-id uint) (maintenance-type uint) (description (string-ascii 500)) (priority uint) (estimated-duration uint))
  (let
    ((maintenance-id (var-get next-maintenance-id))
     (current-block stacks-block-height)
     (scheduled-date (+ current-block u144))) ;; Schedule for next day
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (<= priority PRIORITY_CRITICAL) ERR_INVALID_PRIORITY)
    (asserts! (<= maintenance-type MAINTENANCE_EMERGENCY) ERR_INVALID_STATUS)
    
    (map-set maintenance-records
      { maintenance-id: maintenance-id }
      {
        kiosk-id: kiosk-id,
        maintenance-type: maintenance-type,
        scheduled-date: scheduled-date,
        completed-date: none,
        technician: tx-sender,
        description: description,
        status: "scheduled",
        priority: priority,
        estimated-duration: estimated-duration,
        actual-duration: none
      })
    
    ;; Update kiosk status if high priority maintenance
    (if (>= priority PRIORITY_HIGH)
      (update-kiosk-status kiosk-id STATUS_NEEDS_ATTENTION)
      true)
    
    (var-set next-maintenance-id (+ maintenance-id u1))
    (ok maintenance-id)))

;; Report incident
(define-public (report-incident (kiosk-id uint) (incident-type (string-ascii 100)) (description (string-ascii 500)) (severity uint))
  (let
    ((incident-id (var-get next-incident-id))
     (current-block stacks-block-height))
    (asserts! (<= severity PRIORITY_CRITICAL) ERR_INVALID_PRIORITY)
    
    (map-set incident-reports
      { incident-id: incident-id }
      {
        kiosk-id: kiosk-id,
        reporter: tx-sender,
        reported-at: current-block,
        resolved-at: none,
        incident-type: incident-type,
        description: description,
        severity: severity,
        resolution-notes: none,
        resolved-by: none
      })
    
    ;; Decrease reputation based on incident severity
    (decrease-reputation kiosk-id (calculate-reputation-penalty severity))
    
    ;; Auto-schedule emergency maintenance for critical incidents
    (if (is-eq severity PRIORITY_CRITICAL)
      (begin
        (schedule-emergency-maintenance kiosk-id incident-type)
        true)
      true)
    
    (var-set next-incident-id (+ incident-id u1))
    (ok incident-id)))

;; Complete maintenance
(define-public (complete-maintenance (maintenance-id uint) (actual-duration uint))
  (let
    ((maintenance-data (unwrap! (map-get? maintenance-records { maintenance-id: maintenance-id }) ERR_MAINTENANCE_NOT_FOUND))
     (current-block stacks-block-height)
     (kiosk-id (get kiosk-id maintenance-data)))
    (asserts! (is-eq tx-sender (get technician maintenance-data)) ERR_UNAUTHORIZED)
    
    (map-set maintenance-records
      { maintenance-id: maintenance-id }
      (merge maintenance-data {
        completed-date: (some current-block),
        status: "completed",
        actual-duration: (some actual-duration)
      }))
    
    ;; Update kiosk health after maintenance
    (update-kiosk-after-maintenance kiosk-id)
    (increase-reputation kiosk-id u50) ;; Reward for maintenance
    (ok true)))

;; Resolve incident
(define-public (resolve-incident (incident-id uint) (resolution-notes (string-ascii 500)))
  (let
    ((incident-data (unwrap! (map-get? incident-reports { incident-id: incident-id }) ERR_INCIDENT_NOT_FOUND))
     (current-block stacks-block-height)
     (kiosk-id (get kiosk-id incident-data)))
    (asserts! (or (is-eq tx-sender CONTRACT_OWNER) (is-authorized-technician tx-sender)) ERR_UNAUTHORIZED)
    
    (map-set incident-reports
      { incident-id: incident-id }
      (merge incident-data {
        resolved-at: (some current-block),
        resolution-notes: (some resolution-notes),
        resolved-by: (some tx-sender)
      }))
    
    ;; Increase reputation for quick resolution
    (increase-reputation kiosk-id (calculate-resolution-bonus (get severity incident-data) (get reported-at incident-data) current-block))
    (ok true)))

;; Add authorized technician
(define-public (add-technician (technician principal) (specializations (list 10 (string-ascii 50))))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (map-set authorized-technicians
      { technician: technician }
      { active: true, specializations: specializations })
    (ok true)))

;; Update kiosk status manually
(define-public (update-kiosk-status-manual (kiosk-id uint) (new-status uint))
  (begin
    (asserts! (or (is-eq tx-sender CONTRACT_OWNER) (is-authorized-technician tx-sender)) ERR_UNAUTHORIZED)
    (asserts! (<= new-status STATUS_NEEDS_ATTENTION) ERR_INVALID_STATUS)
    (update-kiosk-status kiosk-id new-status)
    (ok true)))

;; Read-only functions

(define-read-only (get-kiosk-health (kiosk-id uint))
  (map-get? kiosk-health { kiosk-id: kiosk-id }))

(define-read-only (get-maintenance-record (maintenance-id uint))
  (map-get? maintenance-records { maintenance-id: maintenance-id }))

(define-read-only (get-incident-report (incident-id uint))
  (map-get? incident-reports { incident-id: incident-id }))

(define-read-only (is-kiosk-operational (kiosk-id uint))
  (match (map-get? kiosk-health { kiosk-id: kiosk-id })
    health-data (and
                  (is-eq (get status health-data) STATUS_OPERATIONAL)
                  (>= (get reputation-score health-data) (var-get reputation-threshold)))
    false))

(define-read-only (get-overdue-maintenance)
  (let ((current-block stacks-block-height))
    {
      current-block: current-block,
      maintenance-interval: (var-get maintenance-interval),
      message: "Use off-chain indexing to find overdue maintenance"
    }))

(define-read-only (get-kiosk-incidents (kiosk-id uint))
  {
    kiosk-id: kiosk-id,
    message: "Use off-chain indexing to find incidents by kiosk-id"
  })

(define-read-only (is-authorized-technician (technician principal))
  (match (map-get? authorized-technicians { technician: technician })
    tech-data (get active tech-data)
    false))

(define-read-only (get-technician-info (technician principal))
  (map-get? authorized-technicians { technician: technician }))

(define-read-only (get-maintenance-stats)
  {
    total-maintenance-records: (- (var-get next-maintenance-id) u1),
    total-incidents: (- (var-get next-incident-id) u1),
    maintenance-interval: (var-get maintenance-interval),
    reputation-threshold: (var-get reputation-threshold)
  })

;; Private helper functions

(define-private (update-kiosk-status (kiosk-id uint) (new-status uint))
  (match (map-get? kiosk-health { kiosk-id: kiosk-id })
    health-data
      (map-set kiosk-health
        { kiosk-id: kiosk-id }
        (merge health-data { status: new-status }))
    false))

(define-private (calculate-reputation-penalty (severity uint))
  (if (is-eq severity PRIORITY_CRITICAL)
    u100
    (if (is-eq severity PRIORITY_HIGH)
      u50
      (if (is-eq severity PRIORITY_MEDIUM)
        u25
        u10))))

(define-private (calculate-resolution-bonus (severity uint) (reported-at uint) (resolved-at uint))
  (let ((resolution-time (- resolved-at reported-at)))
    (if (< resolution-time u72) ;; Resolved within ~12 hours
      (if (is-eq severity PRIORITY_CRITICAL) u75 u25)
      u10)))

(define-private (decrease-reputation (kiosk-id uint) (penalty uint))
  (match (map-get? kiosk-health { kiosk-id: kiosk-id })
    health-data
      (let ((current-reputation (get reputation-score health-data))
            (new-reputation (if (> current-reputation penalty)
                              (- current-reputation penalty)
                              u0)))
        (map-set kiosk-health
          { kiosk-id: kiosk-id }
          (merge health-data { 
            reputation-score: new-reputation,
            total-incidents: (+ (get total-incidents health-data) u1)
          }))
        ;; Update status if reputation drops below threshold
        (if (< new-reputation (var-get reputation-threshold))
          (update-kiosk-status kiosk-id STATUS_NEEDS_ATTENTION)
          true))
    false))

(define-private (increase-reputation (kiosk-id uint) (bonus uint))
  (match (map-get? kiosk-health { kiosk-id: kiosk-id })
    health-data
      (let ((current-reputation (get reputation-score health-data))
            (new-reputation (if (< (+ current-reputation bonus) u1000)
                              (+ current-reputation bonus)
                              u1000)))
        (map-set kiosk-health
          { kiosk-id: kiosk-id }
          (merge health-data { reputation-score: new-reputation }))
        ;; Restore operational status if reputation is good enough
        (if (and (>= new-reputation (var-get reputation-threshold))
                 (is-eq (get status health-data) STATUS_NEEDS_ATTENTION))
          (update-kiosk-status kiosk-id STATUS_OPERATIONAL)
          true))
    false))

(define-private (update-kiosk-after-maintenance (kiosk-id uint))
  (match (map-get? kiosk-health { kiosk-id: kiosk-id })
    health-data
      (let ((current-block stacks-block-height))
        (map-set kiosk-health
          { kiosk-id: kiosk-id }
          (merge health-data {
            status: STATUS_OPERATIONAL,
            last-maintenance: current-block,
            next-maintenance-due: (+ current-block (var-get maintenance-interval))
          }))
        (map-set maintenance-schedule
          { kiosk-id: kiosk-id }
          { 
            next-maintenance: (+ current-block (var-get maintenance-interval)), 
            maintenance-frequency: (var-get maintenance-interval) 
          }))
    false))

(define-private (schedule-emergency-maintenance (kiosk-id uint) (issue-description (string-ascii 100)))
  (let
    ((maintenance-id (var-get next-maintenance-id))
     (current-block stacks-block-height))
    
    (map-set maintenance-records
      { maintenance-id: maintenance-id }
      {
        kiosk-id: kiosk-id,
        maintenance-type: MAINTENANCE_EMERGENCY,
        scheduled-date: current-block, ;; Emergency - schedule immediately
        completed-date: none,
        technician: CONTRACT_OWNER,
        description: issue-description,
        status: "emergency",
        priority: PRIORITY_CRITICAL,
        estimated-duration: u24, ;; 4 hours
        actual-duration: none
      })
    
    (update-kiosk-status kiosk-id STATUS_OUT_OF_SERVICE)
    (var-set next-maintenance-id (+ maintenance-id u1))
    maintenance-id))

;; Admin functions

(define-public (set-maintenance-interval (new-interval uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (var-set maintenance-interval new-interval)
    (ok new-interval)))

(define-public (set-reputation-threshold (new-threshold uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (<= new-threshold u1000) ERR_INVALID_STATUS)
    (var-set reputation-threshold new-threshold)
    (ok new-threshold)))

(define-public (deactivate-technician (technician principal))
  (let
    ((tech-data (unwrap! (map-get? authorized-technicians { technician: technician }) ERR_UNAUTHORIZED)))
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (map-set authorized-technicians
      { technician: technician }
      (merge tech-data { active: false }))
    (ok true)))

;; Utility functions for integration

(define-public (check-kiosk-maintenance-status (kiosk-id uint))
  (match (map-get? kiosk-health { kiosk-id: kiosk-id })
    health-data
      (let ((current-block stacks-block-height)
            (next-due (get next-maintenance-due health-data)))
        (if (> current-block next-due)
          (begin
            (update-kiosk-status kiosk-id STATUS_MAINTENANCE)
            (ok { overdue: true, blocks-difference: (- current-block next-due) }))
          (ok { overdue: false, blocks-difference: (- next-due current-block) })))
    ERR_KIOSK_NOT_FOUND))

(define-public (bulk-health-check (kiosk-ids (list 50 uint)))
  (ok (map check-single-kiosk-health kiosk-ids)))

(define-private (check-single-kiosk-health (kiosk-id uint))
  (match (map-get? kiosk-health { kiosk-id: kiosk-id })
    health-data
      {
        kiosk-id: kiosk-id,
        status: (get status health-data),
        reputation: (get reputation-score health-data),
        operational: (and 
                       (is-eq (get status health-data) STATUS_OPERATIONAL)
                       (>= (get reputation-score health-data) (var-get reputation-threshold)))
      }
    {
      kiosk-id: kiosk-id,
      status: u0,
      reputation: u0,
      operational: false
    }))

;; Statistics and reporting

(define-read-only (get-maintenance-summary (kiosk-id uint))
  (match (map-get? kiosk-health { kiosk-id: kiosk-id })
    health-data
      (some {
        kiosk-id: kiosk-id,
        current-status: (get status health-data),
        reputation-score: (get reputation-score health-data),
        last-maintenance: (get last-maintenance health-data),
        next-maintenance-due: (get next-maintenance-due health-data),
        total-incidents: (get total-incidents health-data),
        uptime-percentage: (get uptime-percentage health-data),
        is-operational: (>= (get reputation-score health-data) (var-get reputation-threshold)),
        days-since-maintenance: (/ (- stacks-block-height (get last-maintenance health-data)) u144)
      })
    none))

(define-read-only (get-system-health-overview)
  {
    total-maintenance-records: (- (var-get next-maintenance-id) u1),
    total-incidents: (- (var-get next-incident-id) u1),
    maintenance-interval-blocks: (var-get maintenance-interval),
    reputation-threshold: (var-get reputation-threshold),
    current-block: stacks-block-height
  })

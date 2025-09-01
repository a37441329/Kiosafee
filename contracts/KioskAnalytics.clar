;; KioskAnalytics - Advanced usage analytics and loyalty rewards system
;; Integrates with Kiosafe and KioskMaintenance for comprehensive kiosk ecosystem

;; Error constants
(define-constant ERR_UNAUTHORIZED (err u300))
(define-constant ERR_USER_NOT_FOUND (err u301))
(define-constant ERR_KIOSK_NOT_FOUND (err u302))
(define-constant ERR_INVALID_PERIOD (err u303))
(define-constant ERR_INSUFFICIENT_POINTS (err u304))
(define-constant ERR_REWARD_NOT_FOUND (err u305))
(define-constant ERR_ALREADY_CLAIMED (err u306))

;; Contract owner
(define-constant CONTRACT_OWNER tx-sender)

;; Analytics period constants
(define-constant PERIOD_DAILY u144)     ;; ~24 hours in blocks
(define-constant PERIOD_WEEKLY u1008)   ;; ~7 days in blocks  
(define-constant PERIOD_MONTHLY u4320)  ;; ~30 days in blocks

;; Data variables
(define-data-var next-analytics-id uint u1)
(define-data-var next-reward-id uint u1)
(define-data-var loyalty-point-rate uint u10) ;; Points per successful session
(define-data-var analytics-retention-blocks uint u43200) ;; ~300 days retention

;; User analytics tracking
(define-map user-analytics
  { user-id: uint, period-start: uint }
  {
    sessions-count: uint,
    total-session-time: uint,
    unique-kiosks-used: uint,
    authentication-failures: uint,
    preferred-auth-method: (string-ascii 20),
    peak-usage-hour: uint,
    loyalty-points-earned: uint
  })

;; Kiosk analytics tracking
(define-map kiosk-analytics
  { kiosk-id: uint, period-start: uint }
  {
    unique-users: uint,
    total-sessions: uint,
    average-session-duration: uint,
    peak-usage-periods: (list 24 uint),
    authentication-success-rate: uint,
    revenue-generated: uint,
    maintenance-cost: uint
  })

;; Global usage patterns
(define-map usage-patterns
  { period-start: uint }
  {
    total-active-users: uint,
    total-sessions: uint,
    most-popular-kiosk: uint,
    average-session-duration: uint,
    total-loyalty-points-distributed: uint
  })

;; User loyalty points
(define-map user-loyalty
  { user-id: uint }
  {
    total-points: uint,
    points-spent: uint,
    tier-level: uint,
    tier-benefits: (list 5 (string-ascii 100)),
    last-activity: uint
  })

;; Loyalty reward catalog
(define-map loyalty-rewards
  { reward-id: uint }
  {
    reward-name: (string-ascii 100),
    description: (string-ascii 300),
    points-required: uint,
    available-quantity: uint,
    claimed-count: uint,
    active: bool,
    reward-type: (string-ascii 50)
  })

;; User reward claims
(define-map reward-claims
  { user-id: uint, reward-id: uint }
  {
    claimed-at: uint,
    claim-status: (string-ascii 20),
    fulfillment-date: (optional uint)
  })

;; Session analytics details
(define-map session-analytics
  { analytics-id: uint }
  {
    user-id: uint,
    kiosk-id: uint,
    session-start: uint,
    session-end: uint,
    session-duration: uint,
    auth-method: (string-ascii 20),
    location-data: (string-ascii 100),
    transaction-count: uint,
    user-rating: (optional uint)
  })

;; Public functions

;; Record session analytics when session ends
(define-public (record-session-analytics 
  (user-id uint) 
  (kiosk-id uint) 
  (session-start uint)
  (session-duration uint)
  (auth-method (string-ascii 20))
  (transaction-count uint))
  (let
    ((analytics-id (var-get next-analytics-id))
     (current-block stacks-block-height)
     (period-start (get-period-start current-block PERIOD_DAILY))
     (loyalty-points (var-get loyalty-point-rate)))
    
    ;; Record detailed session analytics
    (map-set session-analytics
      { analytics-id: analytics-id }
      {
        user-id: user-id,
        kiosk-id: kiosk-id,
        session-start: session-start,
        session-end: current-block,
        session-duration: session-duration,
        auth-method: auth-method,
        location-data: "kiosk-location", ;; Could be enhanced with actual location
        transaction-count: transaction-count,
        user-rating: none
      })
    
    ;; Update user analytics for current period
    (update-user-period-analytics user-id period-start session-duration auth-method)
    
    ;; Update kiosk analytics
    (update-kiosk-period-analytics kiosk-id period-start session-duration)
    
    ;; Award loyalty points
    (award-loyalty-points user-id loyalty-points)
    
    (var-set next-analytics-id (+ analytics-id u1))
    (ok analytics-id)))

;; Create loyalty reward
(define-public (create-loyalty-reward 
  (reward-name (string-ascii 100))
  (description (string-ascii 300))
  (points-required uint)
  (available-quantity uint)
  (reward-type (string-ascii 50)))
  (let
    ((reward-id (var-get next-reward-id)))
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    
    (map-set loyalty-rewards
      { reward-id: reward-id }
      {
        reward-name: reward-name,
        description: description,
        points-required: points-required,
        available-quantity: available-quantity,
        claimed-count: u0,
        active: true,
        reward-type: reward-type
      })
    
    (var-set next-reward-id (+ reward-id u1))
    (ok reward-id)))

;; Claim loyalty reward
(define-public (claim-loyalty-reward (user-id uint) (reward-id uint))
  (let
    ((user-loyalty-data (unwrap! (map-get? user-loyalty { user-id: user-id }) ERR_USER_NOT_FOUND))
     (reward-data (unwrap! (map-get? loyalty-rewards { reward-id: reward-id }) ERR_REWARD_NOT_FOUND))
     (current-block stacks-block-height))
    
    ;; Check if user has enough points
    (asserts! (>= (get total-points user-loyalty-data) (get points-required reward-data)) ERR_INSUFFICIENT_POINTS)
    
    ;; Check if reward is available
    (asserts! (get active reward-data) ERR_REWARD_NOT_FOUND)
    (asserts! (> (get available-quantity reward-data) (get claimed-count reward-data)) ERR_REWARD_NOT_FOUND)
    
    ;; Check if already claimed (for unique rewards)
    (asserts! (is-none (map-get? reward-claims { user-id: user-id, reward-id: reward-id })) ERR_ALREADY_CLAIMED)
    
    ;; Deduct points from user
    (map-set user-loyalty
      { user-id: user-id }
      (merge user-loyalty-data {
        points-spent: (+ (get points-spent user-loyalty-data) (get points-required reward-data)),
        last-activity: current-block
      }))
    
    ;; Update reward claimed count
    (map-set loyalty-rewards
      { reward-id: reward-id }
      (merge reward-data {
        claimed-count: (+ (get claimed-count reward-data) u1)
      }))
    
    ;; Record claim
    (map-set reward-claims
      { user-id: user-id, reward-id: reward-id }
      {
        claimed-at: current-block,
        claim-status: "pending",
        fulfillment-date: none
      })
    
    (ok true)))

;; Rate session experience (1-5 stars)
(define-public (rate-session (analytics-id uint) (rating uint))
  (let
    ((session-data (unwrap! (map-get? session-analytics { analytics-id: analytics-id }) ERR_USER_NOT_FOUND)))
    (asserts! (<= rating u5) ERR_INVALID_PERIOD)
    (asserts! (>= rating u1) ERR_INVALID_PERIOD)
    
    (map-set session-analytics
      { analytics-id: analytics-id }
      (merge session-data { user-rating: (some rating) }))
    
    ;; Award bonus points for feedback
    (award-loyalty-points (get user-id session-data) u5)
    (ok true)))

;; Admin functions

;; Set loyalty point rate
(define-public (set-loyalty-point-rate (new-rate uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (var-set loyalty-point-rate new-rate)
    (ok new-rate)))

;; Fulfill reward claim
(define-public (fulfill-reward-claim (user-id uint) (reward-id uint))
  (let
    ((claim-data (unwrap! (map-get? reward-claims { user-id: user-id, reward-id: reward-id }) ERR_REWARD_NOT_FOUND))
     (current-block stacks-block-height))
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    
    (map-set reward-claims
      { user-id: user-id, reward-id: reward-id }
      (merge claim-data {
        claim-status: "fulfilled",
        fulfillment-date: (some current-block)
      }))
    (ok true)))

;; Generate usage report for specific period
(define-public (generate-usage-report (period-start uint) (period-type uint))
  (let
    ((current-block stacks-block-height))
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (<= period-type PERIOD_MONTHLY) ERR_INVALID_PERIOD)
    
    ;; This would typically aggregate data from multiple sources
    ;; In a real implementation, this might trigger off-chain analytics
    (ok {
      period-start: period-start,
      period-type: period-type,
      report-generated-at: current-block,
      message: "Report generation initiated - check off-chain analytics"
    })))

;; Read-only functions

;; Get user analytics for specific period
(define-read-only (get-user-analytics (user-id uint) (period-start uint))
  (map-get? user-analytics { user-id: user-id, period-start: period-start }))

;; Get kiosk analytics for specific period  
(define-read-only (get-kiosk-analytics (kiosk-id uint) (period-start uint))
  (map-get? kiosk-analytics { kiosk-id: kiosk-id, period-start: period-start }))

;; Get user loyalty information
(define-read-only (get-user-loyalty (user-id uint))
  (map-get? user-loyalty { user-id: user-id }))

;; Get available loyalty rewards
(define-read-only (get-loyalty-reward (reward-id uint))
  (map-get? loyalty-rewards { reward-id: reward-id }))

;; Get user's reward claims
(define-read-only (get-reward-claim (user-id uint) (reward-id uint))
  (map-get? reward-claims { user-id: user-id, reward-id: reward-id }))

;; Get session analytics
(define-read-only (get-session-analytics (analytics-id uint))
  (map-get? session-analytics { analytics-id: analytics-id }))

;; Get usage patterns for period
(define-read-only (get-usage-patterns (period-start uint))
  (map-get? usage-patterns { period-start: period-start }))

;; Get analytics summary
(define-read-only (get-analytics-summary)
  {
    total-analytics-records: (- (var-get next-analytics-id) u1),
    total-rewards-available: (- (var-get next-reward-id) u1),
    current-loyalty-rate: (var-get loyalty-point-rate),
    retention-period-blocks: (var-get analytics-retention-blocks),
    current-block: stacks-block-height
  })

;; Check user tier level based on points
(define-read-only (calculate-user-tier (total-points uint))
  (if (>= total-points u10000)
    { tier: u5, name: "Diamond", benefits: (list "Priority Support" "Exclusive Rewards" "Extended Sessions" "Premium Locations" "VIP Access") }
    (if (>= total-points u5000)
      { tier: u4, name: "Platinum", benefits: (list "Priority Support" "Exclusive Rewards" "Extended Sessions" "Premium Locations") }
      (if (>= total-points u2000)
        { tier: u3, name: "Gold", benefits: (list "Priority Support" "Exclusive Rewards" "Extended Sessions") }
        (if (>= total-points u500)
          { tier: u2, name: "Silver", benefits: (list "Priority Support" "Exclusive Rewards") }
          { tier: u1, name: "Bronze", benefits: (list "Priority Support") })))))

;; Private helper functions

;; Calculate period start for analytics grouping
(define-private (get-period-start (current-block uint) (period-length uint))
  (- current-block (mod current-block period-length)))

;; Update user analytics for a period
(define-private (update-user-period-analytics (user-id uint) (period-start uint) (session-duration uint) (auth-method (string-ascii 20)))
  (match (map-get? user-analytics { user-id: user-id, period-start: period-start })
    existing-data
      (map-set user-analytics
        { user-id: user-id, period-start: period-start }
        (merge existing-data {
          sessions-count: (+ (get sessions-count existing-data) u1),
          total-session-time: (+ (get total-session-time existing-data) session-duration),
          preferred-auth-method: auth-method,
          loyalty-points-earned: (+ (get loyalty-points-earned existing-data) (var-get loyalty-point-rate))
        }))
    (map-set user-analytics
      { user-id: user-id, period-start: period-start }
      {
        sessions-count: u1,
        total-session-time: session-duration,
        unique-kiosks-used: u1,
        authentication-failures: u0,
        preferred-auth-method: auth-method,
        peak-usage-hour: u0,
        loyalty-points-earned: (var-get loyalty-point-rate)
      })))

;; Update kiosk analytics for a period
(define-private (update-kiosk-period-analytics (kiosk-id uint) (period-start uint) (session-duration uint))
  (match (map-get? kiosk-analytics { kiosk-id: kiosk-id, period-start: period-start })
    existing-data
      (map-set kiosk-analytics
        { kiosk-id: kiosk-id, period-start: period-start }
        (merge existing-data {
          total-sessions: (+ (get total-sessions existing-data) u1),
          average-session-duration: (/ (+ (* (get average-session-duration existing-data) (get total-sessions existing-data)) session-duration) (+ (get total-sessions existing-data) u1))
        }))
    (map-set kiosk-analytics
      { kiosk-id: kiosk-id, period-start: period-start }
      {
        unique-users: u1,
        total-sessions: u1,
        average-session-duration: session-duration,
        peak-usage-periods: (list u0),
        authentication-success-rate: u100,
        revenue-generated: u0,
        maintenance-cost: u0
      })))

;; Award loyalty points to user
(define-private (award-loyalty-points (user-id uint) (points uint))
  (match (map-get? user-loyalty { user-id: user-id })
    existing-loyalty
      (let 
        ((new-total-points (+ (get total-points existing-loyalty) points))
         (new-tier-level (get tier (calculate-user-tier new-total-points))))
        (map-set user-loyalty
          { user-id: user-id }
          (merge existing-loyalty {
            total-points: new-total-points,
            tier-level: new-tier-level,
            last-activity: stacks-block-height
          })))
    (let
      ((tier-info (calculate-user-tier points)))
      (map-set user-loyalty
        { user-id: user-id }
        {
          total-points: points,
          points-spent: u0,
          tier-level: (get tier tier-info),
          tier-benefits: (get benefits tier-info),
          last-activity: stacks-block-height
        }))))

;; Record authentication failure for analytics
(define-public (record-auth-failure (user-id uint) (kiosk-id uint))
  (let
    ((period-start (get-period-start stacks-block-height PERIOD_DAILY)))
    (match (map-get? user-analytics { user-id: user-id, period-start: period-start })
      existing-data
        (map-set user-analytics
          { user-id: user-id, period-start: period-start }
          (merge existing-data {
            authentication-failures: (+ (get authentication-failures existing-data) u1)
          }))
      ;; Create new analytics record for failed auth
      (map-set user-analytics
        { user-id: user-id, period-start: period-start }
        {
          sessions-count: u0,
          total-session-time: u0,
          unique-kiosks-used: u0,
          authentication-failures: u1,
          preferred-auth-method: "unknown",
          peak-usage-hour: u0,
          loyalty-points-earned: u0
        }))
    (ok true)))

;; Analytics insights and reporting

;; Get user behavior insights
(define-read-only (get-user-insights (user-id uint))
  (let
    ((loyalty-data (map-get? user-loyalty { user-id: user-id }))
     (current-period-start (get-period-start stacks-block-height PERIOD_WEEKLY))
     (weekly-analytics (map-get? user-analytics { user-id: user-id, period-start: current-period-start })))
    {
      loyalty-status: loyalty-data,
      weekly-usage: weekly-analytics,
      tier-info: (match loyalty-data
                   loyalty-info (calculate-user-tier (get total-points loyalty-info))
                   (calculate-user-tier u0)),
      engagement-score: (match weekly-analytics
                          analytics (+ (* (get sessions-count analytics) u10) (/ (get total-session-time analytics) u100))
                          u0)
    }))

;; Get kiosk performance insights
(define-read-only (get-kiosk-insights (kiosk-id uint))
  (let
    ((current-period-start (get-period-start stacks-block-height PERIOD_WEEKLY))
     (weekly-analytics (map-get? kiosk-analytics { kiosk-id: kiosk-id, period-start: current-period-start })))
    {
      weekly-performance: weekly-analytics,
      utilization-score: (match weekly-analytics
                           analytics (let ((score (* (get total-sessions analytics) u5)))
                                      (if (> score u100) u100 score))
                           u0),
      efficiency-rating: (match weekly-analytics
                           analytics (if (> (get average-session-duration analytics) u0)
                                      (let ((rating (/ u1440 (get average-session-duration analytics))))
                                        (if (> rating u100) u100 rating)) ;; Efficiency based on session duration
                                      u0)
                           u0)
    }))

;; Get system-wide analytics dashboard
(define-read-only (get-analytics-dashboard)
  (let
    ((current-period-start (get-period-start stacks-block-height PERIOD_WEEKLY)))
    {
      current-period: current-period-start,
      system-stats: {
        total-analytics-records: (- (var-get next-analytics-id) u1),
        total-loyalty-rewards: (- (var-get next-reward-id) u1),
        loyalty-point-rate: (var-get loyalty-point-rate)
      },
      period-overview: (map-get? usage-patterns { period-start: current-period-start }),
      current-block: stacks-block-height
    }))

;; Predictive analytics - identify users at risk of churning
(define-read-only (get-churn-risk-indicators (user-id uint))
  (let
    ((loyalty-data (map-get? user-loyalty { user-id: user-id }))
     (current-block stacks-block-height))
    (match loyalty-data
      loyalty-info
        (let
          ((days-since-activity (/ (- current-block (get last-activity loyalty-info)) u144)))
          {
            user-id: user-id,
            days-since-last-activity: days-since-activity,
            churn-risk-level: (if (> days-since-activity u30)
                                "high"
                                (if (> days-since-activity u14)
                                  "medium"
                                  "low")),
            recommended-action: (if (> days-since-activity u30)
                                  "Send re-engagement reward"
                                  (if (> days-since-activity u14)
                                    "Send usage reminder"
                                    "User active"))
          })
      {
        user-id: user-id,
        days-since-last-activity: u999,
        churn-risk-level: "unknown",
        recommended-action: "User not found in loyalty system"
      })))

;; Get popular usage times (simulation - would be enhanced with real data)
(define-read-only (get-popular-usage-times (kiosk-id uint))
  {
    kiosk-id: kiosk-id,
    peak-hours: (list u9 u12 u14 u17 u19), ;; 9am, 12pm, 2pm, 5pm, 7pm
    usage-distribution: {
      morning: u25,   ;; 6am-12pm
      afternoon: u35, ;; 12pm-6pm  
      evening: u30,   ;; 6pm-12am
      night: u10      ;; 12am-6am
    },
    busiest-day: "weekday",
    recommendation: "Consider extended hours during peak times"
  })

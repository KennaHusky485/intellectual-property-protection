;; Enforcement Network Contract
;; A comprehensive smart contract for monitoring IP infringement, processing takedown requests,
;; managing legal proceedings, and coordinating with enforcement agencies

;; Constants
(define-constant CONTRACT_ADMIN tx-sender)
(define-constant ERR_NOT_FOUND (err u404))
(define-constant ERR_UNAUTHORIZED (err u401))
(define-constant ERR_INVALID_INPUT (err u400))
(define-constant ERR_ALREADY_PROCESSED (err u409))
(define-constant ERR_INSUFFICIENT_EVIDENCE (err u402))
(define-constant ERR_EXPIRED (err u408))
(define-constant INFRINGEMENT_REPORT_FEE u500000) ;; 0.5 STX in microSTX
(define-constant TAKEDOWN_PROCESSING_FEE u1000000) ;; 1 STX in microSTX
(define-constant MAX_EVIDENCE_ITEMS u10)
(define-constant DISPUTE_RESOLUTION_PERIOD u2592000) ;; 30 days in seconds

;; Data Variables
(define-data-var next-report-id uint u1)
(define-data-var next-takedown-id uint u1)
(define-data-var next-case-id uint u1)
(define-data-var total-infringement-reports uint u0)
(define-data-var total-resolved-cases uint u0)
(define-data-var network-reputation uint u100)

;; Data Maps
;; Infringement Reports
(define-map infringement-reports uint {
    reporter: principal,
    ip-owner: principal,
    infringing-url: (string-utf8 200),
    ip-reference: uint,
    evidence-hash: (string-ascii 64),
    description: (string-utf8 500),
    report-time: uint,
    status: (string-ascii 25),
    priority-level: uint,
    reviewer: (optional principal)
})

;; Evidence Storage
(define-map evidence-storage uint (list 10 {
    evidence-type: (string-ascii 30),
    evidence-url: (string-utf8 200),
    hash: (string-ascii 64),
    submitted-by: principal,
    timestamp: uint
}))

;; Takedown Requests
(define-map takedown-requests uint {
    report-id: uint,
    requestor: principal,
    target-platform: (string-utf8 100),
    target-url: (string-utf8 200),
    legal-basis: (string-utf8 300),
    request-time: uint,
    status: (string-ascii 25),
    response-deadline: uint,
    compliance-status: (string-ascii 25)
})

;; Legal Proceedings
(define-map legal-cases uint {
    infringement-id: uint,
    plaintiff: principal,
    defendant-info: (string-utf8 200),
    case-type: (string-ascii 30),
    jurisdiction: (string-ascii 50),
    filing-time: uint,
    status: (string-ascii 25),
    settlement-amount: (optional uint),
    resolution-time: (optional uint)
})

;; Enforcement Agency Coordination
(define-map agency-reports uint {
    case-id: uint,
    agency-type: (string-ascii 50),
    coordination-level: (string-ascii 30),
    shared-evidence: bool,
    collaboration-status: (string-ascii 25),
    last-update: uint
})

;; Dispute Resolution
(define-map dispute-resolutions uint {
    case-id: uint,
    mediator: principal,
    resolution-type: (string-ascii 30),
    resolution-details: (string-utf8 400),
    resolution-time: uint,
    accepted-by-parties: bool,
    enforcement-required: bool
})

;; Authorized Enforcement Agents
(define-map authorized-agents principal {
    agent-type: (string-ascii 30),
    jurisdiction: (string-ascii 50),
    authorization-level: uint,
    cases-handled: uint,
    success-rate: uint,
    active: bool
})

;; Platform Monitoring Status
(define-map monitored-platforms (string-utf8 100) {
    platform-name: (string-utf8 100),
    monitoring-active: bool,
    last-scan-time: uint,
    infringements-detected: uint,
    compliance-rate: uint
})

;; Private Functions
;; Generate next unique report ID
(define-private (get-next-report-id)
    (let ((current-id (var-get next-report-id)))
        (var-set next-report-id (+ current-id u1))
        current-id
    )
)

;; Generate next unique takedown ID
(define-private (get-next-takedown-id)
    (let ((current-id (var-get next-takedown-id)))
        (var-set next-takedown-id (+ current-id u1))
        current-id
    )
)

;; Generate next unique case ID
(define-private (get-next-case-id)
    (let ((current-id (var-get next-case-id)))
        (var-set next-case-id (+ current-id u1))
        current-id
    )
)

;; Validate priority level (1-5 scale)
(define-private (is-valid-priority (priority uint))
    (and (>= priority u1) (<= priority u5))
)

;; Calculate response deadline based on priority
(define-private (calculate-deadline (priority uint))
    (let ((current-time stacks-block-height))
        (if (is-eq priority u5) ;; Critical priority
            (+ current-time u86400)    ;; 1 day
            (if (is-eq priority u4)    ;; High priority
                (+ current-time u259200)   ;; 3 days
                (+ current-time u604800)   ;; 7 days (normal/low priority)
            )
        )
    )
)

;; Validate agent authorization
(define-private (is-authorized-agent (agent principal))
    (match (map-get? authorized-agents agent)
        agent-data (get active agent-data)
        false
    )
)

;; Update agent statistics
(define-private (update-agent-stats (agent principal) (case-resolved bool))
    (match (map-get? authorized-agents agent)
        agent-data (
            let (
                (current-cases (get cases-handled agent-data))
                (current-success (get success-rate agent-data))
                (new-cases (+ current-cases u1))
                (new-success-rate (if case-resolved
                    (/ (+ (* current-success current-cases) u100) new-cases)
                    (/ (* current-success current-cases) new-cases)
                ))
            )
            (map-set authorized-agents agent (merge agent-data {
                cases-handled: new-cases,
                success-rate: new-success-rate
            }))
            true
        )
        false
    )
)

;; Public Functions
;; Report IP infringement
(define-public (report-infringement (ip-owner principal)
                                   (infringing-url (string-utf8 200))
                                   (ip-reference uint)
                                   (evidence-hash (string-ascii 64))
                                   (description (string-utf8 500))
                                   (priority-level uint))
    (let (
        (report-id (get-next-report-id))
        (current-time stacks-block-height)
        (report-fee INFRINGEMENT_REPORT_FEE)
    )
        ;; Validate inputs
        (asserts! (> (len infringing-url) u0) ERR_INVALID_INPUT)
        (asserts! (> (len evidence-hash) u0) ERR_INVALID_INPUT)
        (asserts! (> (len description) u0) ERR_INVALID_INPUT)
        (asserts! (is-valid-priority priority-level) ERR_INVALID_INPUT)
        
        ;; Process report fee
        (try! (stx-transfer? report-fee tx-sender CONTRACT_ADMIN))
        
        ;; Create infringement report
        (map-set infringement-reports report-id {
            reporter: tx-sender,
            ip-owner: ip-owner,
            infringing-url: infringing-url,
            ip-reference: ip-reference,
            evidence-hash: evidence-hash,
            description: description,
            report-time: current-time,
            status: "pending-review",
            priority-level: priority-level,
            reviewer: none
        })
        
        ;; Update counters
        (var-set total-infringement-reports (+ (var-get total-infringement-reports) u1))
        
        (print {
            event: "infringement-reported",
            report-id: report-id,
            reporter: tx-sender,
            ip-owner: ip-owner,
            infringing-url: infringing-url,
            priority-level: priority-level,
            report-time: current-time
        })
        
        (ok report-id)
    )
)

;; Process takedown request
(define-public (process-takedown (report-id uint)
                                 (target-platform (string-utf8 100))
                                 (legal-basis (string-utf8 300)))
    (let (
        (report (unwrap! (map-get? infringement-reports report-id) ERR_NOT_FOUND))
        (takedown-id (get-next-takedown-id))
        (current-time stacks-block-height)
        (priority (get priority-level report))
        (deadline (calculate-deadline priority))
        (processing-fee TAKEDOWN_PROCESSING_FEE)
    )
        ;; Validate authorization
        (asserts! (or 
            (is-eq tx-sender (get ip-owner report))
            (is-authorized-agent tx-sender)
        ) ERR_UNAUTHORIZED)
        
        ;; Validate report status
        (asserts! (is-eq (get status report) "verified") ERR_INVALID_INPUT)
        
        ;; Process takedown fee
        (try! (stx-transfer? processing-fee tx-sender CONTRACT_ADMIN))
        
        ;; Create takedown request
        (map-set takedown-requests takedown-id {
            report-id: report-id,
            requestor: tx-sender,
            target-platform: target-platform,
            target-url: (get infringing-url report),
            legal-basis: legal-basis,
            request-time: current-time,
            status: "submitted",
            response-deadline: deadline,
            compliance-status: "pending"
        })
        
        ;; Update report status
        (map-set infringement-reports report-id 
            (merge report { status: "takedown-requested" }))
        
        (print {
            event: "takedown-requested",
            takedown-id: takedown-id,
            report-id: report-id,
            target-platform: target-platform,
            requestor: tx-sender,
            deadline: deadline
        })
        
        (ok takedown-id)
    )
)

;; Initiate legal action
(define-public (initiate-legal-action (infringement-id uint)
                                      (defendant-info (string-utf8 200))
                                      (case-type (string-ascii 30))
                                      (jurisdiction (string-ascii 50)))
    (let (
        (report (unwrap! (map-get? infringement-reports infringement-id) ERR_NOT_FOUND))
        (case-id (get-next-case-id))
        (current-time stacks-block-height)
    )
        ;; Validate authorization
        (asserts! (is-eq tx-sender (get ip-owner report)) ERR_UNAUTHORIZED)
        
        ;; Create legal case
        (map-set legal-cases case-id {
            infringement-id: infringement-id,
            plaintiff: tx-sender,
            defendant-info: defendant-info,
            case-type: case-type,
            jurisdiction: jurisdiction,
            filing-time: current-time,
            status: "filed",
            settlement-amount: none,
            resolution-time: none
        })
        
        ;; Update report status
        (map-set infringement-reports infringement-id
            (merge report { status: "legal-action-initiated" }))
        
        (print {
            event: "legal-action-initiated",
            case-id: case-id,
            infringement-id: infringement-id,
            plaintiff: tx-sender,
            case-type: case-type,
            jurisdiction: jurisdiction
        })
        
        (ok case-id)
    )
)

;; Resolve dispute through mediation
(define-public (resolve-dispute (case-id uint)
                               (resolution-type (string-ascii 30))
                               (resolution-details (string-utf8 400))
                               (settlement-amount (optional uint)))
    (let (
        (legal-case (unwrap! (map-get? legal-cases case-id) ERR_NOT_FOUND))
        (current-time stacks-block-height)
        (resolution-id case-id)
    )
        ;; Validate authorization (case participant or authorized mediator)
        (asserts! (or 
            (is-eq tx-sender (get plaintiff legal-case))
            (is-authorized-agent tx-sender)
        ) ERR_UNAUTHORIZED)
        
        ;; Create dispute resolution record
        (map-set dispute-resolutions resolution-id {
            case-id: case-id,
            mediator: tx-sender,
            resolution-type: resolution-type,
            resolution-details: resolution-details,
            resolution-time: current-time,
            accepted-by-parties: false,
            enforcement-required: (is-eq resolution-type "court-order")
        })
        
        ;; Update legal case status
        (map-set legal-cases case-id (merge legal-case {
            status: "resolved",
            settlement-amount: settlement-amount,
            resolution-time: (some current-time)
        }))
        
        ;; Update statistics
        (var-set total-resolved-cases (+ (var-get total-resolved-cases) u1))
        (update-agent-stats tx-sender true)
        
        (print {
            event: "dispute-resolved",
            case-id: case-id,
            resolution-type: resolution-type,
            mediator: tx-sender,
            settlement-amount: settlement-amount,
            resolution-time: current-time
        })
        
        (ok resolution-id)
    )
)

;; Authorize enforcement agent
(define-public (authorize-agent (agent principal)
                               (agent-type (string-ascii 30))
                               (jurisdiction (string-ascii 50))
                               (authorization-level uint))
    (begin
        ;; Only contract admin can authorize agents
        (asserts! (is-eq tx-sender CONTRACT_ADMIN) ERR_UNAUTHORIZED)
        (asserts! (and (>= authorization-level u1) (<= authorization-level u5)) ERR_INVALID_INPUT)
        
        ;; Create agent record
        (map-set authorized-agents agent {
            agent-type: agent-type,
            jurisdiction: jurisdiction,
            authorization-level: authorization-level,
            cases-handled: u0,
            success-rate: u100,
            active: true
        })
        
        (print {
            event: "agent-authorized",
            agent: agent,
            agent-type: agent-type,
            jurisdiction: jurisdiction,
            authorization-level: authorization-level
        })
        
        (ok true)
    )
)

;; Read-only functions
;; Get infringement report details
(define-read-only (get-infringement-report (report-id uint))
    (map-get? infringement-reports report-id)
)

;; Get takedown request details
(define-read-only (get-takedown-request (takedown-id uint))
    (map-get? takedown-requests takedown-id)
)

;; Get legal case details
(define-read-only (get-legal-case (case-id uint))
    (map-get? legal-cases case-id)
)

;; Get dispute resolution details
(define-read-only (get-dispute-resolution (resolution-id uint))
    (map-get? dispute-resolutions resolution-id)
)

;; Check agent authorization
(define-read-only (check-agent-authorization (agent principal))
    (map-get? authorized-agents agent)
)

;; Get platform monitoring status
(define-read-only (get-platform-status (platform (string-utf8 100)))
    (map-get? monitored-platforms platform)
)

;; Get network statistics
(define-read-only (get-network-stats)
    {
        total-infringement-reports: (var-get total-infringement-reports),
        total-resolved-cases: (var-get total-resolved-cases),
        network-reputation: (var-get network-reputation),
        next-report-id: (var-get next-report-id),
        next-case-id: (var-get next-case-id)
    }
)

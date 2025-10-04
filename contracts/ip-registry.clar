;; IP Registry Contract
;; A comprehensive smart contract for registering and managing intellectual property rights
;; including patents, trademarks, and copyrights with automated licensing and royalty distribution

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_FOUND (err u404))
(define-constant ERR_UNAUTHORIZED (err u401))
(define-constant ERR_ALREADY_EXISTS (err u409))
(define-constant ERR_INVALID_INPUT (err u400))
(define-constant ERR_INSUFFICIENT_BALANCE (err u402))
(define-constant ERR_EXPIRED (err u408))
(define-constant MIN_REGISTRATION_FEE u1000000) ;; 1 STX in microSTX

;; Data Variables
(define-data-var next-ip-id uint u1)
(define-data-var total-registrations uint u0)
(define-data-var contract-balance uint u0)

;; Data Maps
;; Core IP Registration Data
(define-map ip-records uint {
    owner: principal,
    ip-type: (string-ascii 20),
    title: (string-utf8 100),
    description: (string-utf8 500),
    content-hash: (string-ascii 64),
    registration-time: uint,
    expiry-time: (optional uint),
    status: (string-ascii 25)
})

;; IP Ownership History
(define-map ownership-history uint (list 10 {
    previous-owner: principal,
    new-owner: principal,
    transfer-time: uint,
    transfer-fee: uint
}))

;; Licensing Agreements
(define-map licenses uint {
    ip-id: uint,
    licensor: principal,
    licensee: principal,
    royalty-percentage: uint,
    license-fee: uint,
    start-time: uint,
    end-time: uint,
    terms: (string-utf8 200),
    active: bool
})

;; Royalty Distribution Records
(define-map royalty-distributions uint {
    license-id: uint,
    amount: uint,
    distribution-time: uint,
    recipient: principal
})

;; User IP Portfolio
(define-map user-ip-count principal uint)

;; Private Functions
;; Generate next unique IP ID
(define-private (get-next-ip-id)
    (let ((current-id (var-get next-ip-id)))
        (var-set next-ip-id (+ current-id u1))
        current-id
    )
)

;; Validate IP type
(define-private (is-valid-ip-type (ip-type (string-ascii 20)))
    (or 
        (is-eq ip-type "patent")
        (is-eq ip-type "trademark")
        (is-eq ip-type "copyright")
        (is-eq ip-type "trade-secret")
    )
)

;; Calculate registration expiry based on IP type
(define-private (calculate-expiry (ip-type (string-ascii 20)))
    (let ((current-time stacks-block-height))
        (if (is-eq ip-type "patent")
            (some (+ current-time u630720000)) ;; 20 years in seconds
            (if (is-eq ip-type "trademark")
                (some (+ current-time u315360000)) ;; 10 years in seconds
                (if (is-eq ip-type "copyright")
                    (some (+ current-time u2207520000)) ;; 70 years in seconds
                    none ;; Trade secrets don't expire
                )
            )
        )
    )
)

;; Update user IP count
(define-private (increment-user-ip-count (user principal))
    (let ((current-count (default-to u0 (map-get? user-ip-count user))))
        (map-set user-ip-count user (+ current-count u1))
        true
    )
)

;; Validate royalty percentage (must be between 0-50%)
(define-private (is-valid-royalty (percentage uint))
    (and (>= percentage u0) (<= percentage u50))
)

;; Public Functions
;; Register new intellectual property
(define-public (register-ip (ip-type (string-ascii 20)) 
                           (title (string-utf8 100)) 
                           (description (string-utf8 500))
                           (content-hash (string-ascii 64)))
    (let (
        (ip-id (get-next-ip-id))
        (registration-time stacks-block-height)
        (expiry-time (calculate-expiry ip-type))
        (registration-fee MIN_REGISTRATION_FEE)
    )
        ;; Validate inputs
        (asserts! (is-valid-ip-type ip-type) ERR_INVALID_INPUT)
        (asserts! (> (len title) u0) ERR_INVALID_INPUT)
        (asserts! (> (len content-hash) u0) ERR_INVALID_INPUT)
        
        ;; Process registration fee
        (try! (stx-transfer? registration-fee tx-sender CONTRACT_OWNER))
        
        ;; Store IP record
        (map-set ip-records ip-id {
            owner: tx-sender,
            ip-type: ip-type,
            title: title,
            description: description,
            content-hash: content-hash,
            registration-time: registration-time,
            expiry-time: expiry-time,
            status: "active"
        })
        
        ;; Update counters
        (var-set total-registrations (+ (var-get total-registrations) u1))
        (increment-user-ip-count tx-sender)
        
        (print {
            event: "ip-registered",
            ip-id: ip-id,
            owner: tx-sender,
            ip-type: ip-type,
            title: title,
            registration-time: registration-time
        })
        
        (ok ip-id)
    )
)

;; Transfer IP ownership
(define-public (transfer-ownership (ip-id uint) (new-owner principal) (transfer-fee uint))
    (let (
        (ip-record (unwrap! (map-get? ip-records ip-id) ERR_NOT_FOUND))
        (current-owner (get owner ip-record))
        (transfer-time stacks-block-height)
    )
        ;; Validate ownership
        (asserts! (is-eq tx-sender current-owner) ERR_UNAUTHORIZED)
        (asserts! (not (is-eq current-owner new-owner)) ERR_INVALID_INPUT)
        
        ;; Process transfer fee if applicable
        (if (> transfer-fee u0)
            (try! (stx-transfer? transfer-fee new-owner tx-sender))
            true
        )
        
        ;; Update ownership
        (map-set ip-records ip-id (merge ip-record { owner: new-owner }))
        
        ;; Record ownership history
        (let ((history (default-to (list) (map-get? ownership-history ip-id))))
            (map-set ownership-history ip-id 
                (unwrap-panic (as-max-len? 
                    (append history {
                        previous-owner: current-owner,
                        new-owner: new-owner,
                        transfer-time: transfer-time,
                        transfer-fee: transfer-fee
                    }) 
                    u10
                ))
            )
        )
        
        ;; Update user counts
        (increment-user-ip-count new-owner)
        (let ((current-count (unwrap-panic (map-get? user-ip-count current-owner))))
            (map-set user-ip-count current-owner (- current-count u1))
        )
        
        (print {
            event: "ownership-transferred",
            ip-id: ip-id,
            previous-owner: current-owner,
            new-owner: new-owner,
            transfer-fee: transfer-fee,
            transfer-time: transfer-time
        })
        
        (ok true)
    )
)

;; Create licensing agreement
(define-public (create-license (ip-id uint) 
                              (licensee principal) 
                              (royalty-percentage uint) 
                              (license-fee uint)
                              (duration uint)
                              (terms (string-utf8 200)))
    (let (
        (ip-record (unwrap! (map-get? ip-records ip-id) ERR_NOT_FOUND))
        (owner (get owner ip-record))
        (current-time stacks-block-height)
        (end-time (+ current-time duration))
        (license-id (var-get next-ip-id))
    )
        ;; Validate inputs
        (asserts! (is-eq tx-sender owner) ERR_UNAUTHORIZED)
        (asserts! (is-valid-royalty royalty-percentage) ERR_INVALID_INPUT)
        (asserts! (> duration u0) ERR_INVALID_INPUT)
        
        ;; Process license fee
        (if (> license-fee u0)
            (try! (stx-transfer? license-fee licensee tx-sender))
            true
        )
        
        ;; Create license record
        (map-set licenses license-id {
            ip-id: ip-id,
            licensor: tx-sender,
            licensee: licensee,
            royalty-percentage: royalty-percentage,
            license-fee: license-fee,
            start-time: current-time,
            end-time: end-time,
            terms: terms,
            active: true
        })
        
        ;; Update license ID counter
        (var-set next-ip-id (+ license-id u1))
        
        (print {
            event: "license-created",
            license-id: license-id,
            ip-id: ip-id,
            licensor: tx-sender,
            licensee: licensee,
            royalty-percentage: royalty-percentage,
            duration: duration
        })
        
        (ok license-id)
    )
)

;; Distribute royalties
(define-public (distribute-royalties (license-id uint) (amount uint))
    (let (
        (license (unwrap! (map-get? licenses license-id) ERR_NOT_FOUND))
        (current-time stacks-block-height)
        (licensee (get licensee license))
        (licensor (get licensor license))
        (royalty-percentage (get royalty-percentage license))
        (end-time (get end-time license))
        (royalty-amount (/ (* amount royalty-percentage) u100))
        (distribution-id (var-get next-ip-id))
    )
        ;; Validate license status
        (asserts! (get active license) ERR_EXPIRED)
        (asserts! (<= current-time end-time) ERR_EXPIRED)
        (asserts! (is-eq tx-sender licensee) ERR_UNAUTHORIZED)
        (asserts! (> amount u0) ERR_INVALID_INPUT)
        
        ;; Process royalty payment
        (try! (stx-transfer? royalty-amount tx-sender licensor))
        
        ;; Record distribution
        (map-set royalty-distributions distribution-id {
            license-id: license-id,
            amount: royalty-amount,
            distribution-time: current-time,
            recipient: licensor
        })
        
        ;; Update distribution ID counter
        (var-set next-ip-id (+ distribution-id u1))
        
        (print {
            event: "royalty-distributed",
            license-id: license-id,
            amount: royalty-amount,
            licensor: licensor,
            licensee: tx-sender,
            distribution-time: current-time
        })
        
        (ok true)
    )
)

;; Read-only functions
;; Get IP record details
(define-read-only (get-ip-record (ip-id uint))
    (map-get? ip-records ip-id)
)

;; Get license details
(define-read-only (get-license (license-id uint))
    (map-get? licenses license-id)
)

;; Get ownership history
(define-read-only (get-ownership-history (ip-id uint))
    (map-get? ownership-history ip-id)
)

;; Verify IP ownership
(define-read-only (verify-ownership (ip-id uint) (claimed-owner principal))
    (match (map-get? ip-records ip-id)
        record (is-eq (get owner record) claimed-owner)
        false
    )
)

;; Get user's IP count
(define-read-only (get-user-ip-count (user principal))
    (default-to u0 (map-get? user-ip-count user))
)

;; Get contract statistics
(define-read-only (get-contract-stats)
    {
        total-registrations: (var-get total-registrations),
        next-ip-id: (var-get next-ip-id),
        contract-balance: (var-get contract-balance)
    }
)

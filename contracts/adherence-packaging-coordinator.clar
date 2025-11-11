;; Adherence Packaging Coordinator Smart Contract
;; Organize dose packaging, synchronize refills, coordinate delivery, track adherence, and reduce medication errors

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-patient-not-found (err u102))
(define-constant err-dose-pack-not-found (err u103))
(define-constant err-invalid-parameters (err u104))
(define-constant err-already-exists (err u105))
(define-constant err-refill-not-found (err u106))
(define-constant err-delivery-not-found (err u107))
(define-constant err-already-dispensed (err u108))

;; Data Variables
(define-data-var pharmacy-name (string-ascii 100) "")
(define-data-var system-initialized bool false)
(define-data-var total-patients uint u0)
(define-data-var total-dose-packs uint u0)
(define-data-var total-refills uint u0)
(define-data-var total-deliveries uint u0)
(define-data-var packaging-error-count uint u0)

;; Data Maps
(define-map pharmacy-staff principal bool)

(define-map patients
    { patient-id: uint }
    {
        patient-address: principal,
        patient-name: (string-ascii 100),
        enrollment-date: uint,
        active: bool,
        total-packs-received: uint,
        total-packs-taken: uint,
        adherence-rate: uint,
        last-pack-date: uint
    }
)

(define-map patient-by-address principal uint)

(define-map dose-packs
    { pack-id: uint }
    {
        patient-id: uint,
        preparation-date: uint,
        scheduled-date: uint,
        medication-count: uint,
        prepared-by: principal,
        verified: bool,
        dispensed: bool,
        dispensed-date: uint,
        taken: bool,
        taken-date: uint
    }
)

(define-map dose-pack-medications
    { pack-id: uint, med-index: uint }
    {
        medication-name: (string-ascii 50),
        dosage: (string-ascii 30),
        quantity: uint
    }
)

(define-map refill-schedules
    { refill-id: uint }
    {
        patient-id: uint,
        medication-name: (string-ascii 50),
        next-refill-date: uint,
        refill-frequency-days: uint,
        synchronized: bool,
        prescriber: (string-ascii 100),
        authorized: bool,
        last-refill-date: uint
    }
)

(define-map deliveries
    { delivery-id: uint }
    {
        patient-id: uint,
        pack-ids: (list 30 uint),
        scheduled-delivery-date: uint,
        delivery-address: (string-ascii 200),
        delivery-status: (string-ascii 20),
        delivered-date: uint,
        delivered-by: principal,
        signature-confirmed: bool
    }
)

(define-map adherence-events
    { event-id: uint }
    {
        patient-id: uint,
        pack-id: uint,
        event-type: (string-ascii 30),
        event-date: uint,
        notes: (string-ascii 200)
    }
)

(define-map packaging-errors
    { error-id: uint }
    {
        pack-id: uint,
        error-type: (string-ascii 50),
        detected-by: principal,
        detected-date: uint,
        resolved: bool,
        resolution-notes: (string-ascii 200)
    }
)

;; Private Functions
(define-private (is-pharmacy-staff (user principal))
    (default-to false (map-get? pharmacy-staff user))
)

(define-private (calculate-adherence-rate (packs-taken uint) (packs-received uint))
    (if (is-eq packs-received u0)
        u0
        (/ (* packs-taken u100) packs-received)
    )
)

;; Public Functions - Administrative
(define-public (initialize (name (string-ascii 100)))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (not (var-get system-initialized)) err-already-exists)
        (var-set pharmacy-name name)
        (var-set system-initialized true)
        (map-set pharmacy-staff contract-owner true)
        (ok true)
    )
)

(define-public (register-pharmacy-staff (staff-address principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (var-get system-initialized) err-invalid-parameters)
        (ok (map-set pharmacy-staff staff-address true))
    )
)

(define-public (remove-pharmacy-staff (staff-address principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-set pharmacy-staff staff-address false))
    )
)

;; Public Functions - Patient Management
(define-public (register-patient (patient-address principal) (patient-name (string-ascii 100)))
    (let
        (
            (new-patient-id (+ (var-get total-patients) u1))
        )
        (asserts! (is-pharmacy-staff tx-sender) err-not-authorized)
        (asserts! (is-none (map-get? patient-by-address patient-address)) err-already-exists)
        
        (map-set patients
            { patient-id: new-patient-id }
            {
                patient-address: patient-address,
                patient-name: patient-name,
                enrollment-date: block-height,
                active: true,
                total-packs-received: u0,
                total-packs-taken: u0,
                adherence-rate: u0,
                last-pack-date: u0
            }
        )
        (map-set patient-by-address patient-address new-patient-id)
        (var-set total-patients new-patient-id)
        (ok new-patient-id)
    )
)

(define-public (update-patient-status (patient-id uint) (active bool))
    (let
        (
            (patient-data (unwrap! (map-get? patients { patient-id: patient-id }) err-patient-not-found))
        )
        (asserts! (is-pharmacy-staff tx-sender) err-not-authorized)
        
        (ok (map-set patients
            { patient-id: patient-id }
            (merge patient-data { active: active })
        ))
    )
)

;; Public Functions - Dose Pack Management
(define-public (prepare-dose-pack 
    (patient-id uint) 
    (scheduled-date uint) 
    (medication-count uint)
)
    (let
        (
            (new-pack-id (+ (var-get total-dose-packs) u1))
            (patient-data (unwrap! (map-get? patients { patient-id: patient-id }) err-patient-not-found))
        )
        (asserts! (is-pharmacy-staff tx-sender) err-not-authorized)
        (asserts! (> medication-count u0) err-invalid-parameters)
        
        (map-set dose-packs
            { pack-id: new-pack-id }
            {
                patient-id: patient-id,
                preparation-date: block-height,
                scheduled-date: scheduled-date,
                medication-count: medication-count,
                prepared-by: tx-sender,
                verified: false,
                dispensed: false,
                dispensed-date: u0,
                taken: false,
                taken-date: u0
            }
        )
        (var-set total-dose-packs new-pack-id)
        (ok new-pack-id)
    )
)

(define-public (add-medication-to-pack 
    (pack-id uint) 
    (med-index uint) 
    (medication-name (string-ascii 50)) 
    (dosage (string-ascii 30)) 
    (quantity uint)
)
    (let
        (
            (pack-data (unwrap! (map-get? dose-packs { pack-id: pack-id }) err-dose-pack-not-found))
        )
        (asserts! (is-pharmacy-staff tx-sender) err-not-authorized)
        (asserts! (< med-index (get medication-count pack-data)) err-invalid-parameters)
        
        (ok (map-set dose-pack-medications
            { pack-id: pack-id, med-index: med-index }
            {
                medication-name: medication-name,
                dosage: dosage,
                quantity: quantity
            }
        ))
    )
)

(define-public (verify-dose-pack (pack-id uint))
    (let
        (
            (pack-data (unwrap! (map-get? dose-packs { pack-id: pack-id }) err-dose-pack-not-found))
        )
        (asserts! (is-pharmacy-staff tx-sender) err-not-authorized)
        
        (ok (map-set dose-packs
            { pack-id: pack-id }
            (merge pack-data { verified: true })
        ))
    )
)

(define-public (mark-pack-dispensed (pack-id uint))
    (let
        (
            (pack-data (unwrap! (map-get? dose-packs { pack-id: pack-id }) err-dose-pack-not-found))
            (patient-data (unwrap! (map-get? patients { patient-id: (get patient-id pack-data) }) err-patient-not-found))
        )
        (asserts! (is-pharmacy-staff tx-sender) err-not-authorized)
        (asserts! (get verified pack-data) err-invalid-parameters)
        (asserts! (not (get dispensed pack-data)) err-already-dispensed)
        
        (map-set dose-packs
            { pack-id: pack-id }
            (merge pack-data { 
                dispensed: true,
                dispensed-date: block-height
            })
        )
        
        (let
            (
                (new-total-received (+ (get total-packs-received patient-data) u1))
            )
            (map-set patients
                { patient-id: (get patient-id pack-data) }
                (merge patient-data {
                    total-packs-received: new-total-received,
                    last-pack-date: block-height,
                    adherence-rate: (calculate-adherence-rate 
                        (get total-packs-taken patient-data) 
                        new-total-received
                    )
                })
            )
        )
        (ok true)
    )
)

(define-public (record-adherence-event (pack-id uint) (event-type (string-ascii 30)) (notes (string-ascii 200)))
    (let
        (
            (pack-data (unwrap! (map-get? dose-packs { pack-id: pack-id }) err-dose-pack-not-found))
            (patient-data (unwrap! (map-get? patients { patient-id: (get patient-id pack-data) }) err-patient-not-found))
            (event-id (+ (var-get total-dose-packs) (var-get total-patients)))
        )
        (asserts! (is-pharmacy-staff tx-sender) err-not-authorized)
        
        (map-set adherence-events
            { event-id: event-id }
            {
                patient-id: (get patient-id pack-data),
                pack-id: pack-id,
                event-type: event-type,
                event-date: block-height,
                notes: notes
            }
        )
        
        (if (is-eq event-type "taken")
            (begin
                (map-set dose-packs
                    { pack-id: pack-id }
                    (merge pack-data { 
                        taken: true,
                        taken-date: block-height
                    })
                )
                (let
                    (
                        (new-total-taken (+ (get total-packs-taken patient-data) u1))
                    )
                    (map-set patients
                        { patient-id: (get patient-id pack-data) }
                        (merge patient-data {
                            total-packs-taken: new-total-taken,
                            adherence-rate: (calculate-adherence-rate 
                                new-total-taken 
                                (get total-packs-received patient-data)
                            )
                        })
                    )
                )
                (ok true)
            )
            (ok true)
        )
    )
)

;; Public Functions - Refill Management
(define-public (create-refill-schedule 
    (patient-id uint) 
    (medication-name (string-ascii 50)) 
    (next-refill-date uint)
    (refill-frequency-days uint)
    (prescriber (string-ascii 100))
)
    (let
        (
            (new-refill-id (+ (var-get total-refills) u1))
            (patient-data (unwrap! (map-get? patients { patient-id: patient-id }) err-patient-not-found))
        )
        (asserts! (is-pharmacy-staff tx-sender) err-not-authorized)
        
        (map-set refill-schedules
            { refill-id: new-refill-id }
            {
                patient-id: patient-id,
                medication-name: medication-name,
                next-refill-date: next-refill-date,
                refill-frequency-days: refill-frequency-days,
                synchronized: false,
                prescriber: prescriber,
                authorized: false,
                last-refill-date: u0
            }
        )
        (var-set total-refills new-refill-id)
        (ok new-refill-id)
    )
)

(define-public (synchronize-refills (patient-id uint) (sync-date uint))
    (let
        (
            (patient-data (unwrap! (map-get? patients { patient-id: patient-id }) err-patient-not-found))
        )
        (asserts! (is-pharmacy-staff tx-sender) err-not-authorized)
        (ok sync-date)
    )
)

(define-public (authorize-refill (refill-id uint))
    (let
        (
            (refill-data (unwrap! (map-get? refill-schedules { refill-id: refill-id }) err-refill-not-found))
        )
        (asserts! (is-pharmacy-staff tx-sender) err-not-authorized)
        
        (ok (map-set refill-schedules
            { refill-id: refill-id }
            (merge refill-data { authorized: true })
        ))
    )
)

(define-public (process-refill (refill-id uint))
    (let
        (
            (refill-data (unwrap! (map-get? refill-schedules { refill-id: refill-id }) err-refill-not-found))
        )
        (asserts! (is-pharmacy-staff tx-sender) err-not-authorized)
        (asserts! (get authorized refill-data) err-not-authorized)
        
        (ok (map-set refill-schedules
            { refill-id: refill-id }
            (merge refill-data { 
                last-refill-date: block-height,
                next-refill-date: (+ block-height (get refill-frequency-days refill-data))
            })
        ))
    )
)

;; Public Functions - Delivery Management
(define-public (schedule-delivery 
    (patient-id uint) 
    (pack-ids (list 30 uint)) 
    (scheduled-delivery-date uint)
    (delivery-address (string-ascii 200))
)
    (let
        (
            (new-delivery-id (+ (var-get total-deliveries) u1))
            (patient-data (unwrap! (map-get? patients { patient-id: patient-id }) err-patient-not-found))
        )
        (asserts! (is-pharmacy-staff tx-sender) err-not-authorized)
        
        (map-set deliveries
            { delivery-id: new-delivery-id }
            {
                patient-id: patient-id,
                pack-ids: pack-ids,
                scheduled-delivery-date: scheduled-delivery-date,
                delivery-address: delivery-address,
                delivery-status: "scheduled",
                delivered-date: u0,
                delivered-by: tx-sender,
                signature-confirmed: false
            }
        )
        (var-set total-deliveries new-delivery-id)
        (ok new-delivery-id)
    )
)

(define-public (confirm-delivery (delivery-id uint))
    (let
        (
            (delivery-data (unwrap! (map-get? deliveries { delivery-id: delivery-id }) err-delivery-not-found))
        )
        (asserts! (is-pharmacy-staff tx-sender) err-not-authorized)
        
        (ok (map-set deliveries
            { delivery-id: delivery-id }
            (merge delivery-data { 
                delivery-status: "delivered",
                delivered-date: block-height,
                signature-confirmed: true
            })
        ))
    )
)

;; Public Functions - Error Tracking
(define-public (report-packaging-error 
    (pack-id uint) 
    (error-type (string-ascii 50))
)
    (let
        (
            (error-id (+ (var-get packaging-error-count) u1))
            (pack-data (unwrap! (map-get? dose-packs { pack-id: pack-id }) err-dose-pack-not-found))
        )
        (asserts! (is-pharmacy-staff tx-sender) err-not-authorized)
        
        (map-set packaging-errors
            { error-id: error-id }
            {
                pack-id: pack-id,
                error-type: error-type,
                detected-by: tx-sender,
                detected-date: block-height,
                resolved: false,
                resolution-notes: ""
            }
        )
        (var-set packaging-error-count error-id)
        (ok error-id)
    )
)

;; Read-Only Functions
(define-read-only (get-patient-info (patient-id uint))
    (ok (map-get? patients { patient-id: patient-id }))
)

(define-read-only (get-patient-adherence-rate (patient-id uint))
    (ok (get adherence-rate (unwrap! (map-get? patients { patient-id: patient-id }) err-patient-not-found)))
)

(define-read-only (get-dose-pack-info (pack-id uint))
    (ok (map-get? dose-packs { pack-id: pack-id }))
)

(define-read-only (get-refill-schedule (refill-id uint))
    (ok (map-get? refill-schedules { refill-id: refill-id }))
)

(define-read-only (get-delivery-info (delivery-id uint))
    (ok (map-get? deliveries { delivery-id: delivery-id }))
)

(define-read-only (get-system-statistics)
    (ok {
        total-patients: (var-get total-patients),
        total-dose-packs: (var-get total-dose-packs),
        total-refills: (var-get total-refills),
        total-deliveries: (var-get total-deliveries),
        packaging-errors: (var-get packaging-error-count)
    })
)

(define-read-only (is-system-initialized)
    (ok (var-get system-initialized))
)

(define-read-only (get-pharmacy-name)
    (ok (var-get pharmacy-name))
)


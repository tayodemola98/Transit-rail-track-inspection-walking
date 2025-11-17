;; Track Inspector Contract
;; Railway safety platform for conducting track inspections, identifying defects, and preventing derailment hazards

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-invalid-inspection (err u102))
(define-constant err-invalid-defect (err u103))
(define-constant err-already-exists (err u104))
(define-constant err-not-found (err u105))
(define-constant err-invalid-status (err u106))
(define-constant err-invalid-severity (err u107))

;; Defect severity levels
(define-constant severity-critical u3)
(define-constant severity-major u2)
(define-constant severity-minor u1)

;; Defect status types
(define-constant status-open u1)
(define-constant status-in-progress u2)
(define-constant status-resolved u3)

;; Data Variables
(define-data-var inspection-counter uint u0)
(define-data-var defect-counter uint u0)

;; Data Maps
(define-map authorized-inspectors principal bool)

(define-map inspections
  uint
  {
    inspector: principal,
    track-section: (string-ascii 100),
    inspection-timestamp: uint,
    condition-score: uint,
    notes: (string-utf8 500),
    defect-count: uint
  }
)

(define-map defects
  uint
  {
    inspection-id: uint,
    defect-type: (string-ascii 50),
    description: (string-utf8 500),
    severity: uint,
    location: (string-ascii 100),
    documentation-hash: (string-ascii 64),
    status: uint,
    reported-at: uint,
    resolved-at: (optional uint),
    resolution-notes: (optional (string-utf8 500))
  }
)

(define-map inspector-stats
  principal
  {
    total-inspections: uint,
    total-defects-found: uint,
    registration-timestamp: uint
  }
)

;; Private Functions
(define-private (is-contract-owner)
  (is-eq tx-sender contract-owner)
)

(define-private (is-authorized-inspector (inspector principal))
  (default-to false (map-get? authorized-inspectors inspector))
)

(define-private (is-valid-severity (severity uint))
  (or (is-eq severity severity-minor)
      (or (is-eq severity severity-major)
          (is-eq severity severity-critical)))
)

(define-private (is-valid-status (status uint))
  (or (is-eq status status-open)
      (or (is-eq status status-in-progress)
          (is-eq status status-resolved)))
)

;; Public Functions

;; Register a new authorized inspector
(define-public (register-inspector (inspector principal))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (is-none (map-get? inspector-stats inspector)) err-already-exists)
    (map-set authorized-inspectors inspector true)
    (map-set inspector-stats inspector {
      total-inspections: u0,
      total-defects-found: u0,
      registration-timestamp: block-height
    })
    (ok true)
  )
)

;; Revoke inspector authorization
(define-public (revoke-inspector (inspector principal))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (map-delete authorized-inspectors inspector)
    (ok true)
  )
)

;; Create a new track inspection record
(define-public (create-inspection 
  (track-section (string-ascii 100))
  (condition-score uint)
  (notes (string-utf8 500))
)
  (let
    (
      (inspection-id (+ (var-get inspection-counter) u1))
      (inspector tx-sender)
    )
    (asserts! (is-authorized-inspector inspector) err-not-authorized)
    (asserts! (<= condition-score u100) err-invalid-inspection)
    
    (map-set inspections inspection-id {
      inspector: inspector,
      track-section: track-section,
      inspection-timestamp: block-height,
      condition-score: condition-score,
      notes: notes,
      defect-count: u0
    })
    
    ;; Update inspector statistics
    (match (map-get? inspector-stats inspector)
      stats (map-set inspector-stats inspector {
        total-inspections: (+ (get total-inspections stats) u1),
        total-defects-found: (get total-defects-found stats),
        registration-timestamp: (get registration-timestamp stats)
      })
      false
    )
    
    (var-set inspection-counter inspection-id)
    (ok inspection-id)
  )
)

;; Add a defect to an inspection
(define-public (add-defect
  (inspection-id uint)
  (defect-type (string-ascii 50))
  (description (string-utf8 500))
  (severity uint)
  (location (string-ascii 100))
  (documentation-hash (string-ascii 64))
)
  (let
    (
      (defect-id (+ (var-get defect-counter) u1))
      (inspector tx-sender)
    )
    (asserts! (is-authorized-inspector inspector) err-not-authorized)
    (asserts! (is-valid-severity severity) err-invalid-severity)
    
    (match (map-get? inspections inspection-id)
      inspection
        (begin
          (asserts! (is-eq (get inspector inspection) inspector) err-not-authorized)
          
          (map-set defects defect-id {
            inspection-id: inspection-id,
            defect-type: defect-type,
            description: description,
            severity: severity,
            location: location,
            documentation-hash: documentation-hash,
            status: status-open,
            reported-at: block-height,
            resolved-at: none,
            resolution-notes: none
          })
          
          ;; Update inspection defect count
          (map-set inspections inspection-id
            (merge inspection { defect-count: (+ (get defect-count inspection) u1) })
          )
          
          ;; Update inspector statistics
          (match (map-get? inspector-stats inspector)
            stats (map-set inspector-stats inspector {
              total-inspections: (get total-inspections stats),
              total-defects-found: (+ (get total-defects-found stats) u1),
              registration-timestamp: (get registration-timestamp stats)
            })
            false
          )
          
          (var-set defect-counter defect-id)
          (ok defect-id)
        )
      err-not-found
    )
  )
)

;; Update defect status
(define-public (update-defect-status
  (defect-id uint)
  (new-status uint)
  (resolution-notes (optional (string-utf8 500)))
)
  (let
    (
      (inspector tx-sender)
    )
    (asserts! (is-authorized-inspector inspector) err-not-authorized)
    (asserts! (is-valid-status new-status) err-invalid-status)
    
    (match (map-get? defects defect-id)
      defect
        (begin
          (map-set defects defect-id
            (merge defect {
              status: new-status,
              resolved-at: (if (is-eq new-status status-resolved)
                             (some block-height)
                             (get resolved-at defect)),
              resolution-notes: (if (is-some resolution-notes)
                                   resolution-notes
                                   (get resolution-notes defect))
            })
          )
          (ok true)
        )
      err-not-found
    )
  )
)

;; Read-only Functions

(define-read-only (get-inspection (inspection-id uint))
  (map-get? inspections inspection-id)
)

(define-read-only (get-defect (defect-id uint))
  (map-get? defects defect-id)
)

(define-read-only (get-inspector-stats (inspector principal))
  (map-get? inspector-stats inspector)
)

(define-read-only (is-inspector-authorized (inspector principal))
  (is-authorized-inspector inspector)
)

(define-read-only (get-inspection-count)
  (var-get inspection-counter)
)

(define-read-only (get-defect-count)
  (var-get defect-counter)
)

(define-read-only (get-contract-owner)
  contract-owner
)


;; title: track-inspector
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

